///|
fn cf_of(after : String) -> Array[@core.ConditionalFormat] raise {
  first_sheet(open_sheet("", after~)).conditional_formats()
}

///|
fn dv_of(dv : String) -> @core.DataValidation raise {
  let dvs = first_sheet(
    open_sheet("", after="<dataValidations>\{dv}</dataValidations>"),
  ).validations()
  guard dvs is [one] else { fail("expected one validation") }
  one
}

///|
test "条件付き書式: 範囲、種類、比べ方、優先、止める、差分の書式" {
  let cfs = cf_of(
    "<conditionalFormatting sqref=\"A1:B2 D4\">" +
    "<cfRule type=\"expression\" priority=\"1\" dxfId=\"0\" stopIfTrue=\"1\"><formula>$A1&gt;0</formula></cfRule>" +
    "<cfRule type=\"colorScale\" priority=\"2\"><colorScale><cfvo type=\"min\"/><cfvo type=\"max\"/><color rgb=\"FFFF0000\"/><color rgb=\"FF00FF00\"/></colorScale></cfRule>" +
    "</conditionalFormatting>",
  )
  assert_eq(cfs.length(), 1)
  assert_eq(cfs[0].ranges, [range_("A1:B2"), range_("D4")])
  assert_eq(cfs[0].rules, [
    {
      kind: Expression("$A1>0"),
      priority: 1,
      stop_if_true: true,
      dxf: Some(0),
    },
    {
      kind: Unsupported("colorScale"),
      priority: 2,
      stop_if_true: false,
      dxf: None,
    },
  ])
  let cell_is : Array[(String, String, @core.Comparison)] = [
    ("between", "<formula>1</formula><formula>5</formula>", Between("1", "5")),
    (
      "notBetween",
      "<formula>1</formula><formula>5</formula>",
      NotBetween("1", "5"),
    ),
    ("equal", "<formula>\"a\"</formula>", Equal("\"a\"")),
    ("greaterThan", "<formula>0</formula>", GreaterThan("0")),
    (
      "lessThanOrEqual",
      "<formula>TODAY()</formula>",
      LessThanOrEqual("TODAY()"),
    ),
  ]
  for c in cell_is {
    let got = cf_of(
      "<conditionalFormatting sqref=\"A1\"><cfRule type=\"cellIs\" priority=\"1\" operator=\"\{c.0}\">\{c.1}</cfRule></conditionalFormatting>",
    )
    assert_eq(got[0].rules[0].kind, CellIs(c.2), msg=c.0)
  }
  let broken = [
    "<conditionalFormatting sqref=\"A1 ZZZZ1\"><cfRule type=\"expression\" priority=\"1\"><formula>1</formula></cfRule></conditionalFormatting>",
    "<conditionalFormatting sqref=\"A1\"><cfRule type=\"cellIs\" priority=\"1\" operator=\"between\"><formula>1</formula></cfRule></conditionalFormatting>",
    "<conditionalFormatting sqref=\"A1\"><cfRule type=\"cellIs\" priority=\"1\"><formula>1</formula></cfRule></conditionalFormatting>",
    "<conditionalFormatting sqref=\"A1\"><cfRule type=\"expression\"><formula>1</formula></cfRule></conditionalFormatting>",
    "<conditionalFormatting sqref=\"A1\"><cfRule type=\"expression\" priority=\"1\" stopIfTrue=\"yes\"><formula>1</formula></cfRule></conditionalFormatting>",
  ]
  for b in broken {
    assert_eq(
      xlsx_error_part(() => cf_of(b) |> ignore),
      Some("xl/worksheets/sheet1.xml"),
      msg=b,
    )
  }
}

///|
test "入力規則: 種類と比べ方" {
  let cases : Array[(String, @core.ValidationKind)] = [
    ("<dataValidation sqref=\"A1\"/>", AnyValue),
    ("<dataValidation type=\"none\" sqref=\"A1\"/>", AnyValue),
    (
      "<dataValidation type=\"list\" sqref=\"A1\"><formula1>Master!$A$1:$A$5</formula1></dataValidation>",
      List("Master!$A$1:$A$5"),
    ),
    (
      "<dataValidation type=\"list\" sqref=\"A1\"><formula1>\"a,b\"</formula1></dataValidation>",
      List("\"a,b\""),
    ),
    (
      "<dataValidation type=\"custom\" sqref=\"A1\"><formula1>ISNUMBER(A1)</formula1></dataValidation>",
      Custom("ISNUMBER(A1)"),
    ),
    (
      "<dataValidation type=\"whole\" sqref=\"A1\"><formula1>1</formula1><formula2>9</formula2></dataValidation>",
      Whole(Between("1", "9")),
    ),
    (
      "<dataValidation type=\"decimal\" operator=\"greaterThan\" sqref=\"A1\"><formula1>0.5</formula1></dataValidation>",
      Decimal(GreaterThan("0.5")),
    ),
    (
      "<dataValidation type=\"date\" operator=\"lessThan\" sqref=\"A1\"><formula1>TODAY()</formula1></dataValidation>",
      Date(LessThan("TODAY()")),
    ),
    (
      "<dataValidation type=\"time\" operator=\"equal\" sqref=\"A1\"><formula1>0.5</formula1></dataValidation>",
      Time(Equal("0.5")),
    ),
    (
      "<dataValidation type=\"textLength\" operator=\"lessThanOrEqual\" sqref=\"A1\"><formula1>10</formula1></dataValidation>",
      TextLength(LessThanOrEqual("10")),
    ),
  ]
  for c in cases {
    assert_eq(dv_of(c.0).kind, c.1, msg=c.0)
  }
  for
    b in [
      "<dataValidation type=\"list\" sqref=\"A1\"/>", "<dataValidation type=\"bogus\" sqref=\"A1\"/>",
      "<dataValidation type=\"none\"/>", "<dataValidation type=\"none\" errorStyle=\"bogus\" sqref=\"A1\"/>",
    ] {
    assert_eq(
      xlsx_error_part(() => dv_of(b) |> ignore),
      Some("xl/worksheets/sheet1.xml"),
      msg=b,
    )
  }
}

///|
test "入力規則: ドロップダウン、空を許すか、強さ、メッセージ、範囲" {
  let base = dv_of("<dataValidation type=\"none\" sqref=\"A1 C3:D4\"/>")
  assert_eq(base.ranges, [range_("A1"), range_("C3:D4")])
  assert_eq(
    (
      base.show_dropdown,
      base.allow_blank,
      base.error_style,
      base.prompt,
      base.error,
    ),
    (true, false, Stop, None, None),
  )
  let full = dv_of(
    "<dataValidation type=\"none\" allowBlank=\"1\" showDropDown=\"1\" errorStyle=\"warning\" showInputMessage=\"1\" showErrorMessage=\"1\" promptTitle=\"T\" prompt=\"P\" error=\"E\" sqref=\"A1\"/>",
  )
  assert_eq(full.show_dropdown, false)
  assert_eq(full.allow_blank, true)
  assert_eq(full.error_style, Warning)
  assert_eq((full.show_prompt, full.show_error), (true, true))
  assert_eq(full.prompt, Some({ title: "T", text: "P", }))
  assert_eq(full.error, Some({ title: "", text: "E", }))
  assert_eq(
    dv_of(
      "<dataValidation type=\"none\" errorStyle=\"information\" sqref=\"A1\"/>",
    ).error_style,
    Information,
  )
}

///|
test "条件付き書式: 式を持つ種類は式の規則として読む" {
  // (type, 子の XML, 読んだ種類)
  let cases : Array[(String, String, @core.CfKind)] = [
    (
      "notContainsBlanks",
      "<formula>LEN(TRIM(A1))&gt;0</formula>",
      Expression("LEN(TRIM(A1))>0"),
    ),
    (
      "containsBlanks",
      "<formula>LEN(TRIM(A1))=0</formula>",
      Expression("LEN(TRIM(A1))=0"),
    ),
    (
      "containsText",
      "<formula>NOT(ISERROR(SEARCH(\"x\",A1)))</formula>",
      Expression("NOT(ISERROR(SEARCH(\"x\",A1)))"),
    ),
    (
      "notContainsText",
      "<formula>ISERROR(SEARCH(\"x\",A1))</formula>",
      Expression("ISERROR(SEARCH(\"x\",A1))"),
    ),
    (
      "beginsWith",
      "<formula>LEFT(A1,1)=\"x\"</formula>",
      Expression("LEFT(A1,1)=\"x\""),
    ),
    (
      "endsWith",
      "<formula>RIGHT(A1,1)=\"x\"</formula>",
      Expression("RIGHT(A1,1)=\"x\""),
    ),
    (
      "containsErrors",
      "<formula>ISERROR(A1)</formula>",
      Expression("ISERROR(A1)"),
    ),
    (
      "notContainsErrors",
      "<formula>NOT(ISERROR(A1))</formula>",
      Expression("NOT(ISERROR(A1))"),
    ),
    (
      "timePeriod",
      "<formula>FLOOR(A1,1)=TODAY()</formula>",
      Expression("FLOOR(A1,1)=TODAY()"),
    ),
    ("containsText", "", Unsupported("containsText")), // 式が無ければ解釈しない
    ("duplicateValues", "", DuplicateValues),
    ("uniqueValues", "", UniqueValues),
  ]
  for c in cases {
    let (t, body, want) = c
    let cfs = cf_of(
      "<conditionalFormatting sqref=\"A1:A3\"><cfRule type=\"\{t}\" priority=\"1\">\{body}</cfRule></conditionalFormatting>",
    )
    assert_eq(cfs[0].rules[0].kind, want, msg=t)
  }
}
