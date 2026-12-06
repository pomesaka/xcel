///|
test "sheet_edit_rewrite: 指すシートの名前を書き換え、消したシートは #REF! にし、ほかは綴りのまま" {
  // (式, 元の名前, 新しい名前, 期待)
  let cases : Array[(String, String, String?, String?)] = [
    ("Old!A1+1", "Old", Some("New"), Some("New!A1+1")),
    // 構造化参照は綴りのまま通す
    ("SUM(Sales[a])+Old!A1", "Old", Some("New"), Some("SUM(Sales[a])+New!A1")),
    ("SUM(old!A1:B2)", "OLD", Some("New"), Some("SUM(New!A1:B2)")),
    ("Old!A1+1", "Old", Some("My Sheet"), Some("'My Sheet'!A1+1")),
    ("'My Sheet'!$A$1", "my sheet", Some("X"), Some("X!$A$1")),
    ("Other!A1 +  A2", "Old", Some("New"), Some("Other!A1 +  A2")),
    ("A1+Old!B:B", "Old", None, Some("A1+#REF!")),
    ("Old!A1", "Old", None, Some("#REF!")),
    // シートで絞った名前も
    ("Old!率+1", "Old", Some("My Sheet"), Some("'My Sheet'!率+1")),
    ("Old!率+1", "Old", None, Some("#REF!+1")),
    // 範囲の和の中も書き換える
    (
      "AREAS((Old!A1,Old!B2))",
      "Old",
      Some("New"),
      Some("AREAS((New!A1,New!B2))"),
    ),
    ("SUM((Old!A1,B1))", "Old", None, Some("SUM((#REF!,B1))")),
    // 括弧の無い和（定義された名前の式）は、括弧の無い綴りのまま
    (
      "Old!$A$1:$B$2,Old!$D$1",
      "Old",
      Some("My Sheet"),
      Some("'My Sheet'!$A$1:$B$2,'My Sheet'!$D$1"),
    ),
    ("Old!$A$1,Other!$D$1", "Old", None, Some("#REF!,Other!$D$1")),
    // 端を切る参照も
    (
      "SUM(Old!A1:.B2)",
      "Old",
      Some("New"),
      Some("SUM(_xlfn.TRIMRANGE(New!A1:B2,2,2))"),
    ),
    (
      "SUM(Old!A1:.B2)",
      "Old",
      Some("My Sheet"),
      Some("SUM(_xlfn.TRIMRANGE('My Sheet'!A1:B2,2,2))"),
    ),
    ("Old!A1.:.B2", "Old", None, Some("_xlfn.TRIMRANGE(#REF!,3,3)")),
    ("(", "Old", Some("New"), None),
  ]
  for c in cases {
    assert_eq(
      @formula.sheet_edit_rewrite(edit_of(c.1, c.2), sheets=["Home", c.1])(
        c.0,
        "Home",
        0,
        0,
      ),
      c.3,
      msg=c.0,
    )
  }
}

///|
/// (シート, 新しい名前。None は削除) をシートの編集にする。
fn edit_of(sheet : String, to : String?) -> @core.SheetEdit {
  match to {
    Some(t) => Rename(from=sheet, to=t)
    None => Delete(name=sheet)
  }
}

///|
test "sheet_rename_rewrite は名前の変更を sheet_edit_rewrite と同じに書き換える" {
  let cases : Array[String] = [
    "Old!A1+1", "SUM(old!A1:B2)", "SUM(Old:Z!A1)", "SUM(A:Old!A1)", "Other!A1", "(",
  ]
  for c in cases {
    assert_eq(
      @formula.sheet_rename_rewrite("Old", "New")(c, "Home", 0, 0),
      @formula.sheet_edit_rewrite(Rename(from="Old", to="New"), sheets=[
        "A", "Old", "Z",
      ])(c, "Home", 0, 0),
      msg=c,
    )
  }
}

///|
test "refers_to_sheet はシート名を付けた参照だけを見て、大文字と小文字を区別しない" {
  let cases : Array[(String, Bool)] = [
    ("S!A1", true),
    ("s!A1:B2", true),
    ("'S'!A1", true),
    ("SS!A1", false),
    ("A1", false),
    ("SUM(S:T!A1)", false),
    ("(", false),
  ]
  for c in cases {
    assert_eq(@formula.refers_to_sheet(c.0, "S"), c.1, msg=c.0)
  }
}
