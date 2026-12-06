///|
/// シートの名前の変更と削除で、式の参照を書き換える。from のシートを指す参照（大文字と小文字は区別しない）を、
/// to が Some なら to のシートへ、None（シートを消した）なら #REF! にする。シート名の無い参照は変えない
/// （式のあるシートを指し、名前の変更で指す先は変わらない。消したシートの式は式ごと無くなる）。
pub fn Expr::rename_sheet(self : Expr, from : String, to : String?) -> Expr {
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
      Cell(_) | Area(_) => e
      Unary(op, x) => Unary(op, go(x))
      Percent(x) => Percent(go(x))
      Binary(op, l, r) => Binary(op, go(l), go(r))
      Call(name, args) => Call(name, args.map(go))
      Apply(f, args) => Apply(go(f), args.map(go))
      Paren(x) => Paren(go(x))
      Trimmed(t, x) => Trimmed(t, go(x))
      Union(xs) => Union(xs.map(go))
      Number(_)
      | Text(_)
      | Bool(_)
      | Error(_)
      | Name(_)
      | OptionalParam(_)
      | ArrayConst(_)
      | Missing => e
    }
  }
  go(self)
}

///|
/// シートの名前の変更か削除に合わせて式の綴りを書き換える関数（@core.Workbook::apply_sheet_edit に渡す）。
/// 指す先の変わらない式は元の綴りのまま返す（綴りを作り直すと、空白や `_xlfn.` が変わるため）。読めない式は None。
/// 行の編集と同じ形の関数にするため drow と dcol を受けるが、シートの編集では相対の参照を動かさないので使わない。
pub fn sheet_rewrite(from : String, to : String?) -> @core.FormulaRewrite {
  fn(text, _home, _drow, _dcol) {
    let e = parse(text) catch { _ => return None }
    let out = e.rename_sheet(from, to)
    if out == e {
      Some(text)
    } else {
      Some(out.to_formula())
    }
  }
}

///|
/// シートの編集で式を書き換える関数。Workbook::apply_sheet_edit に渡すのはこれだけにする
/// （編集と書き換えの組み合わせを呼ぶ側ごとに作ると、モデルと保存の当て直しが食い違うため）。
pub fn sheet_edit_rewrite(edit : @core.SheetEdit) -> @core.FormulaRewrite {
  match edit {
    Add(..) => (_, _, _, _) => None
    Rename(from~, to~) => sheet_rewrite(from, Some(to))
    Delete(name~) => sheet_rewrite(name, None)
  }
}
