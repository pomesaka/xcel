///|
/// change の event の data。client が書き手、written は (番地, before, after)。
fn clash_event(
  sheet : String,
  client : String,
  written : Array[(String, Json, Json)],
) -> Json {
  {
    "version": 5,
    "sheet": Json::string(sheet),
    "client": Json::string(client),
    "written": Json::array(
      written.map(w => { "at": Json::string(w.0), "before": w.1, "after": w.2 }),
    ),
  }
}

///|
test "EditClash::of_event: ほかの書き手が打っているセルを書いたときだけ衝突にし、expect は打ち始めた中身" {
  let b3 = @core.CellRef::parse("B3").unwrap()
  let empty : Json = { "value": Json::null() }
  let x : Json = { "value": "x" }
  let clash = (author : Author, expect : @view.Entry, now : @view.Entry) => {
    Some(EditClash::{ sheet: "S", at: b3, author, expect, now, })
  }
  // (名前, 前の衝突, event, 後の衝突)
  let cases : Array[(String, EditClash?, Json, EditClash?)] = [
    (
      "同じシートの同じセルを CLI が書いた",
      None,
      clash_event("S", "", [("B3", empty, x)]),
      clash(Cli, Value(Empty), Value(Text("x"))),
    ),
    (
      "ほかの画面が書いた",
      None,
      clash_event("S", "other", [("B3", x, { "formula": "A1+2" })]),
      clash(OtherScreen, Value(Text("x")), Formula("A1+2")),
    ),
    (
      "自分の書き込み",
      None,
      clash_event("S", "me", [("B3", empty, x)]),
      None,
    ),
    (
      "同じシートの別のセル",
      None,
      clash_event("S", "", [("B4", empty, x)]),
      None,
    ),
    (
      "別のシートの同じ番地",
      None,
      clash_event("T", "", [("B3", empty, x)]),
      None,
    ),
    (
      "続けて届くと、expect は最初の before のまま、今の中身は新しいもの",
      clash(Cli, Value(Empty), Value(Text("x"))),
      clash_event("S", "", [("B3", x, { "value": 2 })]),
      clash(Cli, Value(Empty), Value(Number(2.0))),
    ),
    (
      "関係の無い event では前の衝突のまま",
      clash(Cli, Value(Empty), Value(Text("x"))),
      clash_event("S", "", [("C9", empty, x)]),
      clash(Cli, Value(Empty), Value(Text("x"))),
    ),
  ]
  for c in cases {
    assert_eq(EditClash::of_event(c.1, "S", b3, c.2, "me"), c.3, msg=c.0)
  }
}

///|
test "entry_body: 衝突があれば expect を付け、無ければ今までの本文のまま" {
  let at = @core.CellRef::parse("B3").unwrap()
  let input = @view.parse_input("7", date_system=Date1900, today=None)
  // (名前, expect, 本文)
  let cases : Array[(String, @view.Entry?, String)] = [
    (
      "衝突なし",
      None,
      "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B3\",\"value\":7}],\"client\":\"me\",\"base\":4}",
    ),
    (
      "打ち始めが空",
      Some(Value(Empty)),
      "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B3\",\"value\":7,\"expect\":{\"value\":null}}],\"client\":\"me\",\"base\":4}",
    ),
    (
      "打ち始めが式",
      Some(Formula("A1+1")),
      "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B3\",\"value\":7,\"expect\":{\"formula\":\"A1+1\"}}],\"client\":\"me\",\"base\":4}",
    ),
  ]
  for c in cases {
    assert_eq(
      entry_body("S", at, input, "me", 4, c.1).to_json().stringify(),
      c.2,
      msg=c.0,
    )
  }
}

///|
test "clash_refused: 打ったセルが「ほかで変わった」で断られたときだけ、今の中身を返す" {
  let b3 = @core.CellRef::parse("B3").unwrap()
  let reply = (skipped : Json) => {
    let j : Json = { "version": 6, "written": [], "skipped": skipped }
    j
  }
  // (名前, 返事, 今の中身)
  let cases : Array[(String, Json, @view.Entry?)] = [
    (
      "断られた",
      reply([{ "at": "B3", "why": "changed", "now": { "value": "x" } }]),
      Some(Value(Text("x"))),
    ),
    ("書けた", reply([]), None),
    (
      "ほかのセル",
      reply([{ "at": "B4", "why": "changed", "now": { "value": "x" } }]),
      None,
    ),
    (
      "ほかの理由",
      reply([{ "at": "B3", "why": "merged", "now": { "value": "x" } }]),
      None,
    ),
  ]
  for c in cases {
    assert_eq(clash_refused(c.1, b3), c.2, msg=c.0)
  }
}

///|
test "EditClash: 断られた後は今の中身を expect にし、印の文が上書きの文に変わる" {
  let c = EditClash::{
    sheet: "S",
    at: @core.CellRef::parse("B3").unwrap(),
    author: Cli,
    expect: Value(Empty),
    now: Value(Text("x")),
  }
  assert_eq(
    c.text(),
    "打っている間にClaude が書き換えた（今は x）。確定すると、上書きせずに知らせる",
  )
  let r = c.refused(Value(Number(2.0)))
  assert_eq(r.expect, Value(Number(2.0)))
  assert_eq(r.now, Value(Number(2.0)))
  assert_eq(r.text(), "今は 2。もう一度確定すると上書きする")
}
