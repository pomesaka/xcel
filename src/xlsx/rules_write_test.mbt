///|
fn rng(a1 : String) -> @core.Range {
  @core.Range::parse(a1).unwrap()
}

///|
/// 見本のブックのタスクのシートを fill で変えて保存し、（保存したバイト列, シートの部品, 開き直したブック）を返す。
fn save_sample(
  fill : (@xlsx.Book, @core.Sheet) -> Unit raise,
) -> (Bytes, String, @xlsx.Book) raise {
  let book = @xlsx.Book::open(@testbook.sample())
  fill(book, book.workbook.sheet("タスク").unwrap())
  let out = book.save()
  let reopened = @xlsx.Book::open(out)
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
  (out, unzip(out).get("xl/worksheets/sheet1.xml").unwrap(), reopened)
}

///|
test "入力規則を足す、置き換える、消すと、<dataValidations> だけを書き直し、開き直すと同じ" {
  let list : @core.DataValidation = {
    ranges: [rng("E2:E4")],
    kind: List("\"未着手,着手,完了,保留\""),
    allow_blank: true,
    show_dropdown: true,
    error_style: Stop,
    show_prompt: false,
    show_error: true,
    prompt: None,
    error: None,
  }
  // (名前, 変え方, 部品に含む文字, 含まない文字)
  let cases : Array[(String, (@core.Sheet) -> Unit raise, String, String)] = [
    (
      "足す",
      s => s.put_validation(None, list).unwrap() |> ignore,
      "<dataValidations count=\"3\">",
      "<dataValidations count=\"2\">",
    ),
    (
      "置き換えた規則だけを書き、ほかは元の文字のまま",
      s => {
        s.put_validation(Some(0), { ..list, ranges: [rng("F2:F4")], }).unwrap()
        |> ignore
      },
      "<dataValidation type=\"list\" allowBlank=\"1\" showErrorMessage=\"1\" sqref=\"F2:F4\"><formula1>\"未着手,着手,完了,保留\"</formula1></dataValidation><dataValidation type=\"custom\" errorStyle=\"warning\" showDropDown=\"1\"",
      "promptTitle",
    ),
    (
      "全部消すと要素ごと消す",
      s => {
        s.remove_validation(1).unwrap() |> ignore
        s.remove_validation(0).unwrap() |> ignore
      },
      "</conditionalFormatting><pageMargins",
      "dataValidation",
    ),
  ]
  for c in cases {
    let (_, xml, _) = save_sample((_, s) => (c.1)(s))
    assert_true(xml.contains(c.2), msg=c.0 + ": " + xml)
    assert_true(!xml.contains(c.3), msg=c.0 + ": " + xml)
  }
}

///|
test "条件付き書式: 足すと後ろへずれた規則は priority だけを替え、dataBar の子を残す" {
  let (_, xml, reopened) = save_sample((_, s) => {
    let entry : @core.CfEntry = {
      ranges: [rng("E2:E4")],
      rule: {
        kind: Expression("E2"),
        priority: 1,
        stop_if_true: false,
        dxf: Some(0),
      },
    }
    s.put_cf_rule(None, entry).unwrap() |> ignore
  })
  assert_true(
    xml.contains(
      "<cfRule type=\"dataBar\" priority=\"5\"><dataBar><cfvo type=\"min\"/><cfvo type=\"max\"/><color rgb=\"FF638EC6\"/></dataBar></cfRule>",
    ),
    msg=xml,
  )
  assert_true(
    xml.contains(
      "<conditionalFormatting sqref=\"E2:E4\"><cfRule type=\"expression\" dxfId=\"0\" priority=\"1\"><formula>E2</formula></cfRule></conditionalFormatting><dataValidations",
    ),
    msg=xml,
  )
  assert_eq(
    reopened.workbook
    .sheet("タスク")
    .unwrap()
    .cf_rules()
    .map(e => e.rule.priority),
    [1, 2, 3, 4, 5],
  )
}

///|
test "条件付き書式: 範囲を変えた規則は組から抜けて自分の組になり、消して空になった組は消える" {
  let (_, xml, _) = save_sample((_, s) => {
    // 2 の規則（H2:J4 の組の 1 つめ）の範囲を変え、4 の dataBar を消す
    let e = s.cf_rules()[1]
    s.put_cf_rule(Some(2), { ..e, ranges: [rng("H2:K4")], }).unwrap() |> ignore
    s.remove_cf_rule(4).unwrap() |> ignore
  })
  assert_true(
    xml.contains(
      "<conditionalFormatting sqref=\"H2:J4\"><cfRule type=\"expression\" dxfId=\"1\" priority=\"1\"><formula>H$1=TODAY()</formula></cfRule></conditionalFormatting>",
    ),
    msg=xml,
  )
  assert_true(
    xml.contains(
      "<conditionalFormatting sqref=\"H2:K4\"><cfRule type=\"expression\" dxfId=\"0\" priority=\"2\" stopIfTrue=\"1\"><formula>AND(H$1&gt;=$B2,H$1&lt;=$C2)</formula></cfRule></conditionalFormatting>",
    ),
    msg=xml,
  )
  assert_true(!xml.contains("dataBar"), msg=xml)
}

///|
test "規則を足して消すと、元と同じバイト列で保存する" {
  let src = @testbook.sample()
  let book = @xlsx.Book::open(src)
  let s = book.workbook.sheet("タスク").unwrap()
  let v = s.validations()[0]
  s.put_validation(None, { ..v, ranges: [rng("E2:E4")], }).unwrap() |> ignore
  let e = s.cf_rules()[0]
  s
  .put_cf_rule(None, {
    ..e,
    rule: { ..e.rule, priority: s.next_cf_priority(), },
  })
  .unwrap()
  |> ignore
  s.remove_validation(2).unwrap() |> ignore
  s.remove_cf_rule(5).unwrap() |> ignore
  assert_eq(book.save(), src)
}

///|
test "行の挿入と規則の変更を同じ保存で混ぜても、両方が入り、規則が二重にずれない" {
  // (名前, 行を足すのが先か)
  for first in [true, false] {
    let book = @xlsx.Book::open(@testbook.sample())
    let wb = book.workbook
    let edit : @core.LineEdit = Insert(axis=Rows, at=1, count=1, across=Whole)
    let insert = () => {
      wb
      .setup_writer()
      .apply_line_edit(
        "タスク",
        edit,
        @formula.line_edit_rewrite("タスク", edit),
      )
      .unwrap()
      |> ignore
    }
    let add = () => {
      let s = wb.sheet("タスク").unwrap()
      let v = s.validations()[0]
      s.put_validation(None, { ..v, ranges: [rng("E3:E5")], }).unwrap()
      |> ignore
    }
    if first {
      insert()
      add()
    } else {
      add()
      insert()
    }
    let out = book.save()
    // セルは Calc を通さずに行を足したので比べない（行の編集のセルは lines_test.mbt が確かめる）
    let (_, _, _, cfs, dvs, _, _) = model_view(@xlsx.Book::open(out).workbook)
    let (_, _, _, want_cfs, want_dvs, _, _) = model_view(wb)
    assert_eq((cfs, dvs), (want_cfs, want_dvs), msg="first=\{first}")
    assert_eq(
      wb.sheet("タスク").unwrap().validations().map(v => v.ranges[0].to_a1()),
      ["F3:F5", "B3:B5", if first { "E3:E5" } else { "E4:E6" }],
    )
  }
}

///|
test "条件付き書式の書式は dxfs の後ろに足し、開いた後に足した書式だけを使い回す" {
  let red : @core.DiffFormat = {
    num_fmt: None,
    bold: None,
    italic: None,
    font_color: None,
    fill: Some(Solid(Rgb(0xFFFF0000))),
  }
  let book = @xlsx.Book::open(@testbook.sample())
  let styles = book.workbook.styles
  let read = book.dxfs_read()
  assert_eq(read, 2)
  assert_eq(styles.with_dxf(red, reuse_from=read), 2)
  assert_eq(styles.with_dxf(red, reuse_from=read), 2)
  // ファイルから読んだ dxf は、中身が同じに見えても使い回さない（罫線などを読み落とすため）
  assert_eq(styles.find_dxf(styles.dxfs[0], reuse_from=read), None)
  let s = book.workbook.sheet("タスク").unwrap()
  let e = s.cf_rules()[1]
  s.put_cf_rule(Some(2), { ..e, rule: { ..e.rule, dxf: Some(2), }, }).unwrap()
  |> ignore
  let out = book.save()
  let styles_xml = unzip(out).get("xl/styles.xml").unwrap()
  assert_true(
    styles_xml.contains(
      "<dxfs count=\"3\"><dxf><fill><patternFill><bgColor rgb=\"FF4472C4\"/></patternFill></fill></dxf>",
    ),
    msg=styles_xml,
  )
  assert_true(
    styles_xml.contains(
      "<dxf><fill><patternFill><bgColor rgb=\"FFFF0000\"/></patternFill></fill></dxf></dxfs>",
    ),
    msg=styles_xml,
  )
  // 開き直すと、足した書式もファイルから読んだ dxf になる
  let again = @xlsx.Book::open(out)
  assert_eq(again.workbook.styles.dxfs[2], red)
  assert_eq(again.dxfs_read(), 3)
}

///|
test "rule_extensions: x14 の条件付き書式か入力規則が拡張にあるシートだけ true" {
  let ext = (inner : String) => {
    "<extLst><ext uri=\"{78C0D931-6437-407d-A8EE-F0AAD7539E65}\" xmlns:x14=\"http://schemas.microsoft.com/office/spreadsheetml/2009/9/main\">" +
    inner +
    "</ext></extLst>"
  }
  let cases : Array[(String, String, Bool)] = [
    (
      "条件付き書式",
      ext(
        "<x14:conditionalFormattings><x14:conditionalFormatting><xm:sqref>A1</xm:sqref></x14:conditionalFormatting></x14:conditionalFormattings>",
      ),
      true,
    ),
    (
      "入力規則",
      ext(
        "<x14:dataValidations count=\"1\"><x14:dataValidation><xm:sqref>A1</xm:sqref></x14:dataValidation></x14:dataValidations>",
      ),
      true,
    ),
    ("拡張が無い", "", false),
  ]
  for c in cases {
    let book = @xlsx.Book::open(
      @testbook.build(
        @testbook.with_part(
          @testbook.minimal_parts(),
          "xl/worksheets/sheet1.xml",
          Some(@testbook.sheet_xml("", after=c.1)),
        ),
      ),
    )
    let name = book.workbook.sheets()[0].name()
    assert_eq(book.rule_extensions(name), c.2, msg=c.0)
  }
}
