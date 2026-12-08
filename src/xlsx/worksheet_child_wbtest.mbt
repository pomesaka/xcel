///|
test "worksheet_children は 39 の子を CT_Worksheet の順に 1 つずつ持ち、宣言の順と食い違わない" {
  assert_eq(worksheet_children.length(), 39)
  for i in 1..<worksheet_children.length() {
    assert_true(
      worksheet_children[i - 1].1 < worksheet_children[i].1,
      msg=worksheet_children[i].0,
    )
  }
  for p in worksheet_children {
    assert_true(WorksheetChild::parse(p.0) == Some(p.1), msg=p.0)
  }
  assert_true(WorksheetChild::parse("AlternateContent") is None)
}

///|
test "lines() が Replayed の子は、どれも replay に書き直しの枝を持つ" {
  let sheet = @core.Sheet::new("S")
  let missing = []
  for p in worksheet_children {
    guard p.1.lines() is Replayed else { continue }
    let text = "<\{p.0}/>"
    let cx : ReplayCx = {
      part: "sheet.xml",
      src: Src::of_string(text),
      sheet,
      before: { freeze: None, auto_filter: None, },
      edits: { lines: [], renames: [], },
      moves: [],
      cols_move: false,
    }
    let c : TopChild = {
      name: p.0,
      span: {
        start: 0,
        tag_end: text.length(),
        close: None,
        end: text.length(),
      },
      attrs: Map([]),
    }
    (p.1.replay(cx, c) |> ignore) catch {
      e => if "\{e}".contains(NO_REWRITE) { missing.push(p.0) }
    }
  }
  assert_eq(missing, [])
}
