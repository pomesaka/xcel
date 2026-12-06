///|
/// シート Data（控えあり）、Gone（読めなかった）、Empty（控えの無い、読めたシート）の外部のブック。
fn external_fixture() -> @core.ExternalBook {
  let at = (a1 : String) => @core.CellRef::parse(a1).unwrap()
  {
    sheets: ["Data", "Gone", "Blank"],
    names: [
      { name: "Rate", sheet: None, refers_to: "'Data'!$B$2", },
      { name: "Rate", sheet: Some(1), refers_to: "'Gone'!$A$1", },
      { name: "Here", sheet: Some(0), refers_to: "'Data'!$A$1", },
    ],
    cells: [
      {
        values: Map([(at("A1"), Number(1.0)), (at("B2"), Number(2.0))]),
        refresh_error: false,
      },
      { values: Map([(at("A1"), Number(9.0))]), refresh_error: true, },
      { values: Map([]), refresh_error: false, },
    ],
  }
}

///|
test "外部のブックの控えの値は、控えに無いセルは空、読めなかったシートでは #REF!、無いシートは None" {
  let book = external_fixture()
  let at = (a1 : String) => @core.CellRef::parse(a1).unwrap()
  // (シート, 番地, 値)
  let cases : Array[(String, String, @core.Value?)] = [
    ("Data", "A1", Some(Number(1.0))),
    ("data", "B2", Some(Number(2.0))),
    ("Data", "Z9", Some(Empty)),
    ("Gone", "A1", Some(Number(9.0))),
    ("Gone", "B1", Some(Error(Ref))),
    ("Blank", "A1", Some(Empty)),
    ("Nope", "A1", None),
  ]
  for c in cases {
    assert_eq(book.value(c.0, at(c.1)), c.2, msg="\{c.0}!\{c.1}")
  }
}

///|
test "外部のブックの範囲の控えは、切るように言われた向きだけを控えのある所まで切る" {
  let book = external_fixture()
  let r = (a : String) => @core.Range::parse(a).unwrap()
  // (シート, 範囲, 行を切る, 列を切る, 期待)
  let cases : Array[(String, String, Bool, Bool, Array[Array[@core.Value]]?)] = [
    (
      "Data",
      "A1:B3",
      false,
      false,
      Some([[Number(1.0), Empty], [Empty, Number(2.0)], [Empty, Empty]]),
    ),
    // 列全体は、控えの最後の行（2 行目）まで
    ("Data", "A1:A1048576", true, false, Some([[Number(1.0)], [Empty]])),
    // 控えより下だけを指す列全体でも、1 行は残す
    ("Data", "C5:C1048576", true, false, Some([[Empty]])),
    ("Gone", "A1:A2", false, false, Some([[Number(9.0)], [Error(Ref)]])),
    ("Nope", "A1:A2", false, false, None),
  ]
  for c in cases {
    assert_eq(
      book.values(c.0, r(c.1), clip_rows=c.2, clip_cols=c.3),
      c.4,
      msg=c.1,
    )
  }
}

///|
test "外部のブックの名前は、シートに限った名前を先に引き、無ければブック全体の名前" {
  let book = external_fixture()
  // (シート, 名前, 式)
  let cases : Array[(String?, String, String?)] = [
    (None, "rate", Some("'Data'!$B$2")),
    (Some("Gone"), "Rate", Some("'Gone'!$A$1")),
    (Some("Data"), "Rate", Some("'Data'!$B$2")),
    (Some("Data"), "Here", Some("'Data'!$A$1")),
    (None, "Here", None),
    (None, "Nope", None),
  ]
  for c in cases {
    assert_eq(book.name_text(c.0, c.1), c.2, msg=c.1)
  }
}
