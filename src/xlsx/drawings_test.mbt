///|
/// 1 枚のシート S の worksheet の直下に after を書き、関係 rels（Relationship の並び）と部品 extra を足したブック。
fn drawing_book(
  after : String,
  rels : String,
  extra : Array[(String, String)],
) -> @xlsx.Book raise {
  let mut parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(@testbook.sheet_xml("", after~)),
  )
  if rels != "" {
    parts = @testbook.with_part(
      parts,
      "xl/worksheets/_rels/sheet1.xml.rels",
      Some(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\{rels}</Relationships>",
      ),
    )
  }
  for p in extra {
    parts = @testbook.with_part(parts, p.0, Some(p.1))
  }
  @xlsx.Book::open(@testbook.build(parts))
}

///|
test "has_drawings: シートの図（アンカーのある図、メモでない VML の図形、背景の画像など）を持つかを読む" {
  let rel = (id : String, kind : String, target : String) => {
    "<Relationship Id=\"\{id}\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\{kind}\" Target=\"\{target}\"/>"
  }
  let wsdr = (body : String) => {
    "<xdr:wsDr xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\">\{body}</xdr:wsDr>"
  }
  let vml = (object_type : String) => {
    "<xml xmlns:v=\"urn:schemas-microsoft-com:vml\" xmlns:x=\"urn:schemas-microsoft-com:office:excel\"><v:shape id=\"s\"><x:ClientData ObjectType=\"\{object_type}\"><x:Anchor>1, 0, 1, 0, 2, 0, 2, 0</x:Anchor><x:Row>0</x:Row><x:Column>0</x:Column></x:ClientData></v:shape></xml>"
  }
  let drawing_rel = rel("rId1", "drawing", "../drawings/drawing1.xml")
  let vml_rel = rel("rId2", "vmlDrawing", "../drawings/vmlDrawing1.vml")
  // (名前, worksheet の直下の子, 関係, 部品, 図を持つか)
  let cases : Array[(String, String, String, Array[(String, String)], Bool)] = [
    ("図が無い", "", "", [], false),
    (
      "アンカーのある図（グラフ、画像、図形）",
      "<drawing r:id=\"rId1\"/>",
      drawing_rel,
      [("xl/drawings/drawing1.xml", wsdr("<xdr:twoCellAnchor/>"))],
      true,
    ),
    (
      "1 つのセルに置いた図",
      "<drawing r:id=\"rId1\"/>",
      drawing_rel,
      [("xl/drawings/drawing1.xml", wsdr("<xdr:oneCellAnchor/>"))],
      true,
    ),
    // Excel が図を消した後に残す空の部品
    (
      "アンカーの無い空の図",
      "<drawing r:id=\"rId1\"/>",
      drawing_rel,
      [("xl/drawings/drawing1.xml", wsdr(""))],
      false,
    ),
    (
      "メモだけの VML",
      "<legacyDrawing r:id=\"rId2\"/>",
      vml_rel,
      [("xl/drawings/vmlDrawing1.vml", vml("Note"))],
      false,
    ),
    (
      "フォームのボタンの VML",
      "<legacyDrawing r:id=\"rId2\"/>",
      vml_rel,
      [("xl/drawings/vmlDrawing1.vml", vml("Button"))],
      true,
    ),
    // ヘッダーとフッターの画像はシートの上に出ない
    (
      "ヘッダーの画像だけ",
      "<legacyDrawingHF r:id=\"rId2\"/>",
      vml_rel,
      [("xl/drawings/vmlDrawing1.vml", vml("Pict"))],
      false,
    ),
    (
      "背景の画像",
      "<picture r:id=\"rId3\"/>",
      rel("rId3", "image", "../media/image1.png"),
      [],
      true,
    ),
    // 読めないときは、空と誤って言わないよう持つとする
    ("関係の無い図", "<drawing r:id=\"rId1\"/>", "", [], true),
    ("部品の無い図", "<drawing r:id=\"rId1\"/>", drawing_rel, [], true),
    ("部品の無い VML", "<legacyDrawing r:id=\"rId2\"/>", vml_rel, [], true),
    (
      "v: の接頭辞で書いていない VML",
      "<legacyDrawing r:id=\"rId2\"/>",
      vml_rel,
      [
        (
          "xl/drawings/vmlDrawing1.vml", "<xml xmlns:o=\"urn:schemas-microsoft-com:vml\"><o:shape><ClientData ObjectType=\"Note\"/></o:shape></xml>",
        ),
      ],
      true,
    ),
  ]
  for c in cases {
    let book = drawing_book(c.1, c.2, c.3)
    assert_eq(book.workbook.sheet("S").unwrap().has_drawings(), c.4, msg=c.0)
  }
}

///|
test "has_drawings: グラフだけのシート（chartsheet）は Chart の種類で読み、セルも図の事実も持たない" {
  let book = @xlsx.Book::open(@testbook.sample())
  let chart = book.workbook.sheet("グラフ").unwrap()
  assert_eq(chart.kind(), Chart)
  assert_eq(chart.content_cells().take(1).count(), 0)
  assert_false(chart.has_drawings())
  // 空の図の部品だけを持つワークシート
  assert_false(book.workbook.sheet("タスク").unwrap().has_drawings())
}
