///|
/// 出来事を、種類と名前と、返した後の depth の短い綴りにする。
fn event_label(ev : @xml.Event, depth : Int32) -> String {
  let kind = match ev {
    Decl(_) => "decl"
    StartTag(t) =>
      (if t.self_closing { "empty " } else { "start " }) +
      @xml.utf8_string(t.name)
    EndTag(name~, ..) => "end " + @xml.utf8_string(name)
    Text(_) => "text"
    CData(_) => "cdata"
    Comment(_) => "comment"
    Pi(target~, ..) => "pi " + @xml.utf8_string(target)
    Doctype(_) => "doctype"
  }
  "\{kind}@\{depth}"
}

///|
test "Reader は出来事を文書の順に返し、最後は None" {
  let src = "<?xml version=\"1.0\"?>\n<!DOCTYPE r><!-- c --><r><a><b/>t<![CDATA[x]]></a><?p d?></r>\n"
  let r = @xml.Reader(@utf8.encode(src))
  let got = []
  while r.next() is Some(ev) {
    got.push(event_label(ev, r.depth()))
  }
  assert_eq(got, [
    "decl@0", "text@0", "doctype@0", "comment@0", "start r@1", "start a@2", "empty b@2",
    "text@2", "cdata@2", "end a@1", "pi p@1", "end r@0", "text@0",
  ])
  assert_true(r.next() is None)
}

///|
test "Reader の出来事の範囲をつなぐと、元の文字列に戻る" {
  for src in roundtrip_cases {
    let bytes = @utf8.encode(src)
    let r = @xml.Reader(bytes)
    let buf = Buffer()
    let mut prev_end = 0
    while r.next() is Some(_) {
      assert_eq(r.event_start(), prev_end)
      prev_end = r.event_end()
      buf.write_bytesview(bytes[r.event_start():r.event_end()])
    }
    assert_eq(buf.to_bytes(), bytes)
  }
}

///|
test "Reader の範囲で要素を1つ差し替えると、ほかは元のまま" {
  let src = "<sheetData><row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\" s='2'><v>2</v></c><c r=\"C1\"/></row></sheetData>"
  let bytes = @utf8.encode(src)
  let r = @xml.Reader(bytes)
  let mut start = -1
  let mut end = -1
  while r.next() is Some(ev) {
    match ev {
      StartTag(t) if t.name == b"c" && t.attr(b"r") == Some(b"B1"[:]) =>
        start = r.event_start()
      EndTag(name=b"c", ..) if start >= 0 && end < 0 => end = r.event_end()
      _ => ()
    }
  }
  let replaced = @xml.utf8_string(bytes[0:start]) +
    "<c r=\"B1\"><v>9</v></c>" +
    @xml.utf8_string(bytes[end:])
  assert_eq(
    replaced, "<sheetData><row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><v>9</v></c><c r=\"C1\"/></row></sheetData>",
  )
  let row = @xml.parse(replaced).root().elements().to_array()[0]
  assert_eq(row.elements().map(c => c.text()).to_array(), ["1", "9", ""])
}
