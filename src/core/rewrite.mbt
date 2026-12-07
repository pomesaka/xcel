///|
/// 番地を変える編集（行の編集、範囲の移動、並べ替え、シートの編集）が式を書き換える所。式の参照をずらす決まりは
/// src/formula が持ち、呼ぶ側が FormulaRewrite で渡す。ここは、どの式をどこから見て書き換えるかと、
/// 配列数式とこぼれる式の範囲をどう動かすか、読めない式を断ることだけを持つ。

///|
/// 編集を断る理由。中の関数は raise で抜け、公開の関数が Result に直す。
priv suberror EditRefused {
  EditRefused(ModelError)
}

///|
/// 式の綴りを rewrite で書き換える。読めなければ place の式として断る。
fn rewrite_with(
  rewrite : FormulaRewrite,
  formula : String,
  home : String,
  drow : Int32,
  dcol : Int32,
  place : String,
) -> String raise EditRefused {
  match rewrite(formula, home, drow, dcol) {
    Some(f) => f
    None => raise EditRefused(UnreadableFormula(place, formula))
  }
}

///|
/// セルの式の配列数式とこぼれる式の範囲を、編集でどう動かすか。
priv enum KindPlace {
  /// 動かさない（式のあるセルが動かない）
  Unmoved
  /// 行の編集。範囲は edit.range で動かす。配列数式の範囲が消えれば元のまま、こぼれる式の範囲が消えれば、
  /// 式のセルの動いた先 to の 1 つにする
  Along(edit~ : LineEdit, to~ : CellRef)
  /// 範囲の移動。配列数式の範囲は (by_rows, by_cols) だけずらし、こぼれる式の範囲は式のセルの動いた先 to の 1 つにする
  /// （こぼした範囲は計算が決め直す）
  Shift(to~ : CellRef, by_rows~ : Int32, by_cols~ : Int32)
  /// 並べ替え。配列数式もこぼれる式も、範囲を式のセルの動いた先 to の 1 つにする（1 つのセルのものしか来ない）
  At(to~ : CellRef)
}

///|
fn KindPlace::kind(self : KindPlace, kind : FormulaKind) -> FormulaKind {
  let one = (t : CellRef) => { start: t, end: t, }
  match (self, kind) {
    (_, Normal) | (Unmoved, _) => kind
    (Along(edit~, ..), Array(r)) => Array(edit.range(r).unwrap_or(r))
    (Along(edit~, to~), Spill(r)) => Spill(edit.range(r).unwrap_or(one(to)))
    (Shift(by_rows~, by_cols~, ..), Array(r)) =>
      Array(r.offset(by_rows, by_cols))
    (Shift(to~, ..), Spill(_)) | (At(to~), Spill(_)) => Spill(one(to))
    (At(to~), Array(_)) => Array(one(to))
  }
}

///|
/// セルの式を書き換える。綴りは rewrite に (式, home, drow, dcol) で渡し、範囲は kind で動かす。
/// drow と dcol は綴りの相対の参照を先に動かす数で、配列数式とこぼれる式の範囲は動かさない。
/// 読めなければ断る。place は断るときだけ呼ぶ（セルの数だけ文字を作らない）。
fn rewrite_formula(
  rewrite : FormulaRewrite,
  f : Formula,
  kind : KindPlace,
  home : String,
  drow : Int32,
  dcol : Int32,
  place : () -> String,
) -> Formula raise EditRefused {
  match rewrite(f.text, home, drow, dcol) {
    Some(text) => { text, kind: kind.kind(f.kind), }
    None => raise EditRefused(UnreadableFormula(place(), f.text))
  }
}

///|
/// シート home の条件付き書式と入力規則を、範囲を ranges で移し、式を rewrite で書き換えた並び。範囲が空になった規則は落とす。
/// 規則の式は範囲の並びの左上（origin）に書いたものとして読むので、新しい左上が編集の前にいた番地（before）から
/// 見た式に直してから書き換える。左上が変わらないなら、ずれは 0 になる。
fn rewrite_rules(
  cfs : Array[ConditionalFormat],
  dvs : Array[DataValidation],
  rewrite : FormulaRewrite,
  home : String,
  ranges : (Array[Range]) -> Array[Range],
  before : (CellRef) -> CellRef,
) -> (Array[ConditionalFormat], Array[DataValidation]) raise EditRefused {
  let write = (
    text : String,
    origin : CellRef,
    to : Array[Range],
    what : String,
  ) => {
    let start = before(top_left(to))
    rewrite_with(
      rewrite,
      text,
      home,
      start.row - origin.row,
      start.col - origin.col,
      "\{home} の\{what}",
    )
  }
  let out_cfs : Array[ConditionalFormat] = []
  for cf in cfs {
    let to = ranges(cf.ranges)
    if to.is_empty() {
      continue
    }
    let rules = []
    for r in cf.rules {
      let kind = r.kind.map_formulas(t => {
        write(t, cf.origin(), to, "条件付き書式")
      })
      rules.push({ ..r, kind, })
    }
    out_cfs.push({ ranges: to, rules, })
  }
  let out_dvs : Array[DataValidation] = []
  for dv in dvs {
    let to = ranges(dv.ranges)
    if to.is_empty() {
      continue
    }
    let kind = dv.kind.map_formulas(t => {
      write(t, dv.origin(), to, "入力規則")
    })
    out_dvs.push({ ..dv, ranges: to, kind, })
  }
  (out_cfs, out_dvs)
}

///|
/// 範囲の並びの左上（行が最も上、その中で列が最も左）。条件付き書式と入力規則の式の基準のセル（origin）。
/// 根拠: 能力の確かめのブックの入力規則は sqref の範囲が 2 つで、2 つ目の範囲（並びの左上）を基準に式を書いていた
/// （2026-12-06）。FIXME: Microsoft の文書で確かめていない。左上が行と列で別の範囲にあるとき（B5 と A7）の決め方も同じ
fn top_left(ranges : Array[Range]) -> CellRef {
  let mut best = ranges[0].start
  for r in ranges {
    if r.start.row < best.row ||
      (r.start.row == best.row && r.start.col < best.col) {
      best = r.start
    }
  }
  best
}
