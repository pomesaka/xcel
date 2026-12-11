///|
/// シートの名前の変更と削除で、式の参照を書き換える。from のシートを指す参照（大文字と小文字は区別しない）を、
/// to が Some なら to のシートへ、None（シートを消した）なら #REF! にする（シート名も番地も残さない `#REF!`。ECMA-376 の
/// error-constant と [MS-XLSX] の ref-constant のどちらの文法でも書ける綴りにした。Excel が書く綴りは確かめていない）。シート名の無い参照は変えない
/// （式のあるシートを指し、名前の変更で指す先は変わらない。消したシートの式は式ごと無くなる）。
/// sheets は編集の前のブックのシートの並び。3D 参照の端のシートを消したとき、端を内側の隣へ寄せるのに使う
/// （SheetSpan::after_delete）。
pub fn Expr::rename_sheet(
  self : Expr,
  from : String,
  to : String?,
  sheets~ : Array[String],
) -> Expr {
  let target = from.to_lower()
  let hits = (sheet : String?) => sheet is Some(s) && s.to_lower() == target
  fn go(e : Expr) -> Expr {
    match e {
      Cell(sheet, a) if hits(sheet) =>
        match to {
          Some(t) => Cell(Some(t), a)
          None => Error(Ref)
        }
      Area(sheet, r) if hits(sheet) =>
        match to {
          Some(t) => Area(Some(t), r)
          None => Error(Ref)
        }
      SheetName(sheet, n) if hits(Some(sheet)) =>
        match to {
          Some(t) => SheetName(t, n)
          None => Error(Ref)
        }
      Cell(_) | Area(_) | SheetName(_, _) | External(_, _) => e
      Ref3d(span, r) =>
        match to {
          Some(t) => {
            let rename = (s : String) => {
              if s.to_lower() == target {
                t
              } else {
                s
              }
            }
            Ref3d({ first: rename(span.first), last: rename(span.last), }, r)
          }
          None =>
            match span.after_delete(from, sheets) {
              Kept(span) => Ref3d(span, r)
              Single(s) =>
                match r {
                  Cells(a, b) if a == b => Cell(Some(s), a)
                  _ => Area(Some(s), r)
                }
              Gone => Error(Ref)
            }
        }
      Unary(op, x) => Unary(op, go(x))
      Percent(x) => Percent(go(x))
      Binary(op, l, r) => Binary(op, go(l), go(r))
      Call(name, args) => Call(name, args.map(go))
      Apply(f, args) => Apply(go(f), args.map(go))
      Paren(x) => Paren(go(x))
      Union(xs) => Union(xs.map(go))
      Number(_)
      | Text(_)
      | Bool(_)
      | Error(_)
      | Name(_)
      | Structured(_)
      | OptionalParam(_)
      | ArrayConst(_)
      | Missing => e
    }
  }
  go(self)
}

///|
/// 3D 参照のシートの並びから 1 枚のシートを消した後の並び。
#derive(Eq, Debug)
pub(all) enum SpanAfterDelete {
  /// 2 枚以上が残る。消したのが端なら、端を内側の隣のシートへ寄せた並び
  Kept(SheetSpan)
  /// 1 枚だけが残る。ふつうの 1 枚の参照にする
  Single(String)
  /// 並びのシートが無くなった（1 枚だけの並びのそのシートを消した）。#REF! にする
  Gone
}

///|
/// name のシートを消した後の並び。sheets は消す前のブックのシートの並び。両端は書いた綴りと順を保ち、寄せた端だけを
/// sheets の綴りにする。間のシートか並びの外のシートを消しても、並びは変わらない（値からは抜ける）。
/// 両端のどちらかが sheets に無ければ（もう #REF! になる並び）、変えない。
/// 根拠: 3D 参照の文書「Sheet2 か Sheet6 を消すと、そのシートの値を計算から除く」
/// （https://support.microsoft.com/en-us/office/create-a-3-d-reference-to-the-same-cell-range-on-multiple-worksheets-40ca91ff-9dcb-4ad1-99d2-787d0bc888b6）。
/// FIXME: 寄せた後の綴り（端を隣のシートの名前にする、1 枚になれば `Sheet3!A1` にする）と、1 枚だけの並びを消して #REF! にすることは、
/// 文書に無く、実機で確かめていない
pub fn SheetSpan::after_delete(
  self : SheetSpan,
  name : String,
  sheets : Array[String],
) -> SpanAfterDelete {
  let find = (s : String) => {
    let lower = s.to_lower()
    sheets.search_by(n => n.to_lower() == lower)
  }
  guard (find(self.first), find(self.last), find(name))
    is (Some(i), Some(j), Some(k)) else {
    return Kept(self)
  }
  let (lo, hi) = (@cmp.minimum(i, j), @cmp.maximum(i, j))
  if k != lo && k != hi {
    return Kept(self)
  }
  if lo == hi {
    return Gone
  }
  // 消した端を、もう一方の端の向きへ 1 枚寄せる
  let moved = if k == lo { sheets[lo + 1] } else { sheets[hi - 1] }
  let (lo2, hi2) = if k == lo { (lo + 1, hi) } else { (lo, hi - 1) }
  if lo2 == hi2 {
    return Single(moved)
  }
  if k == i {
    Kept({ ..self, first: moved, })
  } else {
    Kept({ ..self, last: moved, })
  }
}

///|
/// 3D 参照の並びの name のシートを、並びの位置 to（移した後の位置）へ移した後の並び。sheets は移す前のブックのシートの並び。
/// 式の綴りは、端のシートをもう一方の端の向こうへ動かしたときだけ変える。動かした端を、もう一方の端の側で隣にあった
/// シートに替える。ほかの並べ替えは綴りを変えず、並びの範囲は今の並びで両端の間のシートになる（計算は src/calc が今の並びで広げる）。
/// 両端のどちらかが sheets に無い並びと、first が last より後ろにある並びは変えない。
/// 根拠: 3D 参照の文書の Move an endpoint の節「端の順を入れ替えなければ新しい間のシートを計算に入れる。入れ替えると端が替わる。
/// Sheet2 を Sheet6 の後へ動かすと Sheet3:Sheet6、Sheet6 を Sheet2 の前へ動かすと Sheet2:Sheet5」と、Move の節「間のシートを
/// 並びの外へ動かすと計算から除く」
/// （https://support.microsoft.com/en-us/office/create-a-3-d-reference-to-the-same-cell-range-on-multiple-worksheets-40ca91ff-9dcb-4ad1-99d2-787d0bc888b6 、
/// 2026-12-11 に読んだ）。
/// FIXME: 隣り合う 2 枚の並び（Sheet2:Sheet3）の端を入れ替えて 1 枚になったときの綴り（`Sheet3!A1` にする）は、
/// 文書に無く、実機で確かめていない（未確認）
pub fn SheetSpan::after_move(
  self : SheetSpan,
  name : String,
  to : Int32,
  sheets : Array[String],
) -> SpanAfterDelete {
  let find = (s : String) => {
    let lower = s.to_lower()
    sheets.search_by(n => n.to_lower() == lower)
  }
  guard (find(self.first), find(self.last), find(name))
    is (Some(i), Some(j), Some(k)) else {
    return Kept(self)
  }
  if i >= j || (k != i && k != j) {
    return Kept(self)
  }
  // 動かさなかった端の、移した後の位置
  let other = if k == i { j } else { i }
  let other_after = @core.sheet_index_after_move(other, k, to)
  let reversed = if k == i { to > other_after } else { to < other_after }
  if !reversed {
    return Kept(self)
  }
  let moved = if k == i { sheets[i + 1] } else { sheets[j - 1] }
  if moved.to_lower() == sheets[other].to_lower() {
    return Single(sheets[other])
  }
  if k == i {
    Kept({ ..self, first: moved, })
  } else {
    Kept({ ..self, last: moved, })
  }
}

///|
/// シートの並べ替えで式の綴りを書き換える関数。3D 参照の端の入れ替えだけを書き換える（SheetSpan::after_move）。
fn sheet_move_rewrite(
  name : String,
  to : Int32,
  sheets~ : Array[String],
) -> @core.FormulaRewrite {
  fn(text, _home, _drow, _dcol) {
    guard read_rewritable(text, read_or_none) is Some(e) else { return None }
    let out = e.map(x => x.map_ref3d(span => span.after_move(name, to, sheets)))
    if out == e {
      Some(text)
    } else {
      Some(out.to_formula())
    }
  }
}

///|
/// 式の 3D 参照を f の並びに替える。並びが 1 枚になればふつうの参照に、無くなれば #REF! にする。
fn Expr::map_ref3d(self : Expr, f : (SheetSpan) -> SpanAfterDelete) -> Expr {
  fn go(e : Expr) -> Expr {
    match e {
      Ref3d(span, r) =>
        match f(span) {
          Kept(s) => if s == span { e } else { Ref3d(s, r) }
          Single(s) =>
            match r {
              Cells(a, b) if a == b => Cell(Some(s), a)
              _ => Area(Some(s), r)
            }
          Gone => Error(Ref)
        }
      Unary(op, x) => Unary(op, go(x))
      Percent(x) => Percent(go(x))
      Binary(op, l, r) => Binary(op, go(l), go(r))
      Call(name, args) => Call(name, args.map(go))
      Apply(g, args) => Apply(go(g), args.map(go))
      Paren(x) => Paren(go(x))
      Union(xs) => Union(xs.map(go))
      Cell(_)
      | Area(_)
      | SheetName(_, _)
      | External(_, _)
      | Number(_)
      | Text(_)
      | Bool(_)
      | Error(_)
      | Name(_)
      | Structured(_)
      | OptionalParam(_)
      | ArrayConst(_)
      | Missing => e
    }
  }
  go(self)
}

///|
/// シートの名前の変更か削除に合わせて式の綴りを書き換える関数（@core.CellWriter::apply_sheet_edit に渡す）。
/// 指す先の変わらない式は元の綴りのまま返す（綴りを作り直すと、空白や `_xlfn.` が変わるため）。読めない式は None。
/// sheets は編集の前のブックのシートの並び（Expr::rename_sheet）。
/// 行の編集と同じ形の関数にするため drow と dcol を受けるが、シートの編集では相対の参照を動かさないので使わない。
fn sheet_rewrite(
  from : String,
  to : String?,
  sheets~ : Array[String],
) -> @core.FormulaRewrite {
  fn(text, _home, _drow, _dcol) {
    guard read_rewritable(text, read_or_none) is Some(e) else { return None }
    let out = e.map(x => x.rename_sheet(from, to, sheets~))
    if out == e {
      Some(text)
    } else {
      Some(out.to_formula())
    }
  }
}

///|
/// シートの名前の変更で式の綴りを書き換える関数。名前の変更はシートの並びに関わらないので、並びを受けない。
/// xlsx の保存の当て直しが使う（消したシートの式の書き換えは、保存がモデルの式を書くので要らない）。
pub fn sheet_rename_rewrite(from : String, to : String) -> @core.FormulaRewrite {
  // Expr::rename_sheet は名前の変更で sheets を読まない
  sheet_rewrite(from, Some(to), sheets=[])
}

///|
/// 式が name のシートを、シート名を付けた参照（`name!A1`、`name!A1:B2`）で指すか（大文字と小文字は区別しない）。
/// 3D 参照の並びと、読めない式は偽。xlsx の保存が、消したシートを指すハイパーリンクの行き先を見分けるのに使う。
pub fn refers_to_sheet(text : String, name : String) -> Bool {
  guard read_or_none(text) is Some(e) else { return false }
  let lower = name.to_lower()
  e.references().iter().any(u => u.sheet is Named(s) && s.to_lower() == lower)
}

///|
/// シートの編集で式を書き換える関数。CellWriter::apply_sheet_edit に渡すのはこれだけにする
/// （編集と書き換えの組み合わせを呼ぶ側ごとに作ると、モデルと保存の当て直しが食い違うため）。
/// sheets は編集を当てる前のブックのシートの並び（3D 参照の端を寄せるのに使う）。
/// シートの追加はブックの末尾に足すので、3D 参照の間に入らず、式を変えない。シートの並べ替えは、3D 参照の端を
/// もう一方の端の向こうへ動かしたときだけ書き換える（SheetSpan::after_move）。
pub fn sheet_edit_rewrite(
  edit : @core.SheetEdit,
  sheets~ : Array[String],
) -> @core.FormulaRewrite {
  match edit {
    Add(..) => (_, _, _, _) => None
    Rename(from~, to~) => sheet_rewrite(from, Some(to), sheets~)
    Delete(name~) => sheet_rewrite(name, None, sheets~)
    Move(name~, to~, ..) => sheet_move_rewrite(name, to, sheets~)
  }
}
