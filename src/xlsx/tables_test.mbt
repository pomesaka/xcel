///|
let table_ns : String = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""

///|
test "表の部品を core の Table に読む" {
  let cases : Array[(String, String, @core.Table)] = [
    (
      "見出し 1 行、計算列、_xHHHH_ の列の名前、displayName を名前にする",
      "<table \{table_ns} id=\"1\" name=\"Obj\" displayName=\"Sales\" ref=\"A2:B5\"><tableColumns count=\"2\">" +
      "<tableColumn id=\"1\" name=\"a_x000a_b\"/>" +
      "<tableColumn id=\"2\" name=\"b\"><calculatedColumnFormula>Sales[[#This Row],[a_x000a_b]]*2</calculatedColumnFormula></tableColumn>" +
      "</tableColumns></table>",
      {
        name: "Sales",
        range: @core.Range::parse("A2:B5").unwrap(),
        header_rows: 1,
        totals_rows: 0,
        columns: [
          { name: "a\nb", calculated: None, totals_formula: None, },
          {
            name: "b",
            calculated: Some("Sales[[#This Row],[a_x000a_b]]*2"),
            totals_formula: None,
          },
        ],
        auto_filter: None,
      },
    ),
    (
      "見出し無し、集計の行あり、displayName が無ければ name",
      "<table \{table_ns} id=\"1\" name=\"T9\" ref=\"A2:B5\" headerRowCount=\"0\" totalsRowCount=\"1\"><tableColumns count=\"2\">" +
      "<tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
      {
        name: "T9",
        range: @core.Range::parse("A2:B5").unwrap(),
        header_rows: 0,
        totals_rows: 1,
        columns: [
          { name: "a", calculated: None, totals_formula: None, },
          { name: "b", calculated: None, totals_formula: None, },
        ],
        auto_filter: None,
      },
    ),
    (
      "ref の無い autoFilter は読まない",
      "<table \{table_ns} id=\"1\" displayName=\"N\" ref=\"A2:A5\"><autoFilter/>" +
      "<tableColumns count=\"1\"><tableColumn id=\"1\" name=\"a\"/></tableColumns></table>",
      {
        name: "N",
        range: @core.Range::parse("A2:A5").unwrap(),
        header_rows: 1,
        totals_rows: 0,
        columns: [{ name: "a", calculated: None, totals_formula: None, }],
        auto_filter: None,
      },
    ),
    (
      "表の autoFilter を範囲と条件まで読む",
      "<table \{table_ns} id=\"1\" displayName=\"F\" ref=\"A2:B6\" totalsRowCount=\"1\"><autoFilter ref=\"A2:B5\">" +
      "<filterColumn colId=\"1\"><filters><filter val=\"x\"/></filters></filterColumn></autoFilter>" +
      "<tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
      {
        name: "F",
        range: @core.Range::parse("A2:B6").unwrap(),
        header_rows: 1,
        totals_rows: 1,
        columns: [
          { name: "a", calculated: None, totals_formula: None, },
          { name: "b", calculated: None, totals_formula: None, },
        ],
        auto_filter: Some({
          range: @core.Range::parse("A2:B5").unwrap(),
          columns: [{ col: 1, criterion: Values(values=["x"], blank=false), }],
        }),
      },
    ),
  ]
  for c in cases {
    let (what, xml, want) = c
    let book = @xlsx.Book::open(@testbook.build(placed_parts(table=xml)))
    assert_eq(book.workbook.sheet("S").unwrap().tables(), [want], msg=what)
  }
}

///|
test "読めない表の部品はモデルに入れず、開いて warnings に出す" {
  let cases : Array[(String, String)] = [
    (
      "列の数が範囲の幅と違う",
      "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"1\"><tableColumn id=\"1\" name=\"a\"/></tableColumns></table>",
    ),
    (
      "名前が無い",
      "<table \{table_ns} id=\"1\" ref=\"A2:B5\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
    ),
    (
      "ref が無い",
      "<table \{table_ns} id=\"1\" displayName=\"T1\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(placed_parts(table=c.1)))
    assert_eq(book.workbook.sheet("S").unwrap().tables(), [], msg=c.0)
    let w = book.warnings()
    assert_eq(w.length(), 1, msg=c.0)
    assert_true(
      w[0].has_prefix("the table xl/tables/table1.xml is not read: "),
      msg=c.0,
    )
  }
}

///|
/// 編集を当てて保存し、開き直したブックと、保存した table の部品の文字。
fn table_saved(
  table : String,
  edit : (@calc.Calc) -> Unit,
) -> (@xlsx.Book, String) raise {
  let book = @xlsx.Book::open(@testbook.build(placed_parts(table~)))
  let calc = @calc.Calc::new(book.workbook, today=0)
  edit(calc)
  let out = book.save()
  let reopened = @xlsx.Book::open(out)
  assert_eq(
    reopened.workbook.sheet("S").unwrap().tables(),
    book.workbook.sheet("S").unwrap().tables(),
  )
  (reopened, unzip(out).get("xl/tables/table1.xml").unwrap())
}

///|
test "列の挿入と削除で、table の部品の ref、autoFilter、tableColumns を書き直す" {
  let table = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><autoFilter ref=\"A2:B5\"><filterColumn colId=\"1\"><filters><filter val=\"3\"/></filters></filterColumn></autoFilter>" +
    "<tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"7\" name=\"b\"/></tableColumns></table>"
  let cases : Array[(String, @core.LineEdit, Array[String])] = [
    (
      "表の中への列の挿入は、id が最大 + 1 の Column1 を足し、絞り込みの colId を数え直す",
      Insert(axis=Cols, at=1, count=1, across=Whole),
      [
        "ref=\"A2:C5\"><autoFilter ref=\"A2:C5\"><filterColumn colId=\"2\">", "<tableColumns count=\"3\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"8\" name=\"Column1\"/><tableColumn id=\"7\" name=\"b\"/></tableColumns>",
      ],
    ),
    (
      "絞り込みのある列を消すと、その絞り込みと tableColumn を除く",
      Delete(axis=Cols, at=1, count=1, across=Whole),
      [
        "ref=\"A2:A5\"><autoFilter ref=\"A2:A5\"></autoFilter>", "<tableColumns count=\"1\"><tableColumn id=\"1\" name=\"a\"/></tableColumns>",
      ],
    ),
    (
      "左の列を消すと、絞り込みの colId を数え直す",
      Delete(axis=Cols, at=0, count=1, across=Whole),
      [
        "ref=\"A2:A5\"><autoFilter ref=\"A2:A5\"><filterColumn colId=\"0\">", "<tableColumns count=\"1\"><tableColumn id=\"7\" name=\"b\"/></tableColumns>",
      ],
    ),
  ]
  for c in cases {
    let (book, xml) = table_saved(table, calc => {
      calc.edit_lines("S", c.1).unwrap() |> ignore
    })
    for s in c.2 {
      assert_true(xml.contains(s), msg="\{c.0}: \{s} in \{xml}")
    }
    // 見出しのセルの文字と列の名前が同じ
    let t = book.workbook.sheet("S").unwrap().tables()[0]
    if c.1 is Insert(..) {
      assert_eq(
        book.workbook
        .sheet("S")
        .unwrap()
        .get({ row: 1, col: 1, })
        .map(x => x.value),
        Some(Text("Column1")),
        msg=c.0,
      )
    }
    assert_eq(t.columns.length(), t.range.end.col - t.range.start.col + 1)
  }
}

///|
test "見出しのセルを書き換えると列の名前が変わり、行の編集の無い保存でも tableColumn の name を書き直す" {
  let table = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>"
  // (書く値, 列の名前と見出しのセルの文字)
  let cases : Array[(@core.Value, String)] = [
    (Text("Price & <Qty>"), "Price &amp; &lt;Qty&gt;"),
    (Text("A"), "A2"), // ほかの列 a と大文字小文字を問わず重なる
    (Empty, "Column1"),
    (Number(3.0), "3"),
  ]
  for c in cases {
    let (book, xml) = table_saved(table, calc => {
      calc.set_cell("S", { row: 1, col: 1, }, @core.Cell::new(c.0)).unwrap()
      |> ignore
    })
    assert_true(
      xml.contains("<tableColumn id=\"2\" name=\"\{c.1}\"/>"),
      msg="\{c.1} in \{xml}",
    )
    let header = book.workbook.sheet("S").unwrap().get({ row: 1, col: 1, })
    assert_eq(
      header.map(x => x.value),
      Some(Text(book.workbook.sheet("S").unwrap().tables()[0].columns[1].name)),
    )
  }
  // 見出しに式は書けない
  let book = @xlsx.Book::open(@testbook.build(placed_parts(table~)))
  let calc = @calc.Calc::new(book.workbook, today=0)
  let refused = calc.set_cell(
    "S",
    { row: 1, col: 1, },
    @core.Cell::new(Empty, formula=@core.Formula::normal("1+1")),
  )
  assert_true(refused is Err(Model(InvalidTable("T1", _))))
}

///|
/// 部品の文字を、編集を当てて保存した後と比べる。
fn part_after(
  parts : Array[(String, String)],
  part : String,
  edit : (@calc.Calc) -> Unit,
) -> (String, String) raise {
  let bytes = @testbook.build(parts)
  let book = @xlsx.Book::open(bytes)
  let calc = @calc.Calc::new(book.workbook, today=0)
  edit(calc)
  (unzip(bytes).get(part).unwrap(), unzip(book.save()).get(part).unwrap())
}

///|
test "読めずにモデルに入らなかった表の部品は、表と関係の無い編集の保存で書き換えない" {
  let narrow = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"1\"><tableColumn id=\"1\" name=\"a\"/></tableColumns></table>"
  let edits : Array[(String, (@calc.Calc) -> Unit)] = [
    (
      "下の行の挿入",
      calc => {
        calc
        .edit_lines("S", Insert(axis=Rows, at=50, count=1, across=Whole))
        .unwrap()
        |> ignore
      },
    ),
    (
      "セルへの書き込み",
      calc => {
        calc
        .set_cell("S", { row: 9, col: 4, }, @core.Cell::new(Number(1.0)))
        .unwrap()
        |> ignore
      },
    ),
  ]
  for c in edits {
    let (before, after) = part_after(
      placed_parts(table=narrow),
      "xl/tables/table1.xml",
      c.1,
    )
    assert_eq(after, before, msg=c.0)
  }
}

///|
test "読めずにモデルに入らなかった表の中への列の挿入と、その表の列の削除は断る" {
  let narrow = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"1\"><tableColumn id=\"1\" name=\"a\"/></tableColumns></table>"
  let cases : Array[(String, @core.LineEdit)] = [
    ("挿入", Insert(axis=Cols, at=1, count=1, across=Whole)),
    ("削除", Delete(axis=Cols, at=1, count=1, across=Whole)),
  ]
  for c in cases {
    let (what, e) = c
    let book = @xlsx.Book::open(@testbook.build(placed_parts(table=narrow)))
    let refused = try {
      book.check_line_edit("S", e)
      false
    } catch {
      _ => true
    }
    assert_true(refused, msg=what)
  }
}

///|
test "読めずにモデルに入らなかった表の計算列は、最初のデータの行への挿入とその行の削除を断り、中への挿入は通す" {
  // 列の数が範囲の幅と違うので読めない。計算列の式は部品の式に編集を当て直して書く
  let narrow = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"1\">" +
    "<tableColumn id=\"1\" name=\"a\"><calculatedColumnFormula>A3*2</calculatedColumnFormula></tableColumn>" +
    "</tableColumns></table>"
  let cases : Array[(String, @core.LineEdit, Bool)] = [
    (
      "最初のデータの行への挿入",
      Insert(axis=Rows, at=2, count=1, across=Whole),
      true,
    ),
    (
      "最初のデータの行の削除",
      Delete(axis=Rows, at=2, count=1, across=Whole),
      true,
    ),
    (
      "データの行の間への挿入",
      Insert(axis=Rows, at=3, count=1, across=Whole),
      false,
    ),
    (
      "表の上への挿入",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      false,
    ),
  ]
  for c in cases {
    let (what, e, refuse) = c
    let book = @xlsx.Book::open(@testbook.build(placed_parts(table=narrow)))
    let refused = try {
      book.check_line_edit("S", e)
      false
    } catch {
      _ => true
    }
    assert_eq(refused, refuse, msg=what)
  }
}

///|
test "同じシートの、名前が大文字小文字だけ違う読めなかった表に、モデルの表の列の名前を書かない" {
  let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let parts = @testbook.with_part(
    placed_parts(
      table="<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
      sheet_after="<tableParts count=\"2\"><tablePart r:id=\"rId3\"/><tablePart r:id=\"rId9\"/></tableParts>",
    ),
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rId3\" Type=\"\{rel}/table\" Target=\"../tables/table1.xml\"/>" +
      "<Relationship Id=\"rId9\" Type=\"\{rel}/table\" Target=\"../tables/table2.xml\"/></Relationships>",
    ),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/tables/table2.xml",
    Some(
      "<table \{table_ns} id=\"2\" displayName=\"t1\" ref=\"D2:E5\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"p\"/><tableColumn id=\"2\" name=\"q\"/></tableColumns></table>",
    ),
  )
  let (before, after) = part_after(parts, "xl/tables/table2.xml", calc => {
    calc
    .set_cell("S", { row: 1, col: 1, }, @core.Cell::new(Text("bb")))
    .unwrap()
    |> ignore
  })
  assert_eq(after, before)
}

///|
test "表の部品の ref の無い autoFilter は、保存を止めずにそのまま残す" {
  let table = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><autoFilter/><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>"
  let (_, xml) = table_saved(table, calc => {
    calc
    .edit_lines("S", Insert(axis=Rows, at=3, count=1, across=Whole))
    .unwrap()
    |> ignore
  })
  assert_true(xml.contains("ref=\"A2:B6\"><autoFilter/>"), msg=xml)
}

///|
test "見出しに書いた _xHHHH_ の綴りは、列の名前を開き直しても同じに保つ" {
  let table = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>"
  let (book, _) = table_saved(table, calc => {
    calc
    .set_cell("S", { row: 1, col: 1, }, @core.Cell::new(Text("q_x0041_")))
    .unwrap()
    |> ignore
  })
  assert_eq(
    book.workbook.sheet("S").unwrap().tables()[0].columns[1].name,
    "q_x0041_",
  )
}

///|
test "表の範囲の外に出る autoFilter は読まずに warnings に出し、表は読む" {
  let xml = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><autoFilter ref=\"A2:B7\"/><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>"
  let book = @xlsx.Book::open(@testbook.build(placed_parts(table=xml)))
  let tables = book.workbook.sheet("S").unwrap().tables()
  assert_eq(tables.map(t => (t.name, t.auto_filter)), [("T1", None)])
  let w = book.warnings()
  assert_eq(w.length(), 1)
  assert_true(
    w[0].has_prefix(
      "the auto filter A2:B7 of the table xl/tables/table1.xml is not read",
    ),
  )
}

///|
test "表の計算列と集計の式はモデルから書き、意味が変わらなければ部品の綴りを残す" {
  let table = (calc : String) => {
    "<table \{table_ns} id=\"1\" displayName=\"Tbl\" ref=\"A2:B5\" totalsRowCount=\"1\"><tableColumns count=\"2\">" +
    "<tableColumn id=\"1\" name=\"a\"><totalsRowFormula>SUBTOTAL(109,Tbl[a])</totalsRowFormula></tableColumn>" +
    "<tableColumn id=\"2\" name=\"b\"><calculatedColumnFormula>\{calc}</calculatedColumnFormula></tableColumn>" +
    "</tableColumns></table>"
  }
  // 見出しを書き換えると、名指す式を新しい列の名前で書く
  let (_, xml) = table_saved(table("Tbl[[#This Row],[a]]*2"), calc => {
    match
      calc.set_cell("S", { row: 1, col: 0, }, @core.Cell::new(Text("Qty"))) {
      Ok(_) => ()
      Err(_) => abort("set_cell refused")
    }
  })
  assert_true(
    xml.contains(
      "<calculatedColumnFormula>Tbl[[#This Row],[Qty]]*2</calculatedColumnFormula>",
    ),
    msg=xml,
  )
  assert_true(
    xml.contains("<totalsRowFormula>SUBTOTAL(109,Tbl[Qty])</totalsRowFormula>"),
    msg=xml,
  )
  // 何も変えずに保存すると、部品は元のバイト列のまま（空白と小文字の綴りも残す）
  let parts = placed_parts(table=table("tbl[[#This Row],[a]] * 2"))
  let book = @xlsx.Book::open(@testbook.build(parts))
  assert_eq(
    unzip(book.save()).get("xl/tables/table1.xml"),
    unzip(@testbook.build(parts)).get("xl/tables/table1.xml"),
  )
}

///|
test "見出しの書き換えで直した条件付き書式と入力規則の式を、保存でシートの部品に書く" {
  let table = "<table \{table_ns} id=\"1\" displayName=\"Tbl\" ref=\"A2:B5\"><tableColumns count=\"2\">" +
    "<tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>"
  let rules = "<conditionalFormatting sqref=\"D3:D4\"><cfRule type=\"expression\" priority=\"1\"><formula>COUNTIF(Tbl[a],D3)&gt;1</formula></cfRule></conditionalFormatting>" +
    "<dataValidations count=\"1\"><dataValidation type=\"custom\" sqref=\"E3\"><formula1>SUM(Tbl[a])&gt;0</formula1></dataValidation></dataValidations>" +
    "<drawing r:id=\"rId1\"/><legacyDrawing r:id=\"rId2\"/><tableParts count=\"1\"><tablePart r:id=\"rId3\"/></tableParts>"
  let book = @xlsx.Book::open(
    @testbook.build(placed_parts(table~, sheet_after=rules)),
  )
  let calc = @calc.Calc::new(book.workbook, today=0)
  match calc.set_cell("S", { row: 1, col: 0, }, @core.Cell::new(Text("Qty"))) {
    Ok(_) => ()
    Err(_) => abort("set_cell refused")
  }
  let out = book.save()
  let xml = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    xml.contains("<formula>COUNTIF(Tbl[Qty],D3)&gt;1</formula>"),
    msg=xml,
  )
  assert_true(xml.contains("<formula1>SUM(Tbl[Qty])&gt;0</formula1>"), msg=xml)
  let reopened = @xlsx.Book::open(out).workbook.sheet("S").unwrap()
  let now = book.workbook.sheet("S").unwrap()
  assert_eq(reopened.conditional_formats(), now.conditional_formats())
  assert_eq(reopened.validations(), now.validations())
}

///|
test "表のデータの行への挿入で計算列の足した行に書いた式と、書き換えた計算列の式を保存する" {
  let table = "<table \{table_ns} id=\"1\" displayName=\"Tbl\" ref=\"A2:B5\"><tableColumns count=\"2\">" +
    "<tableColumn id=\"1\" name=\"a\"/>" +
    "<tableColumn id=\"2\" name=\"b\"><calculatedColumnFormula>A3*2</calculatedColumnFormula></tableColumn>" +
    "</tableColumns></table>"
  // (挿入の位置（0 から）, 足した行の式のセル, その式, 部品の計算列の式)
  let cases : Array[(Int32, String, String, String)] = [
    (2, "B3", "A3*2", "A3*2"), // 最初のデータの行
    (3, "B4", "A4*2", "A3*2"), // データの行の間
  ]
  for c in cases {
    let (at, cell, formula, calculated) = c
    let (book, xml) = table_saved(table, calc => {
      calc
      .edit_lines("S", Insert(axis=Rows, at~, count=1, across=Whole))
      .unwrap()
      |> ignore
    })
    let a = @core.CellRef::parse(cell).unwrap()
    assert_eq(
      book.workbook
      .sheet("S")
      .unwrap()
      .get(a)
      .bind(x => x.formula)
      .map(f => f.text),
      Some(formula),
      msg=cell,
    )
    assert_true(
      xml.contains(
        "<calculatedColumnFormula>\{calculated}</calculatedColumnFormula>",
      ),
      msg=xml,
    )
  }
}

///|
test "表の sortState と、表の autoFilter の中の sortState を、行と列の編集でずらし、範囲が消えた条件は除く" {
  let sort = "<sortState ref=\"A3:C5\"><sortCondition ref=\"B3:B5\"/><sortCondition ref=\"C3:C5\"/></sortState>"
  // (名前, 表の <autoFilter> と <sortState>, 編集, 保存した table の部品にある文字)
  let cases : Array[(String, String, @core.LineEdit, String)] = [
    (
      "最初のデータの行に挿入すると、並べ替えの範囲は表のデータの行に合わせて伸びる",
      "<autoFilter ref=\"A2:C5\"/>" + sort,
      Insert(axis=Rows, at=2, count=1, across=Whole),
      "<sortState ref=\"A3:C6\"><sortCondition ref=\"B3:B6\"/><sortCondition ref=\"C3:C6\"/></sortState>",
    ),
    (
      "条件の列 B を消すと、その条件だけを除く",
      "<autoFilter ref=\"A2:C5\"/>" + sort,
      Delete(axis=Cols, at=1, count=1, across=Whole),
      "<sortState ref=\"A3:B5\"><sortCondition ref=\"B3:B5\"/></sortState>",
    ),
    (
      "条件の列 B と C を消すと、sortState ごと除く",
      "<autoFilter ref=\"A2:C5\"/>" + sort,
      Delete(axis=Cols, at=1, count=2, across=Whole),
      "<autoFilter ref=\"A2:A5\"/><tableColumns",
    ),
    (
      "条件の無い sortState も、ずらして残す",
      "<autoFilter ref=\"A2:C5\"/><sortState ref=\"A3:C5\"/>",
      Insert(axis=Rows, at=2, count=1, across=Whole),
      "<autoFilter ref=\"A2:C6\"/><sortState ref=\"A3:C6\"/>",
    ),
    (
      "autoFilter の中の sortState も、表の境に合わせて伸びる",
      "<autoFilter ref=\"A2:C5\">" + sort + "</autoFilter>",
      Insert(axis=Rows, at=2, count=1, across=Whole),
      "<autoFilter ref=\"A2:C6\"><sortState ref=\"A3:C6\"><sortCondition ref=\"B3:B6\"/><sortCondition ref=\"C3:C6\"/></sortState></autoFilter>",
    ),
  ]
  let columns = "<tableColumns count=\"3\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/><tableColumn id=\"3\" name=\"c\"/></tableColumns>"
  let failed : Array[String] = []
  for c in cases {
    let table = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:C5\">" +
      c.1 +
      columns +
      "</table>"
    let (_, xml) = table_saved(table, calc => {
      calc.edit_lines("S", c.2).unwrap() |> ignore
    })
    if !xml.contains(c.3) {
      failed.push("\{c.0}: \{xml}")
    }
  }
  assert_eq(failed, [])
}
