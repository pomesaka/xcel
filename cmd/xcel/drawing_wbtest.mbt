///|
/// `xcel drawing` の引数、ファイルで読む答え、--out の画像の書き出し。

///|
/// シート S に、画像 image1.png の図と、使われない image2.png を持つブック。
fn picture_book() -> Bytes {
  let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let rels = (body : String) => {
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\{body}</Relationships>"
  }
  let mark = (tag : String, n : Int32) => {
    "<xdr:\{tag}><xdr:col>\{n}</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>\{n}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:\{tag}>"
  }
  let pic = "<xdr:pic><xdr:nvPicPr><xdr:cNvPr id=\"2\" name=\"図 1\" descr=\"写真\"/><xdr:cNvPicPr/></xdr:nvPicPr><xdr:blipFill><a:blip r:embed=\"rId1\"/></xdr:blipFill><xdr:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"10\" cy=\"20\"/></a:xfrm></xdr:spPr></xdr:pic>"
  let drawing = "<xdr:wsDr xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"\{rel}\">" +
    "<xdr:twoCellAnchor>\{mark("from", 1)}\{mark("to", 3)}\{pic}<xdr:clientData/></xdr:twoCellAnchor></xdr:wsDr>"
  let mut parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(@testbook.sheet_xml("", after="<drawing r:id=\"rId1\"/>")),
  )
  for
    p in [
      (
        "xl/worksheets/_rels/sheet1.xml.rels",
        rels(
          "<Relationship Id=\"rId1\" Type=\"\{rel}/drawing\" Target=\"../drawings/drawing1.xml\"/>",
        ),
      ),
      ("xl/drawings/drawing1.xml", drawing),
      (
        "xl/drawings/_rels/drawing1.xml.rels",
        rels(
          "<Relationship Id=\"rId1\" Type=\"\{rel}/image\" Target=\"../media/image1.png\"/>",
        ),
      ),
      ("xl/media/image1.png", "PNG1"),
      ("xl/media/image2.png", "PNG2"),
    ] {
    parts = @testbook.with_part(parts, p.0, Some(p.1))
  }
  @testbook.build(parts)
}

///|
test "parse_cli: drawing はブックのパスと --sheet と --as graph と --out を読み、ほかは断る" {
  let ok : Array[(Array[String], Command)] = [
    (
      ["drawing", "b.xlsx"],
      Drawing(path="b.xlsx", sheet=None, graph=false, out=None),
    ),
    (
      ["drawing", "b.xlsx", "--sheet", "S", "--out", "d"],
      Drawing(path="b.xlsx", sheet=Some("S"), graph=false, out=Some("d")),
    ),
    (
      ["drawing", "b.xlsx", "--as", "graph", "--out", "d"],
      Drawing(path="b.xlsx", sheet=None, graph=true, out=Some("d")),
    ),
  ]
  for c in ok {
    assert_eq(local_args(c.0), c.1, msg=c.0.join(" "))
  }
  let bad = [
    ["drawing"],
    ["drawing", "a", "b"],
    ["drawing", "b", "--out"],
    ["drawing", "b", "--sheet"],
    ["drawing", "b", "--range", "A1"],
    ["drawing", "b", "-o", "d"],
    ["drawing", "b", "--as", "xwb"],
    ["drawing", "b", "--as"],
  ]
  for args in bad {
    let _ = local_args(args) catch { UsageError(_) => continue }
    fail("accepted \{args.join(" ")}")
  }
}

///|
test "drawing: ファイルを読む答えは source が file で、使われない画像も並べる" {
  let book = picture_book()
  let out = execute(local_args(["drawing", "b.xlsx"]), _ => book)
  assert_eq(@json.parse(out.stdout), {
    "sheets": [
      {
        "sheet": "S",
        "objects": [
          {
            "id": 2,
            "name": "図 1",
            "descr": "写真",
            "rot": 0,
            "anchor": { "kind": "two_cell", "from": "B2", "to": "D4" },
            "box": { "x": 0, "y": 0, "w": 10, "h": 20 },
            "kind": "picture",
            "media": "xl/media/image1.png",
          },
        ],
      },
    ],
    "unplaced_media": ["xl/media/image2.png"],
    "source": "file",
  })
  // 無いシートは断る
  let refused = try {
    execute(local_args(["drawing", "b.xlsx", "--sheet", "無い"]), _ => book)
    |> ignore
    false
  } catch {
    UsageError(_) => true
    _ => false
  }
  assert_true(refused)
}

///|
test "drawing --as graph: ファイルから読んだ図を構成図の形で答え、--out の画像の一覧も nodes から読む" {
  let book = picture_book()
  let out = execute(local_args(["drawing", "b.xlsx", "--as", "graph"]), _ =>
    book)
  let got = @json.parse(out.stdout)
  assert_eq(got, {
    "sheets": [
      {
        "sheet": "S",
        "nodes": [
          {
            "id": 2,
            "kind": "picture",
            "name": "図 1",
            "descr": "写真",
            "anchor": { "kind": "two_cell", "from": "B2", "to": "D4" },
            "media": "xl/media/image1.png",
            "box": { "x": 0, "y": 0, "w": 10, "h": 20 },
            "rot": 0,
            "parents": [],
            "labels": [],
          },
        ],
        "edges": [],
        "junctions": [],
      },
    ],
    "unplaced_media": ["xl/media/image2.png"],
    "source": "file",
  })
  assert_eq(media_targets(got, "d").map(t => t.0), [
    "xl/media/image1.png", "xl/media/image2.png",
  ])
}

///|
test "media_targets: 図とグループの子と使われない画像を、重ねずに、名前の末尾で書く先に並べる" {
  let reply : Json = {
    "sheets": [
      {
        "sheet": "S",
        "objects": [
          { "kind": "picture", "media": "xl/media/a.png" },
          { "kind": "shape", "media": "xl/media/a.png" },
          { "kind": "shape", "media": null },
          {
            "kind": "group",
            "children": [{ "kind": "picture", "media": "xl/media/b.png" }],
          },
        ],
      },
    ],
    "unplaced_media": ["xl/media/c.png"],
  }
  assert_eq(media_targets(reply, "out/"), [
    ("xl/media/a.png", "out/a.png"),
    ("xl/media/b.png", "out/b.png"),
    ("xl/media/c.png", "out/c.png"),
  ])
  assert_eq(with_files({ "sheets": [] }, [("xl/media/a.png", "out/a.png")]), {
    "sheets": [],
    "files": { "xl/media/a.png": "out/a.png" },
  })
  // 違う部品の末尾が同じなら、片方を落とさずに断る
  let clash : Json = {
    "sheets": [],
    "unplaced_media": ["xl/media/a.png", "xl/other/a.png"],
  }
  let refused = try {
    media_targets(clash, "out") |> ignore
    false
  } catch {
    UsageError(_) => true
  }
  assert_true(refused)
}

///|
async test "extract_media: 画像をフォルダに書き、files を足す。1 つでも既にあれば何も書かずに断る" {
  let base = "_build/extract_media_test"
  let book = "\{base}/b.xlsx"
  let dir = "\{base}/out"
  @fs.mkdir(dir, recursive=true, allow_existing=true)
  for n in ["image1.png", "image2.png"] {
    @fs.remove("\{dir}/\{n}", allow_missing=true)
  }
  defer (for n in ["image1.png", "image2.png"] {
    @fs.remove("\{dir}/\{n}", allow_missing=true)
  })
  let bytes = picture_book()
  write_file(book, bytes)
  let reply = execute(local_args(["drawing", book]), _ => bytes).stdout
  let out = @json.parse(extract_media(book, reply, dir))
  assert_true(@fs.read_binary("\{dir}/image1.png") == b"PNG1")
  assert_true(@fs.read_binary("\{dir}/image2.png") == b"PNG2")
  guard out is Object(o) else { fail("object でない") }
  assert_eq(
    o.get("files"),
    Some({
      "xl/media/image1.png": "\{dir}/image1.png",
      "xl/media/image2.png": "\{dir}/image2.png",
    }),
  )
  let refusal = async fn(dir : String) -> String {
    try {
      extract_media(book, reply, dir) |> ignore
      ""
    } catch {
      UsageError(m) => m
      e => "\{e}"
    }
  }
  // image1.png だけを消すと、後に書く image2.png がぶつかるので、先の image1.png も書かない
  @fs.remove("\{dir}/image1.png")
  let m = refusal(dir)
  assert_true(m.contains("\{dir}/image2.png"), msg=m)
  assert_false(@fs.exists("\{dir}/image1.png"))
  let missing = "\{base}/無い"
  assert_true(refusal(missing).contains(missing))
}

///|
test "check_graph_reply: 構成図の形でない答え（graph を知らない古い xcel-serve の objects の形）は断る" {
  check_graph_reply(
    "{\"sheets\":[{\"sheet\":\"S\",\"nodes\":[],\"edges\":[],\"junctions\":[]}],\"source\":\"server\"}",
  )
  check_graph_reply("{\"sheets\":[],\"source\":\"server\"}")
  let bad = [
    "{\"sheets\":[{\"sheet\":\"S\",\"objects\":[]}],\"source\":\"server\"}", "{\"source\":\"server\"}",
    "読めない",
  ]
  for r in bad {
    let _ = check_graph_reply(r) catch { UsageError(_) => continue }
    fail("断らない: \{r}")
  }
}
