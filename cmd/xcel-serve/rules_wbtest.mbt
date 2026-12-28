///|
/// 見本のブック（タスクのシートに入力規則 2 つと条件付き書式の規則 4 つ）を、ファイルから開いた State にする。
fn rules_state() -> State {
  let book = @xlsx.Book::open(@testbook.sample()) catch { e => abort("\{e}") }
  State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46440.0)
}

///|
fn send_rule(
  s : State,
  e : Edits,
  op : @view.RuleOp,
  body : String,
) -> (Int32, Json, Bool) {
  parts_of(handle_rules(s, e, op, body), e)
}

///|
test "POST /api/validations: 状態の列の選択肢を 1 つ足すと、前の規則と、展開した選択肢を返す" {
  let s = rules_state()
  let e = Edits::new()
  let (status, reply, changed) = send_rule(
    s,
    e,
    Validation,
    "{\"sheet\":\"タスク\",\"index\":0,\"rule\":{\"ranges\":[\"F2:F4\"],\"type\":\"list\",\"source\":\"\\\"未着手,着手,完了,保留\\\"\"}}",
  )
  assert_eq(
    (status, changed, e.version.now),
    (200, true, 1),
    msg=reply.stringify(),
  )
  assert_eq(get(reply, "op"), "replace")
  assert_eq(get(get(reply, "before"), "source"), "一覧!$A$1:$A$3")
  assert_eq(get(get(reply, "rule"), "choices"), [
    "未着手", "着手", "完了", "保留",
  ])
  // 書き込みの記録（changes）には入らない
  assert_eq(e.human.cells.length(), 0)
  // 保存して開き直すと同じ規則
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch {
    err => abort("\{err}")
  }
  assert_eq(
    reopened.workbook.sheet("タスク").unwrap().validations(),
    s.book.sheet("タスク").unwrap().validations(),
  )
}

///|
test "POST /api/cf: ガントの規則の式、範囲、色を置き換え、足し、消す。同じ中身の置き換えは版を上げない" {
  let s = rules_state()
  let e = Edits::new()
  let styles = s.book.styles
  let dxfs = styles.dxfs.length()
  let (status, reply, changed) = send_rule(
    s,
    e,
    Cf,
    "{\"sheet\":\"タスク\",\"priority\":2,\"rule\":{\"ranges\":[\"H2:K4\"],\"type\":\"expression\",\"formula\":\"AND(H$1>=$B2,H$1<$C2)\",\"stop_if_true\":true,\"format\":{\"fill\":\"#FF0000\"}}}",
  )
  assert_eq(
    (status, changed, e.version.now),
    (200, true, 1),
    msg=reply.stringify(),
  )
  assert_eq(get(get(reply, "before"), "formula"), "AND(H$1>=$B2,H$1<=$C2)")
  assert_eq(get(get(get(reply, "rule"), "format"), "fill"), "#FF0000")
  assert_eq(styles.dxfs.length(), dxfs + 1)
  // 返事の rule をそのまま送ると、同じ中身なので版を上げず、流さない
  let again : Json = {
    "sheet": "タスク",
    "priority": 2,
    "rule": get(reply, "rule"),
  }
  let (status, _, changed) = send_rule(s, e, Cf, again.stringify())
  assert_eq((status, changed, e.version.now), (200, false, 1))
  // priority を省いて足すと最後
  let (status, reply, _) = send_rule(
    s,
    e,
    Cf,
    "{\"sheet\":\"タスク\",\"rule\":{\"ranges\":[\"E2:E4\"],\"type\":\"duplicate_values\"}}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(get(reply, "rule"), "priority"), 5)
  // other（dataBar）は消せる
  let (status, reply, _) = send_rule(
    s,
    e,
    Cf,
    "{\"sheet\":\"タスク\",\"priority\":4,\"rule\":null}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(get(reply, "before"), "xlsx_type"), "dataBar")
  assert_eq(
    s.book.sheet("タスク").unwrap().cf_rules().map(x => x.rule.priority),
    [1, 2, 3, 5],
  )
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch {
    err => abort("\{err}")
  }
  assert_eq(
    reopened.workbook.sheet("タスク").unwrap().cf_rules(),
    s.book.sheet("タスク").unwrap().cf_rules(),
  )
}

///|
test "POST /api/validations と /api/cf: 誤った要求は断り、規則、書式の表、版を変えない" {
  let rule = "\"ranges\":[\"E2:E4\"],\"type\":\"expression\",\"formula\":\"E2\""
  let cases : Array[(@view.RuleOp, String, Int32)] = [
    (Cf, "{", 400),
    (
      Cf,
      "{\"sheet\":\"タスク\",\"rule\":{\"ranges\":[\"E2\"],\"type\":\"expression\",\"formula\":\"=A1+\"}}",
      400,
    ),
    (Cf, "{\"sheet\":\"Nope\",\"rule\":{\{rule}}}", 404),
    (Cf, "{\"sheet\":\"タスク\",\"priority\":9,\"rule\":null}", 404),
    (Validation, "{\"sheet\":\"タスク\",\"index\":2,\"rule\":null}", 404),
    (
      Cf,
      "{\"sheet\":\"タスク\",\"priority\":4,\"rule\":{\{rule},\"format\":{\"fill\":\"#00FF00\"}}}",
      409,
    ),
    (
      Cf,
      "{\"sheet\":\"タスク\",\"priority\":1,\"rule\":{\{rule},\"priority\":2}}",
      400,
    ),
    (
      Validation,
      "{\"sheet\":\"タスク\",\"rule\":{\"ranges\":[\"F4:F5\"],\"type\":\"any\"}}",
      409,
    ),
    (Cf, "{\"sheet\":\"タスク\",\"rule\":{\{rule}},\"base\":3}", 400),
  ]
  for c in cases {
    let s = rules_state()
    let e = Edits::new()
    let sheet = s.book.sheet("タスク").unwrap()
    let (cfs, dvs, dxfs) = (
      sheet.cf_rules(),
      sheet.validations(),
      s.book.styles.dxfs.length(),
    )
    let (status, reply, changed) = send_rule(s, e, c.0, c.1)
    assert_eq(
      (status, changed, e.version.now),
      (c.2, false, 0),
      msg=c.1 + " " + reply.stringify(),
    )
    assert_eq(sheet.cf_rules(), cfs, msg=c.1)
    assert_eq(sheet.validations(), dvs, msg=c.1)
    assert_eq(s.book.styles.dxfs.length(), dxfs, msg=c.1)
  }
}

///|
test "POST /api/cf: シートの拡張に x14 の規則があれば 409" {
  let ext = "<extLst><ext uri=\"{78C0D931-6437-407d-A8EE-F0AAD7539E65}\" xmlns:x14=\"http://schemas.microsoft.com/office/spreadsheetml/2009/9/main\">" +
    "<x14:conditionalFormattings><x14:conditionalFormatting><xm:sqref>A1</xm:sqref></x14:conditionalFormatting></x14:conditionalFormattings></ext></extLst>"
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml("", after=ext)),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { err => abort("\{err}") }
  let s = State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46440.0)
  let name = s.book.sheets()[0].name()
  let (status, _, _) = send_rule(
    s,
    Edits::new(),
    Cf,
    "{\"sheet\":\"\{name}\",\"rule\":{\"ranges\":[\"A1\"],\"type\":\"unique_values\"}}",
  )
  assert_eq(status, 409)
}

///|
test "POST /api/cf: 読んだ規則をそのまま送り返すと、表示の形式と自動の色を持つ書式（dxf 1）でも通り、版を上げない" {
  let s = rules_state()
  let e = Edits::new()
  let sheet = s.book.sheet("タスク").unwrap()
  // priority 1 は expression、3 は cell_is。どちらも dxf 1（太字、自動の文字の色、表示の形式 0.0）
  for p in [1, 3] {
    let k = sheet.cf_rules().search_by(x => x.rule.priority == p).unwrap()
    let rule = @view.cf_rule_json(sheet.cf_rules()[k], s.book.styles)
    let body : Json = {
      "sheet": "タスク",
      "priority": p.to_double(),
      "rule": rule,
    }
    let (status, reply, changed) = send_rule(s, e, Cf, body.stringify())
    assert_eq((status, changed), (200, false), msg="\{p} \{reply.stringify()}")
    assert_eq(get(reply, "before"), get(reply, "rule"), msg="\{p}")
  }
  // cell_is の式だけを直すと、dxf 1 のまま置き換わる
  let (status, reply, changed) = send_rule(
    s,
    e,
    Cf,
    "{\"sheet\":\"タスク\",\"priority\":3,\"rule\":{\"ranges\":[\"B2:B4\",\"D2:D4\"],\"type\":\"cell_is\",\"operator\":\"notBetween\",\"formulas\":[\"46440\",\"=46450\"],\"dxf\":1}}",
  )
  assert_eq(
    (status, changed, e.version.now),
    (200, true, 1),
    msg=reply.stringify(),
  )
  let k = sheet.cf_rules().search_by(x => x.rule.priority == 3).unwrap()
  assert_eq(sheet.cf_rules()[k].rule, {
    kind: CellIs(NotBetween("46440", "46450")),
    priority: 3,
    stop_if_true: false,
    dxf: Some(1),
  })
  assert_eq(s.book.styles.dxfs.length(), 2)
}

///|
test "POST /api/cf: 元の書式と同じ中身を format で書いても、ファイルから読んだ dxf は使い回さず後ろに足す" {
  let s = rules_state()
  let e = Edits::new()
  // dxf 0 は塗り #4472C4 だけ。ファイルの dxf は罫線などを読み落としうるので、中身で当てない
  let body = "{\"sheet\":\"タスク\",\"rule\":{\"ranges\":[\"E2:E4\"],\"type\":\"unique_values\",\"format\":{\"fill\":\"#4472C4\"}}}"
  let (status, reply, _) = send_rule(s, e, Cf, body)
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(get(reply, "rule"), "dxf"), 2)
  // 開いた後に足した書式は使い回す
  let (_, reply, _) = send_rule(s, e, Cf, body)
  assert_eq(get(get(reply, "rule"), "dxf"), 2)
  assert_eq(s.book.styles.dxfs.length(), 3)
}

///|
test "POST /api/cf: 置き換えた式が元と表示で同じなら、元の綴りを残す" {
  let s = rules_state()
  let e = Edits::new()
  let sheet = s.book.sheet("タスク").unwrap()
  // ファイルの綴り（_xlfn. 付き、空白入り）を持つ規則を置く。読む形では接頭辞を外して見せる。読み直した綴りは
  // 空白を詰めるので、元の綴りを残したかが分かる
  let k = sheet.cf_rules().search_by(x => x.rule.priority == 1).unwrap()
  let entry = sheet.cf_rules()[k]
  sheet
  .put_cf_rule(Some(1), {
    ..entry,
    rule: { ..entry.rule, kind: Expression("_xlfn.ISOWEEKNUM( H$1 ) = 1"), },
  })
  .unwrap()
  |> ignore
  let (status, reply, _) = send_rule(
    s,
    e,
    Cf,
    "{\"sheet\":\"タスク\",\"priority\":1,\"rule\":{\"ranges\":[\"H2:J4\"],\"type\":\"expression\",\"formula\":\"ISOWEEKNUM( H$1 ) = 1\",\"stop_if_true\":true,\"dxf\":1}}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  let k = sheet.cf_rules().search_by(x => x.rule.priority == 1).unwrap()
  assert_eq(
    sheet.cf_rules()[k].rule.kind,
    Expression("_xlfn.ISOWEEKNUM( H$1 ) = 1"),
  )
  assert_eq(sheet.cf_rules()[k].rule.stop_if_true, true)
}

///|
test "POST /api/cf: 既にある priority を指して足すと、その番号以上の規則を後ろへずらす" {
  let s = rules_state()
  let (status, reply, _) = send_rule(
    s,
    Edits::new(),
    Cf,
    "{\"sheet\":\"タスク\",\"rule\":{\"ranges\":[\"E2:E4\"],\"type\":\"duplicate_values\",\"priority\":2}}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(
    s.book
    .sheet("タスク")
    .unwrap()
    .cf_rules()
    .map(x => (x.ranges[0].to_a1(), x.rule.priority)),
    [("H2:J4", 1), ("E2:E4", 2), ("H2:J4", 3), ("B2:B4", 4), ("B2:B4", 5)],
  )
}

///|
test "POST /api/cf: 同じ priority の規則が 2 つ以上あるシートは、どの編集も 409 で断る" {
  let s = rules_state()
  let sheet = s.book.sheet("タスク").unwrap()
  // xlsx は priority の重なりを禁じない。モデルに直に置いて作る
  sheet
  .add_conditional_format({
    ranges: [@core.Range::parse("E2").unwrap()],
    rules: [
      { kind: UniqueValues, priority: 2, stop_if_true: false, dxf: None, },
    ],
  })
  .unwrap()
  let before = sheet.cf_rules()
  for
    body in [
      "{\"sheet\":\"タスク\",\"priority\":2,\"rule\":null}", "{\"sheet\":\"タスク\",\"priority\":1,\"rule\":null}",
      "{\"sheet\":\"タスク\",\"rule\":{\"ranges\":[\"E3\"],\"type\":\"unique_values\"}}",
    ] {
    let (status, _, _) = send_rule(s, Edits::new(), Cf, body)
    assert_eq(status, 409, msg=body)
  }
  assert_eq(sheet.cf_rules(), before)
}

///|
test "GET /api/cell: 入力規則の掛かるセルだけ validation に規則と展開した選択肢を返す" {
  let s = rules_state()
  let e = Edits::new()
  let sheet = s.book.sheet("タスク").unwrap()
  let cell = at => {
    cell_input_json(s, e, sheet, @core.CellRef::parse(at).unwrap())
  }
  let v = get(cell("F3"), "validation")
  assert_eq((get(v, "index"), get(v, "type")), (0, "list"))
  assert_eq(get(v, "choices"), ["未着手", "着手", "完了"])
  assert_eq(get(get(cell("B2"), "validation"), "type"), "custom")
  guard cell("A2") is Object(o) else { fail("オブジェクトでない") }
  assert_eq(o.get("validation"), None)
}

///|
test "GET /api/validate: 打った文字が入力規則に合うか" {
  let s = rules_state()
  // 断る custom の規則を C2:C4 に足す
  let (status, reply, _) = send_rule(
    s,
    Edits::new(),
    Validation,
    "{\"sheet\":\"タスク\",\"rule\":{\"ranges\":[\"C2:C4\"],\"type\":\"custom\",\"formula\":\"C2>0\"}}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  let custom = reply
  // 1 から 5 の整数の規則を G2:G4 に足す
  let (status, reply, _) = send_rule(
    s,
    Edits::new(),
    Validation,
    "{\"sheet\":\"タスク\",\"rule\":{\"ranges\":[\"G2:G4\"],\"type\":\"whole\",\"formulas\":[\"1\",\"5\"]}}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  let sheet = s.book.sheet("タスク").unwrap()
  let g2 = @core.CellRef::parse("G2").unwrap()
  let before = sheet.get(g2)
  let cases : Array[(String, String, Json)] = [
    // 選択肢の 1 つ。大文字小文字と数と文字の違いは core の accepts が見る
    ("F2", "着手", { "ok": true }),
    // 選択肢を指す式は、評価した値で確かめる
    ("F2", "=一覧!A1", { "ok": true }),
    // allow_blank
    ("F2", "", { "ok": true }),
    // 規則の無いセル
    ("A2", "何でも", { "ok": true }),
    // 打った文字は数に読んでから比べる
    ("G2", "5", { "ok": true }),
    ("G2", "6", { "ok": false, "rule": get(reply, "rule") }),
    // 式は評価した値で比べる。エラー値は合わない
    ("G2", "=2*3", { "ok": false, "rule": get(reply, "rule") }),
    ("G2", "=1/0", { "ok": false, "rule": get(reply, "rule") }),
    // 規則の show_error が偽なら、Excel と同じく何でも受ける
    ("B2", "abc", { "ok": true }),
    // custom の式（C2>0）は、打ったセルが打った値を持つとして評価する。今の C2 の値では決めない
    ("C2", "3", { "ok": true }),
    ("C3", "-1", { "ok": false, "rule": get(custom, "rule") }),
    ("C4", "=2-5", { "ok": false, "rule": get(custom, "rule") }),
  ]
  for c in cases {
    let (at, input, want) = c
    assert_eq(
      validate_reply(s, sheet, @core.CellRef::parse(at).unwrap(), input),
      want,
      msg="\{at} \{input}",
    )
  }
  // 確かめるだけで書かない
  assert_eq(sheet.get(g2), before)
  // 合わなければ、画面が断り方を決める規則を返す
  let r = validate_reply(
    s,
    sheet,
    @core.CellRef::parse("F2").unwrap(),
    "無い値",
  )
  assert_eq(get(r, "ok"), false)
  assert_eq(get(get(r, "rule"), "error_style"), "stop")
  // 確かめた規則と同じ番号の規則を返す
  assert_eq(get(get(r, "rule"), "index"), 0)
}

///|
test "range_input_json: 表示の形式が日付のセルだけに date を付ける" {
  let s = rules_state()
  let sheet = s.book.sheet("タスク").unwrap()
  let (status, j) = range_input_json(s, sheet, "A2:E2")
  assert_eq(status, 200)
  guard get(j, "rows") is Array([Array(cells)]) else { fail("行が無い") }
  // A 文字、B yyyy/mm/dd、C m/d、D ddd（式）、E 真偽
  assert_eq(cells.map(c => c is Object(o) && o.get("date") is Some(True)), [
    false, true, true, true, false,
  ])
}

///|
test "POST /api/validations と /api/cf: expect が指した番号の今の規則と違えば 409 で断り、同じか省けば当てる" {
  // (名前, 口, 指す番号, rule, expect を読む番号（None は省く）, 状態の番号)
  let v0 = "{\"ranges\":[\"F2:F4\"],\"type\":\"list\",\"source\":\"\\\"a,b\\\"\"}"
  let cases : Array[(String, @view.RuleOp, Int32, String, Int32?, Int32)] = [
    (
      "入力規則を読んだとおりに置き換える",
      Validation,
      0,
      v0,
      Some(0),
      200,
    ),
    (
      "入力規則の番号がずれた（別の規則を読んでいた）",
      Validation,
      0,
      v0,
      Some(1),
      409,
    ),
    (
      "入力規則を消すとき、番号がずれた",
      Validation,
      0,
      "null",
      Some(1),
      409,
    ),
    ("省けば比べない", Validation, 0, "null", None, 200),
    (
      "条件付き書式を読んだとおりに消す",
      Cf,
      1,
      "null",
      Some(1),
      200,
    ),
    ("条件付き書式の priority がずれた", Cf, 1, "null", Some(2), 409),
  ]
  for c in cases {
    let s = rules_state()
    let e = Edits::new()
    let sheet = s.book.sheet("タスク").unwrap()
    let validations = sheet.validations().copy()
    let cf = sheet.cf_rules().copy()
    let expect = match c.4 {
      None => ""
      Some(i) => {
        let now = match c.1 {
          Validation =>
            @view.validation_json(
              sheet.validations()[i],
              i,
              ev=s.calc.validation_evaluator("タスク"),
            )
          Cf => {
            let k = sheet
              .cf_rules()
              .search_by(x => x.rule.priority == i)
              .unwrap()
            @view.cf_rule_json(sheet.cf_rules()[k], s.book.styles)
          }
        }
        ",\"expect\":\{now.stringify()}"
      }
    }
    let key = @view.rule_key(c.1)
    let (status, reply, _) = send_rule(
      s,
      e,
      c.1,
      "{\"sheet\":\"タスク\",\"\{key}\":\{c.2},\"rule\":\{c.3}\{expect}}",
    )
    assert_eq(status, c.5, msg=c.0 + " " + reply.stringify())
    if status == 409 {
      assert_eq(e.version.now, 0, msg=c.0)
      assert_eq(sheet.validations(), validations, msg=c.0)
      assert_eq(sheet.cf_rules(), cf, msg=c.0)
    }
  }
}
