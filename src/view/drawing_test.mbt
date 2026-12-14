///|
/// 図の答え（xcel drawing と sheets の drawing）を、偽の図を返す ReadSource で確かめる。

///|
fn two_sheets() -> @core.Workbook {
  let wb = @core.Workbook::new()
  for n in ["S", "T", "U", "V"] {
    wb.add_sheet(@core.SheetDraft::new(n)) |> ignore
  }
  wb
}

///|
fn cell(a : String) -> @core.CellRef {
  @core.CellRef::parse(a).unwrap()
}

///|
/// 種類ごとに 1 つの図を持つ S の図。
fn sample_drawing() -> @drawing.SheetDrawing {
  let item = (
    id : Int32,
    anchor : @drawing.Anchor?,
    box : @drawing.Box?,
    body : @drawing.Body,
  ) => {
    (
      { id: Some(id), name: "n\{id}", descr: "", anchor, box, rot: 0, body, } :
      @drawing.Item)
  }
  let box : @drawing.Box = { x: 1L, y: 2L, w: 3L, h: 4L, }
  {
    items: [
      item(
        2,
        Some(TwoCell(from=cell("B2"), to=cell("F10"))),
        Some(box),
        Shape(
          geom=Some("rect"),
          text="箱",
          fill=Some(Solid(rgb=Some("4472C4"), scheme=Some("accent1"))),
          line=Some(NoPaint),
          media=None,
        ),
      ),
      item(
        3,
        Some(OneCell(from=cell("A1"), to=None)),
        None,
        Connector(
          geom=None,
          start={ shape: Some(2), site: Some(3), at: Some((1L, 2L)), },
          end={ shape: None, site: None, at: None, },
          arrow=AtEnd,
          line=Some(Other(kind="gradFill")),
        ),
      ),
      item(
        4,
        Some(Absolute),
        None,
        Group(children=[
          item(5, None, Some(box), Picture(media=Some("xl/media/image1.png"))),
        ]),
      ),
      item(
        6,
        Some(OneCell(from=cell("C3"), to=Some(cell("D4")))),
        None,
        Chart(title=None),
      ),
      item(7, Some(Absolute), None, Graphic(uri="u")),
    ],
  }
}

///|
fn drawing_source(
  drawing : (String) -> @drawing.SheetDrawing? raise,
  media~ : Array[String] = [],
) -> @view.ReadSource {
  { ..plain_source(File, two_sheets()), drawing, unplaced_media: () => media, }
}

///|
test "drawing: 種類ごとの図を、決めた形の JSON にする" {
  let src = drawing_source(
    name => if name == "S" { Some(sample_drawing()) } else { None },
    media=["xl/media/image9.png"],
  )
  let got = @view.answer(Drawing(sheet=None), src)
  let want : Json = {
    "sheets": [
      {
        "sheet": "S",
        "objects": [
          {
            "id": 2,
            "name": "n2",
            "descr": "",
            "rot": 0,
            "anchor": { "kind": "two_cell", "from": "B2", "to": "F10" },
            "box": { "x": 1, "y": 2, "w": 3, "h": 4 },
            "kind": "shape",
            "geom": "rect",
            "text": "箱",
            "fill": { "type": "solid", "rgb": "4472C4", "scheme": "accent1" },
            "line": { "type": "none" },
            "media": null,
          },
          {
            "id": 3,
            "name": "n3",
            "descr": "",
            "rot": 0,
            "anchor": { "kind": "one_cell", "from": "A1", "to": null },
            "box": null,
            "kind": "connector",
            "geom": null,
            "start": { "shape": 2, "site": 3, "at": [1, 2] },
            "end": { "shape": null, "site": null, "at": null },
            "arrow": "end",
            "line": { "type": "other", "kind": "gradFill" },
          },
          {
            "id": 4,
            "name": "n4",
            "descr": "",
            "rot": 0,
            "anchor": { "kind": "absolute", "from": null, "to": null },
            "box": null,
            "kind": "group",
            "children": [
              {
                "id": 5,
                "name": "n5",
                "descr": "",
                "rot": 0,
                "rot": 0,
                "box": { "x": 1, "y": 2, "w": 3, "h": 4 },
                "kind": "picture",
                "media": "xl/media/image1.png",
              },
            ],
          },
          {
            "id": 6,
            "name": "n6",
            "descr": "",
            "rot": 0,
            "anchor": { "kind": "one_cell", "from": "C3", "to": "D4" },
            "box": null,
            "kind": "chart",
            "title": null,
          },
          {
            "id": 7,
            "name": "n7",
            "descr": "",
            "rot": 0,
            "anchor": { "kind": "absolute", "from": null, "to": null },
            "box": null,
            "kind": "graphic",
            "uri": "u",
          },
        ],
      },
    ],
    "unplaced_media": ["xl/media/image9.png"],
    "source": "file",
  }
  assert_eq(got, want)
}

///|
test "drawing: --sheet の有無、図の無いシート、空の部品、無いシート、読めない部品" {
  let empty : @drawing.SheetDrawing = { items: [], }
  let src = drawing_source(name => {
    match name {
      "S" => Some(sample_drawing())
      "T" => Some(empty)
      _ => None
    }
  })
  let sheets_of = (q : @view.ReadQuery) => {
    match @view.answer(q, src) {
      Object(o) =>
        match o.get("sheets") {
          Some(Array(list)) =>
            list.map(s => {
              guard s is Object(s) &&
                s.get("sheet") is Some(String(name)) &&
                s.get("objects") is Some(Array(objects)) else {
                abort("sheet でない")
              }
              (name, objects.length())
            })
          _ => abort("sheets が無い")
        }
      _ => abort("object でない")
    }
  }
  // 省くと図のあるシートだけ（空の部品の T と、部品の無い U は出ない）
  assert_eq(sheets_of(Drawing(sheet=None)), [("S", 5)])
  assert_eq(sheets_of(Drawing(sheet=Some("T"))), [("T", 0)])
  assert_eq(sheets_of(Drawing(sheet=Some("U"))), [("U", 0)])
  let refused = (q : @view.ReadQuery, src : @view.ReadSource) => {
    try {
      @view.answer(q, src) |> ignore
      None
    } catch {
      @view.ReadError(m) => Some(m)
    }
  }
  assert_true(refused(Drawing(sheet=Some("無い")), src) is Some(_))
  let broken = drawing_source(_ => fail("壊れた部品"))
  guard refused(Drawing(sheet=None), broken) is Some(m) else {
    fail("断らない")
  }
  assert_true(m.contains("壊れた部品"), msg=m)
  // 使われない画像が決められなくても、頼まれたシートの答えは返し、決められなかった理由を添える
  let bad_media = { ..src, unplaced_media: () => fail("壊れた zip"), }
  guard @view.answer(Drawing(sheet=Some("S")), bad_media) is Object(o) else {
    fail("object でない")
  }
  assert_eq(o.get("unplaced_media"), Some(Json::null()))
  guard o.get("unplaced_media_error") is Some(String(m)) else {
    fail("理由が無い")
  }
  assert_true(m.contains("壊れた zip"), msg=m)
}

///|
test "sheets: drawing は、図が無ければ（空の部品も）null、あれば種類ごとの数、読めなければ error で、ほかのシートは続く" {
  let src = drawing_source(name => {
    match name {
      "S" => Some(sample_drawing())
      "T" => fail("壊れた部品")
      "U" => Some({ items: [], })
      _ => None
    }
  })
  guard @view.answer(Sheets, src) is Array(list) else {
    fail("配列でない")
  }
  let drawings = list.map(s => {
    match s {
      Object(o) => o.get("drawing").unwrap()
      _ => abort("object でない")
    }
  })
  assert_eq(drawings[0], {
    "shapes": 1,
    "connectors": 1,
    "pictures": 1,
    "groups": 1,
    "charts": 1,
    "other": 1,
  })
  guard drawings[1] is Object(e) && e.get("error") is Some(String(m)) else {
    fail("error でない")
  }
  assert_true(m.contains("壊れた部品"), msg=m)
  assert_eq(drawings[2], Json::null())
  assert_eq(drawings[3], Json::null())
}

///|
test "drawing_reply_media: 答えの図とグループの子と使われない画像の名前を、重ねずに並べ、形が違えば断る" {
  let src = drawing_source(
    name => if name == "S" { Some(sample_drawing()) } else { None },
    media=["xl/media/image9.png", "xl/media/image1.png"],
  )
  assert_eq(
    @view.drawing_reply_media(@view.answer(Drawing(sheet=None), src)),
    Ok(["xl/media/image1.png", "xl/media/image9.png"]),
  )
  let bad : Array[(String, Json)] = [
    ("sheets が無い", { "objects": [] }),
    (
      "media が文字でない",
      {
        "sheets": [{ "sheet": "S", "objects": [{ "media": 1 }] }],
        "unplaced_media": [],
      },
    ),
    (
      "children が配列でない",
      {
        "sheets": [{ "sheet": "S", "objects": [{ "children": {} }] }],
        "unplaced_media": [],
      },
    ),
    ("unplaced_media が無い", { "sheets": [] }),
  ]
  for c in bad {
    assert_true(@view.drawing_reply_media(c.1) is Err(_), msg=c.0)
  }
  // 使われない画像を決められなかった答え（null）は、図の画像だけ
  assert_eq(
    @view.drawing_reply_media({ "sheets": [], "unplaced_media": null }),
    Ok([]),
  )
}
