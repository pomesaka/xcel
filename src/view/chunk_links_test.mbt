///|
test "chunk_links: 値のあるセルは式、部品、文字の順で 1 つ、空のセルは掛かる部品の範囲を塊で切って載せる" {
  let wb = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
  let put = fn(a1 : String, v : @core.Value) {
    s.set(@core.CellRef::parse(a1).unwrap(), @core.Cell::new(v)).unwrap()
  }
  put("A1", Text("https://text.example/"))
  put("B1", Text("https://text.example/"))
  put("C1", Text("plain"))
  // 式のセルだけ HYPERLINK の行き先を聞く（E2 は式が無いので聞かない）
  s
  .set(
    @core.CellRef::parse("D1").unwrap(),
    @core.Cell::new(
      Number(1.0),
      formula=@core.Formula::normal("HYPERLINK(\"x\")"),
    ),
  )
  .unwrap()
  put("E2", Number(2.0))
  put("A2", Text("notes/x.md"))
  let _ = wb.add_sheet(s)
  let sheet = wb.sheet("S").unwrap()
  let r = (a : String) => @core.Range::parse(a).unwrap()
  let parts = [
    (r("B1:B1"), "https://part.example/"),
    (r("C1:E100"), "#S!A1"),
    // 塊の外の範囲は載せない
    (r("Z200"), "https://far.example/"),
  ]
  let formula = (at : @core.CellRef) => {
    if at == @core.CellRef::parse("D1").unwrap() ||
      at == @core.CellRef::parse("E2").unwrap() {
      Some("https://formula.example/")
    } else {
      None
    }
  }
  let got = @view.chunk_links(sheet, r("A1:F10"), parts, formula)
  assert_eq(got, [
    // 値のあるセル（行、列の順）
    (r("A1"), "https://text.example/"),
    (r("B1"), "https://part.example/"),
    (r("C1"), "#S!A1"),
    (r("D1"), "https://formula.example/"),
    (r("A2"), "notes/x.md"),
    (r("E2"), "#S!A1"),
    // 部品の範囲を塊で切ったもの。値のあるセルには上の行が先に当たる
    (r("B1"), "https://part.example/"),
    (r("C1:E10"), "#S!A1"),
  ])
  // JSON に書いて読み戻すと同じ
  assert_eq(@view.read_links(@view.links_json(got)), got)
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  assert_eq(@view.link_at(got, at("D6")), Some("#S!A1"))
  assert_eq(@view.link_at(got, at("D1")), Some("https://formula.example/"))
  assert_eq(@view.link_at(got, at("F6")), None)
}
