///|
fn rule_json(s : String) -> Json? {
  Some(@json.parse(s)) catch {
    _ => abort("JSON でない: " + s)
  }
}

///|
/// 選択肢の（一覧に出す文字, 書く中身）。None は ▼ を出さない。
fn choice_pairs(r : CellRule?) -> Array[(String, @view.Input)]? {
  r.unwrap().choices.map(cs => cs.map(c => (c.text, c.entry)))
}

///|
fn typed(v : @core.Value) -> @view.Input {
  { entry: Value(v), num_fmt: None, }
}

///|
test "CellRule::of_json: 規則の無いセルは None" {
  assert_eq(CellRule::of_json(None, Date1900, today=None) is None, true)
  assert_eq(
    CellRule::of_json(Some(Json::null()), Date1900, today=None) is None,
    true,
  )
}

///|
test "CellRule::of_json: 並びの選択肢は打ったのと同じに読み、範囲の選択肢は値の型のまま書く" {
  let list = "{\"type\":\"list\",\"show_dropdown\":true,\"source\":\"\\\"1,2024/1/1,A\\\"\",\"choices\":[\"1\",\"2024/1/1\",\"A\"]}"
  let date = @view.parse_input("2024/1/1")
  assert_eq(
    choice_pairs(CellRule::of_json(rule_json(list), Date1900, today=None)),
    Some([
      ("1", typed(Number(1.0))),
      ("2024/1/1", date),
      ("A", typed(Text("A"))),
    ]),
  )
  // 1904 年基準では日付のシリアル値だけが変わる
  let pairs = choice_pairs(
    CellRule::of_json(rule_json(list), Date1904, today=None),
  ).unwrap()
  assert_eq(
    pairs[1].1,
    @view.parse_input("2024/1/1", date_system=Date1904, today=None),
  )
  let range = "{\"type\":\"list\",\"show_dropdown\":true,\"source\":\"L!$A$1:$A$4\",\"choices\":[\"1\",3,0.5,true]}"
  assert_eq(
    choice_pairs(CellRule::of_json(rule_json(range), Date1900, today=None)),
    Some([
      ("1", typed(Text("1"))),
      ("3", typed(Number(3.0))),
      ("0.5", typed(Number(0.5))),
      ("TRUE", typed(Bool(true))),
    ]),
  )
}

///|
test "CellRule::of_json: ▼ を出すのは、選択肢の規則で、出す設定で、展開できたときだけ" {
  let cases = [
    "{\"type\":\"list\",\"show_dropdown\":false,\"source\":\"\\\"a\\\"\",\"choices\":[\"a\"]}",
    "{\"type\":\"list\",\"show_dropdown\":true,\"source\":\"X!A1:A2\",\"choices_error\":\"シートが無い\"}",
    "{\"type\":\"whole\",\"show_dropdown\":true}",
  ]
  for c in cases {
    let r = CellRule::of_json(rule_json(c), Date1900, today=None)
    assert_eq(r is Some({ choices: None, }), true, msg=c)
  }
}

///|
test "Refusal::of_rule: error_style ごとのボタンと答え、規則の題と文、無い欄は既定" {
  let default_text = "このセルの入力規則に合わない値。規則に合う値を打ち直す。"
  let list_text = "このセルの選択肢に無い値。▼ の一覧から選ぶか、選択肢の値を打ち直す。"
  let cases : Array[(String, String, String, Array[(String, RefusalAnswer)])] = [
    (
      "{\"error_style\":\"stop\",\"error\":{\"title\":\"状態\",\"text\":\"一覧から選ぶ\"}}",
      "状態",
      "一覧から選ぶ",
      [("再試行", Retry), ("キャンセル", Discard)],
    ),
    (
      "{\"error_style\":\"warning\",\"error\":{\"title\":\"\",\"text\":\"日付を入れる\"}}",
      "入力規則",
      "日付を入れる\n続けますか？",
      [
        ("はい", KeepInput),
        ("いいえ", Retry),
        ("キャンセル", Discard),
      ],
    ),
    (
      "{\"error_style\":\"information\"}",
      "入力規則",
      default_text,
      [("OK", KeepInput), ("キャンセル", Discard)],
    ),
    (
      "{\"type\":\"list\",\"error_style\":\"stop\"}",
      "入力規則",
      list_text,
      [("再試行", Retry), ("キャンセル", Discard)],
    ),
    (
      "{\"error_style\":\"stop\",\"error\":{\"title\":\"題だけ\",\"text\":\"\"}}",
      "題だけ",
      default_text,
      [("再試行", Retry), ("キャンセル", Discard)],
    ),
  ]
  for c in cases {
    let (rule, title, text, buttons) = c
    let r = Refusal::of_rule(rule_json(rule).unwrap())
    assert_eq((r.title, r.text, r.buttons), (title, text, buttons), msg=rule)
  }
}

///|
test "Checked::of_reply: 合えば書く、合わなければ聞く、確かめられなければ書いて帯に出す" {
  let kind = (status : Int32, body : String) => {
    match Checked::of_reply(status, body) {
      Accepted => "accepted"
      Refused(r) => "refused " + r.title
      Unchecked(note) => "unchecked " + note
    }
  }
  let cases : Array[(Int32, String, String)] = [
    (200, "{\"ok\":true}", "accepted"),
    (
      200, "{\"ok\":false,\"rule\":{\"error_style\":\"stop\"}}", "refused 入力規則",
    ),
    (
      200, "{\"ok\":null,\"error\":\"評価できない\"}", "unchecked 入力規則を確かめられなかった: 評価できない",
    ),
    (
      200, "{}", "unchecked 入力規則を確かめられなかった: （200）",
    ),
    (
      404, "{\"error\":\"シートが無い\"}", "unchecked 入力規則を確かめられなかった: シートが無い",
    ),
    (
      500, "壊れた", "unchecked 入力規則を確かめられなかった: （500）",
    ),
  ]
  for c in cases {
    assert_eq(kind(c.0, c.1), c.2, msg=c.1)
  }
}

///|
test "Typed::cell: 開いているシートのセルは番地だけ、別のシートのセルはシートの名前も付ける" {
  let typed : Typed = {
    sheet: "V",
    at: @core.CellRef::parse("B3").unwrap(),
    text: "無い",
  }
  // (行, 開いているシート, 書き方)
  let cases : Array[(String, String?, String)] = [
    ("開いているシートのセル", Some("V"), "B3"),
    ("別のシートへ移った", Some("L"), "シート V の B3"),
    ("シートを開いていない", None, "シート V の B3"),
  ]
  for c in cases {
    assert_eq(typed.cell(c.1), c.2, msg=c.0)
  }
}

///|
test "断りの dialog と知らせの文: どのセルに何を打ったかを頭に置き、知らせは打ち直す所を言う" {
  let typed : Typed = {
    sheet: "V",
    at: @core.CellRef::parse("C3").unwrap(),
    text: "zz",
  }
  let r : Refusal = {
    title: "状態",
    text: "一覧から選ぶ",
    buttons: [],
  }
  assert_eq(
    r.about(typed, Some("V")).text,
    "C3 に打った「zz」\n一覧から選ぶ",
  )
  assert_eq(
    unreturned_text(typed, Some("L")),
    "シート V の C3 に打った「zz」は規則に合わないので書いていない。シート V の C3 を選んで打ち直す",
  )
}
