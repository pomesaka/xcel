///|
priv enum SpanKind {
  /// 配列数式（xlsx の t="array"）。範囲は変わらない
  Fixed
  /// こぼれる式。範囲は評価のたびに結果の大きさで決め直す
  Spill
}

///|
/// 配列数式とこぼれる式が値を配る範囲。左上が持ち主（owner）の式のセル。範囲はここだけが持つ
/// （こぼれる式の範囲を変えるときは Calc::set_spill_range を通し、持ち主のセルの式の種類もそろえる）。
/// 配列数式は range と want が同じで変わらない。こぼれる式の range は最後にこぼした範囲（塞がれていれば持ち主だけ）、
/// want は結果の大きさの範囲。want のセルを書けば、塞いだか空けたかもしれないので持ち主を計算し直す。
priv struct ArraySpan {
  sheet : String
  owner : CellKey
  kind : SpanKind
  mut range : @core.Range
  mut want : @core.Range
}

///|
fn ArraySpan::is_spill(self : ArraySpan) -> Bool {
  self.kind is Spill
}

///|
/// key が配列数式かこぼれる式の持ち主なら、その範囲。
fn Calc::span_of(self : Calc, key : CellKey) -> ArraySpan? {
  match self.formulas.get(key) {
    Some({ shape: Spans(a), .. }) => Some(a)
    _ => None
  }
}

///|
/// at のセルが、こぼれる式がこぼした値のセル（持ち主でない、範囲の中のセル）か。人の書き込みの前の中身は、
/// こぼした値でなく空として扱う（元に戻すで値を書き戻すと、範囲を塞いでしまうため）。
pub fn Calc::is_spilled(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
) -> Bool {
  guard self.canonical(sheet) is Some(name) else { return false }
  self.arrays
  .iter()
  .any(a => {
    a.is_spill() && a.sheet == name && a.owner.at != at && a.range.contains(at)
  })
}

///|
/// こぼれる式がこぼした範囲に、書き手の中身が置かれた。Excel と同じく、こぼした値を先に消して範囲を持ち主だけにする。
/// 持ち主を計算し直すと、置いた中身が塞ぐので #SPILL! になる。こぼした範囲のまま計算し直すと、spill_plan は前の範囲の
/// セルを塞ぐセルと見ないので、置いた中身を自分の値として上書きしてしまう。placed（置いたセル）は消さない。
/// 消した値は cleared に足す。持ち主を計算し直すのは呼ぶ側。
fn Calc::give_way(
  self : Calc,
  s : @core.Sheet,
  a : ArraySpan,
  placed : (@core.CellRef) -> Bool,
  cleared : Array[(CellKey, @core.Value)],
) -> Unit {
  clear_span(self.writer, s, a, placed, cleared)
  self.set_spill_range(a, { start: a.owner.at, end: a.owner.at, })
}

///|
/// こぼれる式の範囲を変える。持ち主のセルの式の種類（Spill の範囲）も同じに直す。
fn Calc::set_spill_range(
  self : Calc,
  a : ArraySpan,
  range : @core.Range,
) -> Unit {
  a.range = range
  self.graph_cycles.touch(a.owner)
  guard self.sheets.get(a.sheet) is Some(s) &&
    s.get(a.owner.at) is Some({ formula: Some(f), .. } as c) &&
    f.kind != Spill(range) else {
    return
  }
  self.writer.set(
    s,
    a.owner.at,
    c.with_formula(Some({ ..f, kind: Spill(range), })),
  )
  |> ignore
}

///|
/// 配列数式かこぼれる式の範囲の、持ち主と keep のほかのセルの値を空にし、空にしたセルを cleared に足す。
fn clear_span(
  w : @core.CellWriter,
  s : @core.Sheet,
  a : ArraySpan,
  keep : (@core.CellRef) -> Bool,
  cleared : Array[(CellKey, @core.Value)],
) -> Unit {
  let r = a.range
  for i = r.start.row; i <= r.end.row; i = i + 1 {
    for j = r.start.col; j <= r.end.col; j = j + 1 {
      let k = { sheet: a.sheet, at: { row: i, col: j, }, }
      if k == a.owner || keep(k.at) {
        continue
      }
      if s.get(k.at) is Some(c) && c.value != Empty {
        w.set(s, k.at, c.with_value(Empty)) |> ignore
        cleared.push((k, c.value))
      }
    }
  }
}

///|
/// こぼれる式の範囲の決め方（spill_plan の結果）。
priv struct SpillPlan {
  /// こぼす範囲。塞がれていれば持ち主だけ
  range : @core.Range
  /// 結果の大きさの範囲。シートの端を越えれば持ち主だけ
  want : @core.Range
  /// 塞がれているか、シートの端を越える。持ち主を #SPILL! にする
  blocked : Bool
}

///|
/// こぼれる式の範囲を、結果の大きさ（h×w）で決め直す。ブックを読まない。
/// 結果の大きさの範囲の、持ち主のほかのセルが、前の範囲（old）の外にあって occupied（値か式がある）なら、塞がれている。
/// シートの端を越えても塞がれている扱い。結果が 2 つ以上のセルで、結果の大きさの範囲（持ち主を含む）に fenced（結合か
/// ファイルの表の範囲に入る）セルがあっても塞がれている（Calc::fenced）。
/// FIXME: 2 つのこぼれる式が、同じ空のセルへ同時にこぼすときは、先に計算した方が取る。Excel の決め方は確かめていない
fn spill_plan(
  owner : @core.CellRef,
  old : @core.Range,
  h : Int32,
  w : Int32,
  occupied : (@core.CellRef) -> Bool,
  fenced~ : (@core.CellRef) -> Bool = _ => false,
) -> SpillPlan {
  let only : @core.Range = { start: owner, end: owner, }
  if owner.row + h > @core.MAX_ROWS || owner.col + w > @core.MAX_COLS {
    return { range: only, want: only, blocked: true, }
  }
  let want : @core.Range = {
    start: owner,
    end: { row: owner.row + h - 1, col: owner.col + w - 1, },
  }
  for i = want.start.row; i <= want.end.row; i = i + 1 {
    for j = want.start.col; j <= want.end.col; j = j + 1 {
      let at : @core.CellRef = { row: i, col: j, }
      if (at != owner && !old.contains(at) && occupied(at)) ||
        (want.start != want.end && fenced(at)) {
        return { range: only, want, blocked: true, }
      }
    }
  }
  { range: want, want, blocked: false, }
}

///|
/// シートのセルが、こぼれる式の範囲に入れないか。Microsoft の "How to correct a #SPILL! error" による。
/// - 結合の範囲: "Spilled array formulas cannot spill into merged cells."。持ち主のセル自身が結合に入る場合は文書に無く、同じに扱う
/// - ファイルの表の範囲: "Spilled array formulas aren't supported in Excel tables."（表の中の持ち主）。
///   表の外の式が表の範囲へこぼれる場合は文書に無く、同じに扱う。こぼれた値が表の見出しのセルを書き換えると、
///   見出しの文字と表の列の名前が食い違う（Calc::set_cell の CellWriter::write_table_header を通らない）ため
/// FIXME: 表の外の式が表の範囲へこぼれるときに、Excel が #SPILL! にするかは確かめていない
fn Calc::fenced(self : Calc, sheet : String) -> (@core.CellRef) -> Bool {
  let s = self.sheets.get(sheet)
  let merges = s.map(s => s.merges()).unwrap_or([])
  let tables = s.map(s => s.tables()).unwrap_or([])
  at => {
    merges.iter().any(m => m.contains(at)) ||
    tables.iter().any(t => t.range.contains(at))
  }
}

///|
/// シートのセルが、値か式を持つか（こぼす先を塞ぐか）。
fn Calc::occupied(self : Calc, sheet : String) -> (@core.CellRef) -> Bool {
  let s = self.sheets.get(sheet)
  at => {
    s.bind(s => s.get(at)) is Some(c) &&
    (c.formula is Some(_) || c.value != Empty)
  }
}

///|
/// 決めた範囲に書く値。持ち主が先で、前の範囲で新しい範囲の外のセルは Empty。
/// 塞がれていれば持ち主だけを #SPILL! にする。結果の空のセルは 0 にする（配列数式と同じ）。
fn spill_values(
  a : ArraySpan,
  plan : SpillPlan,
  rows : Array[Array[@core.Value]],
) -> Array[(CellKey, @core.Value)] {
  let owner = a.owner.at
  let range = plan.range
  let values = []
  for i = range.start.row; i <= range.end.row; i = i + 1 {
    for j = range.start.col; j <= range.end.col; j = j + 1 {
      let x : @core.Value = if plan.blocked {
        Error(Spill)
      } else {
        match rows[i - owner.row][j - owner.col] {
          Empty => Number(0.0)
          x => x
        }
      }
      values.push(({ sheet: a.sheet, at: { row: i, col: j, }, }, x))
    }
  }
  let old = a.range
  for i = old.start.row; i <= old.end.row; i = i + 1 {
    for j = old.start.col; j <= old.end.col; j = j + 1 {
      let at : @core.CellRef = { row: i, col: j, }
      if !range.contains(at) {
        values.push(({ sheet: a.sheet, at, }, Empty))
      }
    }
  }
  values
}

///|
/// こぼれる式の結果の並び。範囲の参照は、使っている範囲で切ってから読む（`=A:A` で 1,048,576 行を読まない）。
/// FIXME: 列全体の参照は、Excel は列の全部をこぼす。使っている範囲で切ると、下の空のセルの 0 がこぼれない
fn spill_rows(
  v : @formula.Val,
  env : @formula.Env,
) -> Array[Array[@core.Value]] {
  match v {
    Arr(rows) if rows.length() > 0 && rows[0].length() > 0 => rows
    Arr(_) => [[Error(Calc)]]
    Scalar(x) => [[x]]
    Lambda(_) | Refs(_, _) | Ref3d(_, _) => [[Error(v.unvalued_error())]]
    Ref(s, rr) => {
      let (last_row, last_col) = match (env.sheet_extent)(s) {
        Some(e) =>
          (
            @cmp.maximum(rr.start.row, @cmp.minimum(rr.end.row, e.rows - 1)),
            @cmp.maximum(rr.start.col, @cmp.minimum(rr.end.col, e.cols - 1)),
          )
        None => (rr.start.row, rr.start.col)
      }
      let out = []
      for i = rr.start.row; i <= last_row; i = i + 1 {
        let row = []
        for j = rr.start.col; j <= last_col; j = j + 1 {
          row.push((env.get_cell)(s, { row: i, col: j, }))
        }
        out.push(row)
      }
      out
    }
  }
}

///|
/// こぼれる式の範囲を書き戻す。範囲が変わったら、値が入ったか空になったセルを resized に足す。
fn Pass::resize(self : Pass, a : ArraySpan, plan : SpillPlan) -> Unit {
  a.want = plan.want
  if a.range == plan.range {
    return
  }
  let old = a.range
  self.calc.set_spill_range(a, plan.range)
  for r in [old, plan.range] {
    for i = r.start.row; i <= r.end.row; i = i + 1 {
      for j = r.start.col; j <= r.end.col; j = j + 1 {
        let k = { sheet: a.sheet, at: { row: i, col: j, }, }
        if k != a.owner {
          self.resized.insert(k)
        }
      }
    }
  }
}

///|
/// こぼれた範囲の参照（`A1#`）の範囲。持ち主がこの計算でまだ計算されていなければ、先に計算する
/// （範囲は計算で決まるため）。塞がれた（#SPILL! の）持ち主と、こぼれる式でないセルは None。
fn Pass::spill_range(
  self : Pass,
  sheet : String,
  at : @core.CellRef,
) -> @core.Range? {
  guard self.calc.canonical(sheet) is Some(name) else { return None }
  let key = { sheet: name, at, }
  guard self.calc.span_of(key) is Some(a) && a.is_spill() else { return None }
  let v = if self.dirty.contains(key) {
    self.compute(key)
  } else {
    self.calc.stored(key)
  }
  if v is Error(Spill) {
    None
  } else {
    Some(a.range)
  }
}
