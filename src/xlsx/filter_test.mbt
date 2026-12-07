///|
fn filter_of(after : String) -> @core.AutoFilter? raise {
  first_sheet(open_sheet("", after~)).auto_filter()
}

///|
test "<filterColumn> を読む。解釈しない条件は子の XML のまま Kept に持つ" {
  let af = (inner : String) => {
    "<autoFilter ref=\"A1:C9\"><filterColumn colId=\"1\">\{inner}</filterColumn></autoFilter>"
  }
  // (名前, filterColumn の中, 読んだ条件)
  let cases : Array[(String, String, @core.FilterCriterion)] = [
    (
      "値の一覧と空白",
      "<filters blank=\"1\"><filter val=\"東\"/><filter val=\"a&amp;b\"/></filters>",
      Values(values=["東", "a&b"], blank=true),
    ),
    (
      "比べる条件（and、operator を省けば equal）",
      "<customFilters and=\"1\"><customFilter operator=\"greaterThan\" val=\"1\"/><customFilter val=\"x*\"/></customFilters>",
      Custom(all=true, conds=[{ op: Gt, value: "1", }, { op: Eq, value: "x*", }]),
    ),
    (
      "日付のまとまり",
      "<filters><dateGroupItem year=\"2026\" dateTimeGrouping=\"year\"/></filters>",
      Kept(
        "<filters><dateGroupItem year=\"2026\" dateTimeGrouping=\"year\"/></filters>",
      ),
    ),
    ("上位 10", "<top10 val=\"5\"/>", Kept("<top10 val=\"5\"/>")),
    (
      "動的な条件",
      "<dynamicFilter type=\"aboveAverage\"/>",
      Kept("<dynamicFilter type=\"aboveAverage\"/>"),
    ),
    ("色", "<colorFilter dxfId=\"0\"/>", Kept("<colorFilter dxfId=\"0\"/>")),
    (
      "アイコン",
      "<iconFilter iconSet=\"3Arrows\"/>",
      Kept("<iconFilter iconSet=\"3Arrows\"/>"),
    ),
  ]
  for c in cases {
    assert_eq(
      (c.0, filter_of(af(c.1))),
      (
        c.0,
        Some({
          range: @core.Range::parse("A1:C9").unwrap(),
          columns: [{ col: 1, criterion: c.2, }],
        }),
      ),
    )
  }
}

///|
/// フィルターを替えて保存し、部品の文字と、読み直したモデルを確かめる。
fn filter_saved(
  after : String,
  filter : @core.AutoFilter?,
) -> (String, @core.AutoFilter?) raise {
  let book = open_sheet("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>", after~)
  first_sheet(book).set_auto_filter(filter).unwrap()
  let out = book.save()
  let xml = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
  (xml, first_sheet(@xlsx.Book::open(out)).auto_filter())
}

///|
test "フィルターを保存する。今と同じ条件の列と sortState は元の文字のまま書き、読み直すと同じ条件" {
  let range = @core.Range::parse("A1:D9").unwrap()
  let values : @core.FilterColumn = {
    col: 0,
    criterion: Values(values=["x", "<y>"], blank=false),
  }
  let custom : @core.FilterColumn = {
    col: 2,
    criterion: Custom(all=false, conds=[
      { op: Lt, value: "3", },
      { op: Eq, value: "a", },
    ]),
  }
  let kept_xml = "<filterColumn colId=\"1\" hiddenButton=\"1\"><top10 val=\"5\"/></filterColumn>"
  let kept : @core.FilterColumn = {
    col: 1,
    criterion: Kept("<top10 val=\"5\"/>"),
  }
  let sort = "<sortState ref=\"A2:D9\"><sortCondition ref=\"B2:B9\"/></sortState>"
  // (名前, 元の after, 替えるフィルター, 部品に含む文字, 含まない文字)
  let cases : Array[
    (String, String, @core.AutoFilter?, Array[String], Array[String]),
  ] = [
    (
      "フィルターの無いシートに足す（mergeCells の前）",
      "<mergeCells count=\"1\"><mergeCell ref=\"F1:G1\"/></mergeCells>",
      Some({ range, columns: [values], }),
      [
        "<autoFilter ref=\"A1:D9\"><filterColumn colId=\"0\"><filters><filter val=\"x\"/><filter val=\"&lt;y&gt;\"/></filters></filterColumn></autoFilter><mergeCells",
      ],
      [],
    ),
    (
      "比べる条件を書く",
      "<autoFilter ref=\"A1:D9\"/>",
      Some({ range, columns: [custom], }),
      [
        "<filterColumn colId=\"2\"><customFilters><customFilter operator=\"lessThan\" val=\"3\"/><customFilter val=\"a\"/></customFilters></filterColumn>",
      ],
      [],
    ),
    (
      "Kept の列と sortState を残して、別の列の条件を足す",
      "<autoFilter ref=\"A1:D9\">\{kept_xml}\{sort}</autoFilter>",
      Some({ range, columns: [values, kept], }),
      [
        "<filterColumn colId=\"0\"><filters>",
        "</filterColumn>\{kept_xml}\{sort}</autoFilter>",
      ],
      [],
    ),
    (
      "範囲を替える",
      "<autoFilter ref=\"A1:D9\"/>",
      Some({ range: @core.Range::parse("A1:D20").unwrap(), columns: [], }),
      ["<autoFilter ref=\"A1:D20\"/>"],
      [],
    ),
    (
      "外すと <autoFilter> が消える",
      "<autoFilter ref=\"A1:D9\">\{kept_xml}</autoFilter>",
      None,
      [],
      ["autoFilter"],
    ),
  ]
  for c in cases {
    let (xml, reopened) = filter_saved(c.1, c.2)
    for s in c.3 {
      assert_true(xml.contains(s), msg=c.0 + ": " + xml)
    }
    for s in c.4 {
      assert_false(xml.contains(s), msg=c.0 + ": " + xml)
    }
    assert_eq((c.0, reopened), (c.0, c.2))
  }
}

///|
test "条件を替えた列は、filterColumn の属性を残して子だけを書き直す" {
  let (xml, _) = filter_saved(
    "<autoFilter ref=\"A1:D9\"><filterColumn colId=\"0\" showButton=\"0\"><filters><filter val=\"a\"/></filters></filterColumn></autoFilter>",
    Some({
      range: @core.Range::parse("A1:D9").unwrap(),
      columns: [{ col: 0, criterion: Values(values=["b"], blank=false), }],
    }),
  )
  assert_true(
    xml.contains(
      "<filterColumn colId=\"0\" showButton=\"0\"><filters><filter val=\"b\"/></filters></filterColumn>",
    ),
    msg=xml,
  )
}

///|
/// 1 回の保存で、列の挿入（filterColumn の colId を数え直す）と条件の変更が重なっても、数え直した列に条件を書く。
test "列を挿入して条件を替えた保存は、数え直した colId の列に新しい条件を書く" {
  let book = @xlsx.Book::open(@testbook.build(cols_parts()))
  let calc = @calc.Calc::new(book.workbook, today=0)
  // A1:F5 の B と D に条件がある。A の前に列を足すと B1:G5 の C と E になる（colId は 1 と 3 のまま）
  calc.edit_lines("S", Insert(axis=Cols, at=0, count=1, across=Whole)).unwrap()
  |> ignore
  let s = book.workbook.sheet("S").unwrap()
  let af = s.auto_filter().unwrap()
  assert_eq(af.range, @core.Range::parse("B1:G5").unwrap())
  let changed : @core.AutoFilter = {
    ..af,
    columns: [
      af.columns[0],
      { col: 3, criterion: Values(values=["9"], blank=false), },
    ],
  }
  calc.set_auto_filter("S", Some(changed), rows=[]).unwrap() |> ignore
  let out = book.save()
  let xml = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    xml.contains(
      "<autoFilter ref=\"B1:G5\"><filterColumn colId=\"1\"><filters><filter val=\"2\"/></filters></filterColumn><filterColumn colId=\"3\"><filters><filter val=\"9\"/></filters></filterColumn></autoFilter>",
    ),
    msg=xml,
  )
  assert_eq(
    @xlsx.Book::open(out).workbook.sheet("S").unwrap().auto_filter(),
    Some(changed),
  )
}

///|
/// 列を消すと、その列の条件が消え、後ろの列の colId が詰まる。
test "条件の列を消して保存すると、条件が消えて後ろの colId が詰まる" {
  let book = @xlsx.Book::open(@testbook.build(cols_parts()))
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.edit_lines("S", Delete(axis=Cols, at=1, count=1, across=Whole)).unwrap()
  |> ignore
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    xml.contains(
      "<autoFilter ref=\"A1:E5\"><filterColumn colId=\"2\"><filters><filter val=\"2\"/></filters></filterColumn></autoFilter>",
    ),
    msg=xml,
  )
}

///|
test "オートフィルターと結合を 1 回の保存で両方足すと、CT_Worksheet の順（autoFilter、mergeCells）に書く" {
  let book = open_sheet("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let sheet = first_sheet(book)
  sheet.add_merge(@core.Range::parse("F1:G2").unwrap()).unwrap()
  sheet
  .set_auto_filter(
    Some({ range: @core.Range::parse("A1:D20").unwrap(), columns: [], }),
  )
  .unwrap()
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  guard xml.find("<autoFilter") is Some(f) && xml.find("<mergeCells") is Some(m) else {
    fail("autoFilter か mergeCells が無い")
  }
  assert_true(f < m)
}
