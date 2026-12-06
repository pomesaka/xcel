///|
fn obj(text : String) -> Json {
  @json.parse(text) catch {
    e => abort("\{e}")
  }
}

///|
test "入力規則: 読む形をそのまま書く形として読むと元に戻る（読むだけの欄は見ない）" {
  let book = @xlsx.Book::open(@testbook.sample())
  for i, v in book.workbook.sheet("タスク").unwrap().validations() {
    let j = @view.validation_json(v, i)
    guard j is Object(o) else { fail("object でない") }
    o["choices"] = Json::array([Json::string("x")])
    assert_eq(@view.parse_validation(Json::object(o)), Ok(v), msg="\{i}")
  }
}

///|
test "条件付き書式: 読む形をそのまま書く形として読むと、priority と書式の番号（dxf）が戻る。other は断る" {
  let book = @xlsx.Book::open(@testbook.sample())
  let styles = book.workbook.styles
  for e in book.workbook.sheet("タスク").unwrap().cf_rules() {
    let got = @view.parse_cf_rule(@view.cf_rule_json(e, styles), styles)
    match e.rule.kind {
      Unsupported(_) => assert_true(got is Err(_))
      kind =>
        assert_eq(
          got,
          Ok({
            ranges: e.ranges,
            kind,
            priority: Some(e.rule.priority),
            stop_if_true: e.rule.stop_if_true,
            format: match e.rule.dxf {
              Some(i) => Dxf(i)
              None => NoFormat
            },
          }),
          msg="\{e.rule.priority}",
        )
    }
  }
}

///|
test "条件付き書式の書式: dxf と format の組で、元の書式、新しい書式、書式なしを分け、食い違えば断る" {
  let book = @xlsx.Book::open(@testbook.sample())
  let styles = book.workbook.styles
  // 見本の dxf 1 は太字、自動の文字の色（読む形では null）、表示の形式 0.0
  let base = "\"ranges\":[\"A1\"],\"type\":\"expression\",\"formula\":\"A1\""
  let dxf1 = "{\"fill\":null,\"font_color\":null,\"bold\":true,\"italic\":null,\"num_fmt\":\"0.0\"}"
  let red : @core.DiffFormat = {
    num_fmt: None,
    bold: None,
    italic: None,
    font_color: None,
    fill: Some(Solid(Rgb(0xFFFF0000))),
  }
  let ok : Array[(String, @view.CfFormat)] = [
    ("\"dxf\":1,\"format\":\{dxf1}", Dxf(1)),
    ("\"dxf\":1", Dxf(1)),
    ("\"dxf\":null,\"format\":{\"fill\":\"#ff0000\"}", New(red)),
    ("\"format\":{\"fill\":\"#FF0000\"}", New(red)),
    ("\"dxf\":null,\"format\":null", NoFormat),
    ("\"stop_if_true\":false", NoFormat),
  ]
  for c in ok {
    let got = @view.parse_cf_rule(obj("{\{base},\{c.0}}"), styles)
    assert_eq(got.map(s => s.format), Ok(c.1), msg=c.0)
  }
  let bad = [
    // format を変えたのに dxf を残した
    "\"dxf\":1,\"format\":{\"fill\":\"#FF0000\",\"font_color\":null,\"bold\":true,\"italic\":null,\"num_fmt\":\"0.0\"}",
    "\"dxf\":1,\"format\":null", "\"dxf\":2", "\"dxf\":-1", "\"dxf\":\"1\"",
  ]
  for c in bad {
    assert_true(
      @view.parse_cf_rule(obj("{\{base},\{c}}"), styles) is Err(_),
      msg=c,
    )
  }
}

///|
test "書く形: type と欄の組が合わないか、値の形が違えば断る" {
  let base = "\"ranges\":[\"A1:A3\"]"
  let dv_cases = [
    "{\{base},\"type\":\"list\"}",
    "{\{base},\"type\":\"custom\",\"source\":\"\\\"a\\\"\"}",
    "{\{base},\"type\":\"whole\",\"operator\":\"between\",\"formulas\":[\"1\"]}",
    "{\{base},\"type\":\"whole\",\"operator\":\"equal\",\"formulas\":[\"1\",\"2\"]}",
    "{\{base},\"type\":\"list\",\"source\":\"\\\"a\\\"\",\"formula\":\"1\"}",
    "{\{base},\"type\":\"list\",\"source\":\"\\\"a\\\"\",\"error_style\":\"stop2\"}",
    "{\"ranges\":[],\"type\":\"any\"}",
    "{\"ranges\":[\"A0\"],\"type\":\"any\"}",
  ]
  for c in dv_cases {
    assert_true(@view.parse_validation(obj(c)) is Err(_), msg=c)
  }
  let cf_cases = [
    "{\{base},\"type\":\"cell_is\",\"formula\":\"1\"}",
    "{\{base},\"type\":\"expression\",\"formula\":\"A1\",\"operator\":\"equal\"}",
    "{\{base},\"type\":\"other\"}",
    "{\{base},\"type\":\"expression\",\"formula\":\"A1\",\"format\":{\"fill\":\"FF0000\"}}",
    "{\{base},\"type\":\"expression\",\"formula\":\"A1\",\"format\":{\"fill\":\"#FF00\"}}",
    "{\{base},\"type\":\"expression\",\"formula\":\"A1\",\"format\":{\"border\":\"x\"}}",
    "{\{base},\"type\":\"expression\",\"formula\":\"A1\",\"priority\":0}",
  ]
  for c in cf_cases {
    assert_true(
      @view.parse_cf_rule(obj(c), @core.StyleTable::new()) is Err(_),
      msg=c,
    )
  }
  // 小文字の色と、先頭の = は受ける
  let ok = @view.parse_cf_rule(
    obj("{\{base},\"type\":\"expression\",\"formula\":\"=A1>0\"}"),
    @core.StyleTable::new(),
  )
  assert_eq(ok.map(s => s.kind), Ok(Expression("A1>0")))
}

///|
test "parse_rule_body: 足す、置き換える、消す。消すのに番号が無い、番号が負か整数でない本文は断る" {
  let ok : Array[(@view.RuleOp, String, @view.RuleAction)] = [
    (Validation, "{\"sheet\":\"S\",\"rule\":{}}", Add({})),
    (Validation, "{\"sheet\":\"S\",\"index\":0,\"rule\":{}}", Replace(0, {})),
    (Cf, "{\"sheet\":\"S\",\"priority\":3,\"rule\":null}", Delete(3)),
    (
      Cf,
      "{\"sheet\":\"S\",\"priority\":3,\"rule\":null,\"expect\":{\"priority\":3}}",
      Delete(3),
    ),
  ]
  for c in ok {
    let got = @view.parse_rule_body(obj(c.1), c.0)
    assert_eq(got.map(b => b.action), Ok(c.2), msg=c.1)
    // 本文に書き戻すと同じ形
    assert_eq(got.map(b => b.to_json(c.0)), Ok(obj(c.1)), msg=c.1)
  }
  let bad : Array[(@view.RuleOp, String)] = [
    (Cf, "{\"sheet\":\"S\",\"rule\":null}"),
    (Validation, "{\"sheet\":\"S\",\"index\":-1,\"rule\":null}"),
    (Validation, "{\"sheet\":\"S\",\"index\":1.5,\"rule\":null}"),
    (Validation, "{\"sheet\":\"S\",\"index\":\"1\",\"rule\":null}"),
    (Cf, "{\"sheet\":\"S\",\"rule\":{},\"base\":\"x\"}"),
    (Cf, "{\"sheet\":\"S\",\"rule\":[1]}"),
    // 足す規則には比べる今の規則が無い
    (Validation, "{\"sheet\":\"S\",\"rule\":{},\"expect\":{}}"),
    (Validation, "{\"sheet\":\"S\",\"index\":0,\"rule\":null,\"expect\":[]}"),
  ]
  for c in bad {
    assert_true(@view.parse_rule_body(obj(c.1), c.0) is Err(_), msg=c.1)
  }
}

///|
test "rule_expect_matches: 欄の順、index、選択肢の展開は見ず、ほかの欄の違いと欠けは違うとする" {
  let now = "{\"index\":1,\"ranges\":[\"A1:A3\"],\"type\":\"list\",\"prompt\":{\"title\":\"t\",\"text\":\"x\"},\"choices\":[\"a\"]}"
  let cases : Array[(String, String, Bool)] = [
    ("同じ", now, true),
    (
      "欄の順が違う", "{\"type\":\"list\",\"ranges\":[\"A1:A3\"],\"index\":1,\"prompt\":{\"text\":\"x\",\"title\":\"t\"},\"choices\":[\"a\"]}",
      true,
    ),
    (
      "index と選択肢が違う（番号と値は中身でない）", "{\"index\":0,\"ranges\":[\"A1:A3\"],\"type\":\"list\",\"prompt\":{\"title\":\"t\",\"text\":\"x\"},\"choices\":[\"b\"]}",
      true,
    ),
    (
      "範囲が違う", "{\"index\":1,\"ranges\":[\"A1:A4\"],\"type\":\"list\",\"prompt\":{\"title\":\"t\",\"text\":\"x\"}}",
      false,
    ),
    (
      "入れ子の欄が違う", "{\"index\":1,\"ranges\":[\"A1:A3\"],\"type\":\"list\",\"prompt\":{\"title\":\"t\",\"text\":\"y\"}}",
      false,
    ),
    (
      "欄が欠けている", "{\"index\":1,\"ranges\":[\"A1:A3\"],\"type\":\"list\"}",
      false,
    ),
    ("オブジェクトでない", "[]", false),
  ]
  for c in cases {
    assert_eq(
      @view.rule_expect_matches(@json.parse(c.1), @json.parse(now)),
      c.2,
      msg=c.0,
    )
  }
}
