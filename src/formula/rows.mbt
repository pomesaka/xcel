///|
/// 行の挿入と削除で、式の参照をずらす。edited のシートを指す参照だけを、相対か絶対かに依らず、
/// 行が移る先へ動かす（@core.RowEdit の決まり）。シート名の無い参照は、式のある home のシートを指す。
/// 単独のセルの参照が消えたら #REF!、範囲は残った部分に縮み、全部が消えたら #REF! にする。
/// 列全体の参照（`A:A`）は行に依らないので変えない。
pub fn Expr::edit_rows(
  self : Expr,
  edit : @core.RowEdit,
  home~ : String,
  edited~ : String,
) -> Expr {
  let target = edited.to_lower()
  let hits = (sheet : String?) => match sheet {
    Some(s) => s.to_lower() == target
    None => home.to_lower() == target
  }
  fn go(e : Expr) -> Expr {
    match e {
      Cell(sheet, a) if hits(sheet) =>
        match edit.row(a.row) {
          Some(r) => Cell(sheet, { ..a, row: r })
          None => Error(Ref)
        }
      Area(sheet, Cells(a, b)) if hits(sheet) => {
        let (first, last) = if a.row <= b.row { (a, b) } else { (b, a) }
        match edit.span(first.row, last.row) {
          Some((f, l)) =>
            if a.row <= b.row {
              Area(sheet, Cells({ ..a, row: f }, { ..b, row: l }))
            } else {
              Area(sheet, Cells({ ..a, row: l }, { ..b, row: f }))
            }
          None => Error(Ref)
        }
      }
      Area(sheet, Rows(a, b)) if hits(sheet) => {
        let (lo, hi) = if a.index <= b.index {
          (a.index, b.index)
        } else {
          (b.index, a.index)
        }
        match edit.span(lo, hi) {
          Some((f, l)) =>
            if a.index <= b.index {
              Area(sheet, Rows({ ..a, index: f }, { ..b, index: l }))
            } else {
              Area(sheet, Rows({ ..a, index: l }, { ..b, index: f }))
            }
          None => Error(Ref)
        }
      }
      Cell(_) | Area(_) => e
      Unary(op, x) => Unary(op, go(x))
      Percent(x) => Percent(go(x))
      Binary(op, l, r) => Binary(op, go(l), go(r))
      Call(name, args) => Call(name, args.map(go))
      Paren(x) => Paren(go(x))
      Number(_) | Text(_) | Bool(_) | Error(_) | Name(_) | ArrayConst(_) | Missing =>
        e
    }
  }
  go(self)
}

///|
/// 行の編集に合わせて式の綴りを書き換える関数（@core.Workbook::apply_row_edit に渡す）。
/// 参照の変わらない式は、元の綴りのまま返す（綴りを作り直すと、空白や `_xlfn.` が変わり、書き戻しで変えたセルになるため）。
/// 読めない式は None。rel は、先に相対の参照を動かす行の数（条件付き書式と入力規則の式で、範囲の始まりが変わったとき）。
pub fn row_edit_rewrite(
  edited : String,
  edit : @core.RowEdit,
) -> @core.FormulaRewrite {
  fn(text, home, rel) {
    let e = parse(text) catch { _ => return None }
    let base = if rel == 0 { e } else { e.shift(rel, 0) }
    let out = base.edit_rows(edit, home~, edited~)
    if rel == 0 && out == e {
      Some(text)
    } else {
      Some(out.to_formula())
    }
  }
}

///|
/// 式の値が、式のあるセルの位置で変わりうるか。引数の無い ROW() と COLUMN()、揮発性の関数、
/// 評価で決まる参照（OFFSET など）を含む式。行の編集で動いた式のうち、計算し直すものを決めるのに使う。
pub fn Expr::depends_on_position(self : Expr) -> Bool {
  if self.is_volatile() || self.has_dynamic_refs() {
    return true
  }
  let mut found = false
  self.each_node(e => {
    if e is Call(name, []) && (name.to_upper() == "ROW" || name.to_upper() == "COLUMN") {
      found = true
    }
  })
  found
}
