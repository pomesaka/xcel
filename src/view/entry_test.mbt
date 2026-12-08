///|
/// 日付の書式（num_fmt 14）のセルを使えるブック。戻りは（ブック, 日付の書式の style の番号）。
fn date_book() -> (@core.Workbook, Int32) {
  let wb = @core.Workbook::new()
  wb.styles.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=14, font_id=0, fill_id=0),
  )
  (wb, wb.styles.cell_formats.length() - 1)
}

///|
fn value_cell(v : @core.Value, style~ : Int32 = 0) -> @core.Cell? {
  Some(@core.Cell::new(v, style~))
}

///|
fn formula_cell(f : String) -> @core.Cell? {
  Some(@core.Cell::new(Number(3.0), formula=@core.Formula::normal(f)))
}

///|
test "parse_entry: 打った文字を決まりの順に読む" {
  let cases : Array[(String, @view.Entry)] = [
    ("", Value(Empty)),
    ("   ", Value(Text("   "))),
    ("'", Value(Text(""))),
    ("'12", Value(Text("12"))),
    ("'=a", Value(Text("=a"))),
    ("=", Value(Text("="))),
    ("=A1+1", Formula("A1+1")),
    ("12", Value(Number(12.0))),
    (" 12 ", Value(Number(12.0))),
    ("-3.5", Value(Number(-3.5))),
    ("1e3", Value(Number(1000.0))),
    ("12abc", Value(Text("12abc"))),
    ("inf", Value(Text("inf"))),
    ("true", Value(Bool(true))),
    ("FaLsE", Value(Bool(false))),
    ("#N/A", Value(Error(NA))),
    ("#div/0!", Value(Error(Div0))),
    ("#BAD!", Value(Text("#BAD!"))),
    ("2026/1/2", Value(Number(46024.0))),
    ("2026-1-2", Value(Number(46024.0))),
    ("2024/2/29", Value(Number(45351.0))),
    ("2023/2/29", Value(Text("2023/2/29"))),
    ("1900/2/29", Value(Text("1900/2/29"))),
    ("2026/1/2 12:00", Value(Number(46024.5))),
    ("2026/1/2 6:00:00", Value(Number(46024.25))),
    ("2026/1/2 25:00", Value(Text("2026/1/2 25:00"))),
    (" a ", Value(Text(" a "))),
  ]
  for c in cases {
    assert_eq(@view.parse_entry(c.0), c.1, msg=c.0)
  }
}

///|
test "parse_entry: 1904 年基準のブックでは日付を 1904 年基準で返す" {
  assert_eq(
    @view.parse_entry("2026/1/2", date_system=Date1904),
    Value(Number(46024.0 - 1462.0)),
  )
}

///|
test "input_text: セルの中身を数式バーの文字にする" {
  let (wb, date) = date_book()
  wb.styles.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=20, font_id=0, fill_id=0),
  )
  let time = wb.styles.cell_formats.length() - 1
  let cases : Array[(@core.Cell?, String)] = [
    (None, ""),
    (formula_cell("A1+1"), "=A1+1"),
    (value_cell(Number(1.0)), "1"),
    // 数に読める文字のセルは、打ち直しても文字のままになるよう ' を付ける
    (value_cell(Text("1,234")), "'1,234"),
    (value_cell(Text("10%")), "'10%"),
    (value_cell(Text("(5)")), "'(5)"),
    (value_cell(Text("$5")), "'$5"),
    (value_cell(Text("12,34")), "12,34"),
    (value_cell(Number(0.1)), "0.1"),
    (value_cell(Number(-3.5)), "-3.5"),
    (value_cell(Number(1.0e21)), "1e+21"),
    (value_cell(Number(46024.0), style=date), "2026/01/02"),
    (value_cell(Number(46024.5), style=date), "2026/01/02 12:00:00"),
    (value_cell(Number(60.0), style=date), "60"),
    // 時刻の形式（h:mm）のセルは h:mm:ss。打ち直すと同じ値に戻る
    (value_cell(Number(9.5 / 24.0), style=time), "9:30:00"),
    (value_cell(Number(0.0), style=time), "0:00:00"),
    (value_cell(Number(1.25), style=time), "1.25"),
    (value_cell(Number(1.0), style=date), "1"),
    (
      value_cell(Number(46024.0 + 86399.9999999 / 86400.0), style=date),
      "2026/01/03",
    ),
    (value_cell(Bool(true)), "TRUE"),
    (value_cell(Error(NA)), "#N/A"),
    (value_cell(Text("abc")), "abc"),
    (value_cell(Text("12")), "'12"),
    (value_cell(Text("=x")), "'=x"),
    (value_cell(Text("TRUE")), "'TRUE"),
    (value_cell(Text("'a")), "''a"),
    (value_cell(Text("2026/1/2")), "'2026/1/2"),
    // 年を省いた日付と時刻に見える文字も、打ち直すと日付と時刻になるので ' を付ける
    (value_cell(Text("1/5")), "'1/5"),
    (value_cell(Text("9:30")), "'9:30"),
    (value_cell(Text("#N/A")), "'#N/A"),
    (value_cell(Text("")), "'"),
    (value_cell(Text("=")), "="),
  ]
  for c in cases {
    assert_eq(@view.input_text(wb, c.0), c.1, msg=c.1)
  }
}

///|
test "entry_of_cell: 式があれば式、無ければ値" {
  assert_eq(@view.entry_of_cell(None), Value(Empty))
  assert_eq(@view.entry_of_cell(formula_cell("A1+1")), Formula("A1+1"))
  assert_eq(@view.entry_of_cell(value_cell(Text("x"))), Value(Text("x")))
}

///|
test "Entry の JSON: 形と、読めない JSON を断る" {
  assert_eq(
    @view.Entry::Formula("A1+1").to_json().stringify(),
    "{\"formula\":\"A1+1\"}",
  )
  assert_eq(@view.Entry::Value(Empty).to_json().stringify(), "{\"value\":null}")
  assert_eq(
    @view.Entry::Value(Error(NA)).to_json().stringify(),
    "{\"error\":\"#N/A\"}",
  )
  let read = (s : String) => @view.entry_of_json(@json.parse(s))
  assert_eq(read("{\"value\":\"=x\"}"), Ok(Value(Text("=x"))))
  assert_eq(read("{\"formula\":\"=A1\"}"), Ok(Formula("A1")))
  for
    bad in [
      "{}", "{\"formula\":1}", "{\"error\":\"#BAD\"}", "{\"formula\":\"a\",\"value\":1}",
      "[]", "{\"formula\":\"=\"}", "{\"value\":[1]}", "{\"formula\":\"==A1\"}",
    ] {
    assert_true(read(bad) is Err(_), msg=bad)
  }
}

///|
/// 規則の境目に当たる文字を混ぜた、短い文字。
fn random_text(rand : @random.Rand) -> String {
  let alphabet = "'=#/-: 0123456789eTRUEAN.,%$()+E".to_array()
  let n = rand.int(limit=7)
  let s = StringBuilder()
  for _ in 0..<n {
    s.write_char(alphabet[rand.int(limit=alphabet.length())])
  }
  s.to_string()
}

///|
test "性質: input_text を parse_entry に通すとセルの中身に戻り、JSON も往復する" {
  let (wb, date) = date_book()
  let errors : Array[@core.ErrorValue] = [Null, Div0, Value, Ref, Name, Num, NA]
  let rand = @random.Rand::chacha8(seed=b"xcel-entry-roundtrip-01234567890")
  for i in 0..<3000 {
    let cell : @core.Cell? = match rand.int(limit=7) {
      0 => formula_cell("A1+" + rand.int(limit=100).to_string())
      1 => value_cell(Number((rand.double() - 0.5) * 1.0e6))
      2 => value_cell(Number(rand.int(limit=1000000).to_double() / 1000.0))
      3 => value_cell(Bool(rand.int(limit=2) == 0))
      4 => value_cell(Error(errors[rand.int(limit=errors.length())]))
      5 =>
        // 日付の書式の数は、秒の倍数だけ（秒より細かい値は文字に出ない）。1900/3/1（61）より前は数で出る
        value_cell(
          Number(
            rand.int(limit=60000).to_double() +
            rand.int(limit=86400).to_double() / 86400.0,
          ),
          style=date,
        )
      _ => value_cell(Text(random_text(rand)))
    }
    let want = @view.entry_of_cell(cell)
    let text = @view.input_text(wb, cell)
    let got = @view.parse_entry(text)
    // 日付の秒は 86400 で割った小数なので、ずれは 1 秒より十分小さければ同じとみなす
    let same = match (got, want) {
      (Value(Number(a)), Value(Number(b))) => (a - b).abs() < 1.0e-7
      _ => got == want
    }
    assert_true(
      same,
      msg="#\{i} \{text}: \{got.to_json().stringify()} != \{want.to_json().stringify()}",
    )
    assert_eq(@view.entry_of_json(want.to_json()), Ok(want), msg="#\{i}")
  }
}

///|
test "1904 年基準のブックでも、input_text と parse_entry が往復する" {
  let (wb, date) = date_book()
  wb.set_date_system(Date1904)
  let cell = value_cell(Number(44562.0), style=date)
  let text = @view.input_text(wb, cell)
  assert_eq(
    @view.parse_entry(text, date_system=Date1904),
    Value(Number(44562.0)),
    msg=text,
  )
}

///|
test "parse_input: 日付は 14、時刻の付いた日付は 22、日付か時刻の関数を頭に置いた式はその形式を添え、ほかは添えない" {
  // (打った文字, 期待する中身, 期待する形式)
  let cases : Array[(String, @view.Entry, Int32?)] = [
    ("2027/2/23", Value(Number(46441.0)), Some(14)),
    (" 2027-02-23 ", Value(Number(46441.0)), Some(14)),
    ("2027/2/23 12:00", Value(Number(46441.5)), Some(22)),
    ("2027/2/23 0:00", Value(Number(46441.0)), Some(22)),
    ("'2027/2/23", Value(Text("2027/2/23")), None),
    ("=2027/2/23", Formula("2027/2/23"), None),
    ("2027/2/30", Value(Text("2027/2/30")), None),
    ("12", Value(Number(12.0)), None),
    ("abc", Value(Text("abc")), None),
    // 日付か時刻を返す関数を頭に置いた式は、その形式。大文字小文字と、名前と ( の間の空白は問わない
    ("=TODAY()", Formula("TODAY()"), Some(14)),
    ("=today()+7", Formula("today()+7"), Some(14)),
    ("=DATE(2027,2,23)", Formula("DATE(2027,2,23)"), Some(14)),
    ("=NOW()", Formula("NOW()"), Some(22)),
    ("=TIME (12,0,0)", Formula("TIME (12,0,0)"), Some(18)),
    // 頭でなければ当てない
    ("=1+TODAY()", Formula("1+TODAY()"), None),
    ("=DATEVALUE(\"2027/2/23\")", Formula("DATEVALUE(\"2027/2/23\")"), None),
    ("=SUM(A1:A3)", Formula("SUM(A1:A3)"), None),
    // ( の無い式と、( で始まる式は当てない
    ("=TODAY", Formula("TODAY"), None),
    ("=(TODAY())", Formula("(TODAY())"), None),
  ]
  for c in cases {
    let got = @view.parse_input(c.0)
    assert_eq(
      got,
      { entry: c.1, num_fmt: c.2.map(n => @core.NumFmtSpec::Builtin(n)), },
      msg=c.0,
    )
    // parse_entry は同じ中身を返す
    assert_eq(@view.parse_entry(c.0), c.1, msg=c.0)
  }
  assert_eq(@view.parse_input("2027/2/23", date_system=Date1904), {
    entry: Value(Number(46441.0 - 1462.0)),
    num_fmt: Some(Builtin(14)),
  })
}

///|
test "parse_input: 年を省いた日付は today の年にし、時刻だけも読む。today が無ければ年を省いた日付は文字" {
  // 2026/12/6
  let today = 46362
  // (打った文字, today を渡したときの中身, 形式, today が無いときの中身)
  let cases : Array[(String, @view.Entry, Int32?, @view.Entry)] = [
    ("12/2", Value(Number(46358.0)), Some(16), Value(Text("12/2"))),
    ("1/5", Value(Number(46027.0)), Some(16), Value(Text("1/5"))),
    ("1月5日", Value(Number(46027.0)), Some(16), Value(Text("1月5日"))),
    ("5-Jan", Value(Number(46027.0)), Some(16), Value(Text("5-Jan"))),
    (
      "2026年1月5日",
      Value(Number(46027.0)),
      Some(14),
      Value(Number(46027.0)),
    ),
    ("2026/1/2", Value(Number(46024.0)), Some(14), Value(Number(46024.0))),
    ("1/5/2026", Value(Number(46027.0)), Some(14), Value(Number(46027.0))),
    ("9:30", Value(Number(9.5 / 24.0)), Some(20), Value(Number(9.5 / 24.0))),
    (
      "9:30:15",
      Value(Number((9.5 * 3600.0 + 15.0) / 86400.0)),
      Some(21),
      Value(Number((9.5 * 3600.0 + 15.0) / 86400.0)),
    ),
    (
      "9:30 PM",
      Value(Number(21.5 / 24.0)),
      Some(18),
      Value(Number(21.5 / 24.0)),
    ),
    (
      "1/5 9:30",
      Value(Number(46027.0 + 9.5 / 24.0)),
      Some(22),
      Value(Text("1/5 9:30")),
    ),
    // 暦に無い日、24 時より後、1900/3/1 より前は文字
    ("2/30", Value(Text("2/30")), None, Value(Text("2/30"))),
    ("25:00", Value(Text("25:00")), None, Value(Text("25:00"))),
    ("1900/1/5", Value(Text("1900/1/5")), None, Value(Text("1900/1/5"))),
    // ID の形の文字は日付にしない
    ("1.2", Value(Number(1.2)), None, Value(Number(1.2))),
    ("2.1.1", Value(Text("2.1.1")), None, Value(Text("2.1.1"))),
    ("'1/5", Value(Text("1/5")), None, Value(Text("1/5"))),
  ]
  for c in cases {
    let got = @view.parse_input(c.0, today=Some(today))
    assert_eq(got.entry, c.1, msg=c.0)
    assert_eq(got.num_fmt, c.2.map(n => @core.NumFmtSpec::Builtin(n)), msg=c.0)
    assert_eq(@view.parse_entry(c.0), c.3, msg=c.0)
  }
  // 1904 年基準のブックでは日付だけをずらし、時刻だけの値はずらさない
  assert_eq(
    @view.parse_entry("1/5", date_system=Date1904, today=Some(today)),
    Value(Number(46027.0 - 1462.0)),
  )
  assert_eq(
    @view.parse_entry("9:30", date_system=Date1904, today=Some(today)),
    Value(Number(9.5 / 24.0)),
  )
}

///|
test "SetBody: num_fmt、style、kind を往復し、両方書くか整数でないか、式でないセルの kind は断る" {
  // 同じセルを 2 回書く本文は断るので、セルごとに行を変える
  let at = (row : Int32) => @core.CellRef::parse("B\{row}").unwrap()
  let body : @view.SetBody = {
    sheet: "S",
    cells: [
      {
        at: at(1),
        entry: Value(Number(1.0)),
        expect: None,
        style: Some(Typed(Builtin(14))),
        kind: None,
      },
      {
        at: at(2),
        entry: Value(Number(1.5)),
        expect: None,
        style: Some(Typed(Code("\"$\"#,##0"))),
        kind: None,
      },
      {
        at: at(3),
        entry: Value(Number(2.0)),
        expect: None,
        style: Some(Restore(to=3, expect=5)),
        kind: None,
      },
      {
        at: at(4),
        entry: Value(Number(3.0)),
        expect: None,
        style: None,
        kind: None,
      },
      {
        at: at(5),
        entry: Formula("A1"),
        expect: None,
        style: None,
        kind: Some(Normal),
      },
      {
        at: at(6),
        entry: Formula("A1"),
        expect: None,
        style: None,
        kind: Some(Spill),
      },
    ],
    base: None,
    undoes: None,
  }
  assert_eq(@view.parse_set_body(body.to_json()), Ok(body))
  // (本文の cells の要素, 断るか)
  let cases : Array[(String, Bool)] = [
    ("{\"at\":\"A1\",\"value\":1,\"num_fmt\":14,\"style\":2}", true),
    ("{\"at\":\"A1\",\"value\":1,\"num_fmt\":1.5}", true),
    ("{\"at\":\"A1\",\"value\":1,\"num_fmt\":true}", true),
    // 書式の文字は、読めるかをブックを見るサーバーが確かめる
    ("{\"at\":\"A1\",\"value\":1,\"num_fmt\":\"0.00\"}", false),
    ("{\"at\":\"A1\",\"value\":1,\"num_fmt\":\"0.00\",\"style\":2}", true),
    ("{\"at\":\"A1\",\"value\":1,\"style\":-1}", true),
    ("{\"at\":\"A1\",\"value\":1,\"style\":\"2\"}", true),
    ("{\"at\":\"A1\",\"value\":1,\"style\":0,\"style_expect\":2}", false),
    // style には書いた後の書式の番号を付ける
    ("{\"at\":\"A1\",\"value\":1,\"style\":0}", true),
    ("{\"at\":\"A1\",\"value\":1,\"style_expect\":0}", true),
    ("{\"at\":\"A1\",\"value\":1,\"num_fmt\":14,\"style_expect\":0}", true),
    ("{\"at\":\"A1\",\"formula\":\"1\",\"kind\":\"normal\"}", false),
    // 配列数式は書けない。kind は式のセルにだけ付ける
    ("{\"at\":\"A1\",\"formula\":\"1\",\"kind\":\"array\"}", true),
    ("{\"at\":\"A1\",\"value\":1,\"kind\":\"normal\"}", true),
    // 同じセルを 2 回書かない。番地の大文字と小文字は同じセル
    ("{\"at\":\"A1\",\"value\":1},{\"at\":\"B1\",\"value\":2}", false),
    ("{\"at\":\"A1\",\"value\":1},{\"at\":\"A1\",\"value\":2}", true),
    ("{\"at\":\"a1\",\"value\":1},{\"at\":\"A1\",\"value\":2}", true),
  ]
  for c in cases {
    let j = @json.parse("{\"sheet\":\"S\",\"cells\":[\{c.0}]}")
    assert_eq(@view.parse_set_body(j) is Err(_), c.1, msg=c.0)
  }
}

///|
test "revert_body: 書式を変えたセルは書く前の書式に、式は書く前の種類に戻す" {
  let at = @core.CellRef::parse("A1").unwrap()
  let reply : Json = {
    "version": 7,
    "sheet": "S",
    "circular": null,
    "written": [
      {
        "at": "A1",
        "before": { "value": null },
        "after": { "value": 46441 },
        "style_before": 0,
        "style_after": 3,
      },
      { "at": "A2", "before": { "value": 1 }, "after": { "value": 2 } },
      {
        "at": "A3",
        "before": { "formula": "A1" },
        "after": { "value": 2 },
        "before_kind": "normal",
      },
    ],
  }
  let r = @view.SetReply::of_json(reply).unwrap()
  let (sheet, written) = (r.sheet, r.written)
  assert_eq(written[0].style_before, Some(0))
  let body = @view.revert_body(sheet, written, version=Some(7))
  assert_eq(body.undoes, Some(7))
  assert_eq(body.cells[0], {
    at,
    entry: Value(Empty),
    expect: Some(Value(Number(46441.0))),
    style: Some(Restore(to=0, expect=3)),
    kind: None,
  })
  assert_eq(body.cells[1].style, None)
  // 式は書く前の種類で書き戻す
  assert_eq(body.cells[2].kind, Some(Normal))
}

///|
/// Excel（en-US）が数として受ける打ち方と、打った形が表す表示の形式（組み込みの番号か書式の文字）。
test "parse_input: 桁区切り、%、$、括弧の負の数、指数を数に読み、形式を返す" {
  let cases : Array[(String, @view.Entry, @core.NumFmtSpec?)] = [
    ("12", Value(Number(12.0)), None),
    ("-3.5", Value(Number(-3.5)), None),
    ("+5", Value(Number(5.0)), None),
    (".5", Value(Number(0.5)), None),
    ("5.", Value(Number(5.0)), None),
    ("(5)", Value(Number(-5.0)), None),
    // 桁区切り
    ("1,234", Value(Number(1234.0)), Some(Builtin(3))),
    ("1,234,567.5", Value(Number(1234567.5)), Some(Builtin(4))),
    ("-1,234", Value(Number(-1234.0)), Some(Builtin(3))),
    ("(1,234)", Value(Number(-1234.0)), Some(Builtin(3))),
    (" 1,234 ", Value(Number(1234.0)), Some(Builtin(3))),
    ("12,34", Value(Text("12,34")), None),
    (",123", Value(Text(",123")), None),
    ("1,,234", Value(Text("1,,234")), None),
    ("1234,", Value(Text("1234,")), None),
    ("1234,567", Value(Text("1234,567")), None),
    // パーセント
    ("10%", Value(Number(0.1)), Some(Builtin(9))),
    ("12.5%", Value(Number(0.125)), Some(Builtin(10))),
    ("-10%", Value(Number(-0.1)), Some(Builtin(9))),
    ("(5%)", Value(Number(-0.05)), Some(Builtin(9))),
    ("1,000%", Value(Number(10.0)), Some(Builtin(9))),
    ("10 %", Value(Text("10 %")), None),
    ("%10", Value(Text("%10")), None),
    ("10%%", Value(Text("10%%")), None),
    // 通貨。書式の文字で当てる（組み込みの通貨の 5〜8 はロケールで記号が変わるので当てない）
    ("$1,234", Value(Number(1234.0)), Some(Code("\"$\"#,##0"))),
    ("$1,234.50", Value(Number(1234.5)), Some(Code("\"$\"#,##0.00"))),
    ("-$5", Value(Number(-5.0)), Some(Code("\"$\"#,##0"))),
    ("$-5", Value(Number(-5.0)), Some(Code("\"$\"#,##0"))),
    ("($5)", Value(Number(-5.0)), Some(Code("\"$\"#,##0"))),
    ("($1,234)", Value(Number(-1234.0)), Some(Code("\"$\"#,##0"))),
    ("$5%", Value(Text("$5%")), None),
    ("1234$", Value(Text("1234$")), None),
    ("€5", Value(Text("€5")), None),
    // 指数
    ("1e3", Value(Number(1000.0)), Some(Builtin(11))),
    // Excel が組み込みの形式で見せた文字も、打ち直せば同じ値と形式になる
    ("1.00E+03", Value(Number(1000.0)), Some(Builtin(11))),
    ("1,234.00", Value(Number(1234.0)), Some(Builtin(4))),
    ("12.50%", Value(Number(0.125)), Some(Builtin(10))),
    ("1.5E-3", Value(Number(0.0015)), Some(Builtin(11))),
    ("2E+05", Value(Number(200000.0)), Some(Builtin(11))),
    ("1e", Value(Text("1e")), None),
    ("E3", Value(Text("E3")), None),
    ("1,234e3", Value(Text("1,234e3")), None),
    // 符号は 1 つまで、括弧の中には書けない、後ろのマイナスは読まない
    ("--5", Value(Text("--5")), None),
    ("(-5)", Value(Text("(-5)")), None),
    ("-$-5", Value(Text("-$-5")), None),
    ("5-", Value(Text("5-")), None),
    ("(5", Value(Text("(5")), None),
    ("$", Value(Text("$")), None),
    ("()", Value(Text("()")), None),
    ("inf", Value(Text("inf")), None),
    ("1e999", Value(Text("1e999")), None),
    // 文字として打った数は、形式も当てない
    ("'1,234", Value(Text("1,234")), None),
  ]
  for c in cases {
    let got = @view.parse_input(c.0)
    assert_eq(got.entry, c.1, msg=c.0)
    assert_eq(@view.parse_entry(c.0), c.1, msg=c.0)
    assert_eq(got.num_fmt, c.2, msg=c.0)
  }
}

///|
test "打った式は、本文の JSON を経ても = の数を変えずに読まれ、= が 2 つの式は断られる" {
  // (打った文字, 読んだ中身か、断られるか)
  let cases : Array[(String, Result[@view.Entry, Unit])] = [
    ("=A1", Ok(Formula("A1"))),
    ("=SUM(A1:A3)", Ok(Formula("SUM(A1:A3)"))),
    ("==A1", Err(())),
    ("= =A1", Err(())),
  ]
  for c in cases {
    let got = @view.entry_of_json(@view.parse_entry(c.0).to_json()).map_err(_ => {
      ()
    })
    assert_eq(got, c.1, msg=c.0)
  }
}
