///|
/// cols_parts のシート S を開き、change を当てて保存した S の部品の文字と、保存を読み直したブック。
fn sized(
  change : (@core.CellWriter, @core.Sheet) -> Unit raise,
) -> (String, @core.Workbook) raise {
  let book = @xlsx.Book::open(@testbook.build(cols_parts()))
  change(book.workbook.setup_writer(), book.workbook.sheet("S").unwrap())
  let out = book.save()
  (
    unzip(out).get("xl/worksheets/sheet1.xml").unwrap(),
    @xlsx.Book::open(out).workbook,
  )
}

///|
test "列の幅を替えて保存すると、元の <col> を写して範囲と幅だけを替え、読み直すと今のモデルと同じ" {
  // (名前, 替え方, S の部品に含む文字)
  let cases : Array[(String, (@core.Sheet) -> Unit raise, String)] = [
    (
      "元の <col> の幅",
      s => s.set_column_width(1, 1, Some(30.5)).unwrap(),
      "<cols><col min=\"2\" max=\"2\" width=\"30.5\" customWidth=\"1\"/><col min=\"4\" max=\"5\" width=\"9\" style=\"1\"/></cols>",
    ),
    (
      "<col> の一部だけ。書式は残す",
      s => s.set_column_width(4, 4, Some(12.0)).unwrap(),
      "<col min=\"4\" max=\"4\" width=\"9\" style=\"1\"/><col min=\"5\" max=\"5\" width=\"12\" style=\"1\" customWidth=\"1\"/></cols>",
    ),
    (
      "情報の無い列",
      s => s.set_column_width(6, 7, Some(4.0)).unwrap(),
      "<col min=\"4\" max=\"5\" width=\"9\" style=\"1\"/><col min=\"7\" max=\"8\" width=\"4\" customWidth=\"1\"/></cols>",
    ),
    (
      "既定の幅に戻すと、幅だけの <col> は消える",
      s => s.set_column_width(0, 2, None).unwrap(),
      "<cols><col min=\"4\" max=\"5\" width=\"9\" style=\"1\"/></cols>",
    ),
  ]
  for c in cases {
    let mut want = []
    let (xml, reopened) = sized((_, s) => {
      (c.1)(s)
      want = s.columns()
    })
    assert_true(xml.contains(c.2), msg=c.0 + ": " + xml)
    assert_eq(reopened.sheet("S").unwrap().columns(), want, msg=c.0)
  }
}

///|
test "<cols> の無いシートに幅を足すと、sheetData の前に <cols> を書く" {
  let book = @xlsx.Book::open(@testbook.build(wb_parts()))
  sheet_of(book).set_column_width(2, 2, Some(15.0)).unwrap()
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    xml.contains(
      "<cols><col min=\"3\" max=\"3\" width=\"15\" customWidth=\"1\"/></cols><sheetData>",
    ),
    msg=xml,
  )
}

///|
test "行の高さを替えて保存すると、行の ht と customHeight だけを書き、ほかの属性とセルは元のまま" {
  // (名前, 替え方, S の部品に含む文字)
  let cases : Array[(String, (@core.Sheet) -> Unit raise, String)] = [
    (
      "元の行",
      s => s.set_row_height(0, 0, Some(Custom(30.0))).unwrap(),
      "<row r=\"1\" spans=\"1:6\" ht=\"30\" customHeight=\"1\"><c r=\"A1\"><v>1</v></c>",
    ),
    (
      "元に無い行",
      s => s.set_row_height(4, 5, Some(Custom(7.5))).unwrap(),
      "</row><row r=\"5\" ht=\"7.5\" customHeight=\"1\"/><row r=\"6\" ht=\"7.5\" customHeight=\"1\"/></sheetData>",
    ),
  ]
  for c in cases {
    let (xml, reopened) = sized((_, s) => (c.1)(s))
    assert_true(xml.contains(c.2), msg=c.0 + ": " + xml)
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    (c.1)(book.workbook.sheet("S").unwrap())
    assert_eq(
      reopened.sheet("S").unwrap().rows_with_info(),
      book.workbook.sheet("S").unwrap().rows_with_info(),
      msg=c.0,
    )
  }
  // 高さを既定に戻すと、ht と customHeight を外し、元と同じ文字になる
  let book = @xlsx.Book::open(@testbook.build(cols_parts()))
  let s = book.workbook.sheet("S").unwrap()
  s.set_row_height(0, 0, Some(Custom(30.0))).unwrap()
  let once = @xlsx.Book::open(book.save())
  once.workbook.sheet("S").unwrap().set_row_height(0, 0, None).unwrap()
  assert_eq(
    unzip(once.save()).get("xl/worksheets/sheet1.xml"),
    unzip(@testbook.build(cols_parts())).get("xl/worksheets/sheet1.xml"),
  )
}

///|
test "列と行を隠して保存すると、<col> と <row> に hidden を書き、読み直すと今のモデルと同じ" {
  // (名前, 替え方, S の部品に含む文字)
  let cases : Array[
    (String, (@core.CellWriter, @core.Sheet) -> Unit raise, String),
  ] = [
    (
      "元の <col> を隠す。幅と書式は残す",
      (w, s) => w.set_column_hidden(s, 3, 4, true).unwrap(),
      "<col min=\"4\" max=\"5\" width=\"9\" style=\"1\" hidden=\"1\"/>",
    ),
    (
      "情報の無い列を隠すと、幅の無い <col> を足す",
      (w, s) => w.set_column_hidden(s, 9, 9, true).unwrap(),
      "<col min=\"10\" max=\"10\" hidden=\"1\"/></cols>",
    ),
    (
      "隠した列を見せると hidden を外す",
      (w, s) => {
        w.set_column_hidden(s, 1, 1, true).unwrap()
        w.set_column_hidden(s, 1, 1, false).unwrap()
      },
      "<cols><col min=\"2\" max=\"2\" width=\"20\" customWidth=\"1\"/>",
    ),
    (
      "元に無い行を隠すと、隠れた空の行を足す",
      (w, s) => w.set_row_hidden(s, 2, 2, true).unwrap(),
      "<row r=\"3\" hidden=\"1\"/>",
    ),
    (
      "元にある行を隠すと、<row> の開始タグに hidden を足す",
      (w, s) => w.set_row_hidden(s, 0, 0, true).unwrap(),
      "<row r=\"1\" spans=\"1:6\" hidden=\"1\">",
    ),
  ]
  for c in cases {
    let mut want = []
    let mut want_rows = []
    let (xml, reopened) = sized((w, s) => {
      (c.1)(w, s)
      want = s.columns()
      want_rows = s.rows_with_info()
    })
    assert_true(xml.contains(c.2), msg=c.0 + ": " + xml)
    let r = reopened.sheet("S").unwrap()
    assert_eq(r.columns(), want, msg=c.0)
    assert_eq(r.rows_with_info(), want_rows, msg=c.0)
  }
}

///|
test "列の書式とグループの変更も保存し、読み直すと今の列の情報と同じ" {
  let outlined = (min : Int32, max : Int32) => {
    let c : @core.ColumnInfo = {
      min,
      max,
      width: None,
      hidden: false,
      style: Some(1),
      outline_level: 1,
      collapsed: true,
    }
    c
  }
  // (名前, 替え方)
  let cases : Array[(String, (@core.CellWriter, @core.Sheet) -> Unit raise)] = [
    (
      "元の <col> をグループにする",
      (w, s) => {
        s.set_column_width(1, 1, None).unwrap()
        w.add_columns(s, outlined(1, 1)) |> ignore
      },
    ),
    (
      "元に無い列をグループにする",
      (w, s) => w.add_columns(s, outlined(9, 9)) |> ignore,
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    let s = book.workbook.sheet("S").unwrap()
    (c.1)(book.workbook.setup_writer(), s)
    let reopened = @xlsx.Book::open(book.save())
    assert_eq(
      reopened.workbook.sheet("S").unwrap().columns(),
      s.columns(),
      msg=c.0,
    )
  }
}

///|
test "乱数の幅と高さと隠れと、行と列の編集を混ぜて保存して読み直すと、今のモデルと同じ" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xlsx-sizes-roundtrip-000032")
  for round in 0..<60 {
    let parts = if round % 2 == 0 { cols_parts() } else { rows_parts() }
    let book = @xlsx.Book::open(@testbook.build(parts))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let s = book.workbook.sheet("S").unwrap()
    for _ in 0..<(1 + rng.int(limit=4)) {
      let a = rng.int(limit=8)
      let b = a + rng.int(limit=3)
      let size = if rng.int(limit=4) == 0 {
        None
      } else {
        Some((1 + rng.int(limit=40)).to_double() / 2.0)
      }
      match rng.int(limit=5) {
        0 => s.set_column_width(a, b, size).unwrap()
        1 => {
          // 中身に合わせた高さ（customHeight の無い ht）も混ぜる
          let fitted = rng.boolean()
          let h = size.map(h => {
            if fitted {
              @core.Fitted(h)
            } else {
              @core.Custom(h)
            }
          })
          s.set_row_height(a, b, h).unwrap()
        }
        2 => calc.set_hidden("S", Cols, a, b, rng.boolean()).unwrap() |> ignore
        3 => calc.set_hidden("S", Rows, a, b, rng.boolean()).unwrap() |> ignore
        _ => {
          let axis : @core.Axis = if rng.boolean() { Rows } else { Cols }
          let edit : @core.LineEdit = if rng.boolean() {
            Insert(axis~, at=a, count=1, across=Whole)
          } else {
            Delete(axis~, at=a, count=1, across=Whole)
          }
          calc.edit_lines("S", edit).unwrap() |> ignore
        }
      }
    }
    match (Ok(book.save()) catch { e => Err(e) }) {
      Ok(out) => {
        let reopened = @xlsx.Book::open(out).workbook
        assert_eq(
          model_view(reopened),
          model_view(book.workbook),
          msg="round \{round}",
        )
        assert_eq(
          column_view(reopened),
          column_view(book.workbook),
          msg="round \{round}",
        )
      }
      // 固定した行か列を全部消した編集だけは、保存を断る
      Err(e) =>
        assert_true("\{e}".contains("frozen"), msg="round \{round}: \{e}")
    }
  }
}

///|
test "元にある行の書式とグループの変更も保存し、読み直すと今の行の情報と同じ" {
  // (名前, 行の情報)
  let cases : Array[(String, @core.RowInfo?)] = [
    (
      "グループにして書式を付ける",
      Some({
        height: None,
        hidden: true,
        style: Some(1),
        outline_level: 2,
        collapsed: true,
      }),
    ),
    ("情報を外す", None),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(rows_parts()))
    let s = book.workbook.sheet("S").unwrap()
    let w = book.workbook.setup_writer()
    // 1 行目と 6 行目（高さ 30 と書式）は、元の部品にある行
    w.set_row_info(s, 0, c.1).unwrap()
    w.set_row_info(s, 5, c.1).unwrap()
    let reopened = @xlsx.Book::open(book.save())
    assert_eq(
      reopened.workbook.sheet("S").unwrap().rows_with_info(),
      s.rows_with_info(),
      msg=c.0,
    )
  }
}

///|
/// 中身に合わせた高さ（ht だけ）と手で決めた高さ（customHeight）の行が混ざったシート。Excel の書く形をまねる。
fn mixed_heights_bytes() -> Bytes {
  @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        @testbook.sheet_xml(
          "<row r=\"1\" spans=\"1:3\" ht=\"30\"><c r=\"A1\"><v>1</v></c></row>" +
          "<row r=\"2\" spans=\"1:3\" ht=\"20\" customHeight=\"1\"><c r=\"A2\"><v>2</v></c></row>" +
          "<row r=\"3\" spans=\"1:3\" ht=\"24\" customHeight=\"0\"><c r=\"A3\"><v>3</v></c></row>" +
          "<row r=\"4\" spans=\"1:3\" ht=\"18\" customHeight=\"true\"><c r=\"A4\"><v>4</v></c></row>",
        ),
      ),
    ),
  )
}

///|
test "customHeight の有無で、手で決めた高さと中身に合わせた高さを分けて読み、変えずに保存すると元と同じバイト列" {
  let bytes = mixed_heights_bytes()
  let book = @xlsx.Book::open(bytes)
  let s = book.workbook.sheet_at(0).unwrap()
  assert_eq([0, 1, 2, 3, 4].map(r => s.row_height_kind(r)), [
    Some(Fitted(30.0)),
    Some(Custom(20.0)),
    Some(Fitted(24.0)),
    Some(Custom(18.0)),
    None,
  ])
  // 種類によらず、書かれた高さの数を返す
  assert_eq(s.custom_row_height(0), Some(30.0))
  assert_eq(s.row_height(1), 20.0)
  assert_eq(book.save(), bytes)
}

///|
test "高さの種類を替えて保存すると、変えた行の customHeight だけを書き直し、中身に合わせた高さは ht だけを書く" {
  // (名前, 替え方, シートの部品に含む文字)
  let cases : Array[
    (String, (@core.CellWriter, @core.Sheet) -> Unit raise, String),
  ] = [
    (
      "中身に合わせた行を手で決めた高さにする",
      (_, s) => s.set_row_height(0, 0, Some(Custom(30.0))).unwrap(),
      "<row r=\"1\" spans=\"1:3\" ht=\"30\" customHeight=\"1\">",
    ),
    (
      "手で決めた行を中身に合わせた高さにすると customHeight を外す",
      (_, s) => s.set_row_height(1, 1, Some(Fitted(40.0))).unwrap(),
      "<row r=\"2\" spans=\"1:3\" ht=\"40\">",
    ),
    (
      "元に無い行を中身に合わせた高さにする",
      (_, s) => s.set_row_height(5, 5, Some(Fitted(18.0))).unwrap(),
      "<row r=\"6\" ht=\"18\"/>",
    ),
    (
      // セルを足した行は spans を外す（今の決まり）が、customHeight は足さない
      "中身に合わせた行にセルを足しても、customHeight を足さない",
      (w, s) => {
        w
        .set(
          s,
          @core.CellRef::parse("B1").unwrap(),
          @core.Cell::new(Number(5.0)),
        )
        .unwrap()
      },
      "<row r=\"1\" ht=\"30\">",
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(mixed_heights_bytes())
    let s = book.workbook.sheet_at(0).unwrap()
    (c.1)(book.workbook.setup_writer(), s)
    let out = book.save()
    let xml = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
    assert_true(xml.contains(c.2), msg=c.0 + ": " + xml)
    // 変えていない手で決めた行の開始タグは元の文字のまま
    assert_true(
      xml.contains(
        "<row r=\"4\" spans=\"1:3\" ht=\"18\" customHeight=\"true\">",
      ),
      msg=c.0,
    )
    assert_eq(
      @xlsx.Book::open(out).workbook.sheet_at(0).unwrap().rows_with_info(),
      s.rows_with_info(),
      msg=c.0,
    )
  }
}
