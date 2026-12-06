///|
test "next_sheet_name: シートの数の次の番号から、使われていない番号を探す" {
  // (今のシート, 期待)
  let cases : Array[(Array[String], String)] = [
    (["Data"], "Sheet2"),
    (["Sheet1", "Sheet2"], "Sheet3"),
    (["Sheet1", "sheet3"], "Sheet4"),
    (["A", "Sheet3", "Sheet4"], "Sheet5"),
  ]
  for c in cases {
    assert_eq(next_sheet_name(c.0), c.1, msg=c.1)
  }
}

///|
test "sheet_after_edit: 今のシートが残ればそれ、消えれば同じ位置のシート" {
  // (名前, 編集, 今のシート, 前の位置, 編集の後のタブ, 期待)
  let cases : Array[
    (String, @core.SheetEdit, String, Int32, Array[String], String?),
  ] = [
    (
      "ほかのシートを足した",
      Add(name="C"),
      "A",
      0,
      ["A", "B", "C"],
      Some("A"),
    ),
    (
      "今のシートの名前を変えた",
      Rename(from="A", to="X"),
      "A",
      0,
      ["X", "B"],
      Some("X"),
    ),
    (
      "真ん中の今のシートを消した",
      Delete(name="B"),
      "B",
      1,
      ["A", "C"],
      Some("C"),
    ),
    (
      "最後の今のシートを消した",
      Delete(name="C"),
      "C",
      2,
      ["A", "B"],
      Some("B"),
    ),
    (
      "ほかのシートの名前を変えた",
      Rename(from="B", to="X"),
      "A",
      0,
      ["A", "X"],
      Some("A"),
    ),
    ("タブが無くなった", Delete(name="A"), "A", 0, [], None),
    (
      "ほかのシートを消した",
      Delete(name="A"),
      "B",
      1,
      ["B"],
      Some("B"),
    ),
  ]
  for c in cases {
    assert_eq(sheet_after_edit(c.1, c.2, c.3, c.4), c.5, msg=c.0)
  }
}

///|
test "History::apply_sheet_edit: 名前を変えたシートの 1 歩は新しい名前に、消したシートの 1 歩は捨て、式も直す" {
  let w = fn(before : @view.Entry) -> @view.Written {
    {
      at: { row: 0, col: 0, },
      before,
      after: Value(Empty),
      style_before: None,
      style_after: None,
      before_kind: None,
    }
  }
  // 元に戻すの列は S（T を指す式）と T、やり直すの列は S（小文字の t を指す式）と T
  let fresh = fn() -> History {
    {
      undo: [
        Write(sheet="S", written=[w(Formula("T!A1+1"))], fit=None),
        Write(sheet="T", written=[w(Value(Number(1.0)))], fit=None),
      ],
      redo: [
        Write(sheet="S", written=[w(Formula("t!B2"))], fit=None),
        step_at("T", [2]),
      ],
    }
  }
  let befores = (list : Array[Step]) => {
    list.map(s => (sheet_of(s), written_of(s)[0].before))
  }
  // (名前, 編集, 捨てた歩の数, 元に戻すの列, やり直すの列)
  let cases : Array[
    (
      String,
      @core.SheetEdit,
      Int32,
      Array[(String, @view.Entry)],
      Array[(String, @view.Entry)],
    ),
  ] = [
    (
      "名前の変更は、シートと、大文字小文字の違う参照も新しい名前にする",
      Rename(from="T", to="U"),
      0,
      [("S", Formula("U!A1+1")), ("U", Value(Number(1.0)))],
      [("S", Formula("U!B2")), ("U", Value(Empty))],
    ),
    (
      "削除は、そのシートの歩を捨て、参照を #REF! にする",
      Delete(name="T"),
      2,
      [("S", Formula("#REF!+1"))],
      [("S", Formula("#REF!"))],
    ),
    (
      "足すのは何も変えない",
      Add(name="V"),
      0,
      [("S", Formula("T!A1+1")), ("T", Value(Number(1.0)))],
      [("S", Formula("t!B2")), ("T", Value(Empty))],
    ),
  ]
  for c in cases {
    let h = fresh()
    assert_eq(h.apply_sheet_edit(c.1, sheets=[]), c.2, msg=c.0)
    assert_eq(befores(h.undo), c.3, msg=c.0)
    assert_eq(befores(h.redo), c.4, msg=c.0)
  }
}

///|
test "dropped_sheet_steps_text: 捨てた歩があれば件数を出す" {
  assert_eq(dropped_sheet_steps_text(0), None)
  assert_eq(
    dropped_sheet_steps_text(2),
    Some(
      "シートが消されたので、そのシートに書いた 2 件の操作を元に戻せなくなった",
    ),
  )
}
