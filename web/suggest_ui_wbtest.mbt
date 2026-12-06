///|
test "hint_parts: n 番目の引数を太くし、... を越えたら ... の前、... が無く越えたら太くしない" {
  let sum = ["number1", "[number2]", "..."]
  let bold = (parts : Array[(String, Bool)]) => {
    parts.filter(p => p.1).map(p => p.0)
  }
  let cases : Array[(String, Array[String], Int32, Array[String])] = [
    ("SUM", sum, 0, ["number1"]),
    ("SUM", sum, 1, ["[number2]"]),
    ("SUM", sum, 5, ["[number2]"]),
    ("ROUND", ["number", "num_digits"], 2, []),
    ("TODAY", [], 0, []),
  ]
  for c in cases {
    assert_eq(bold(hint_parts(c.0, c.1, c.2)), c.3, msg="\{c.0} \{c.2}")
  }
  assert_eq(
    hint_parts("ROUND", ["number", "num_digits"], 1).map(p => p.0).join(""),
    "ROUND(number, num_digits)",
  )
  assert_eq(hint_parts("TODAY", [], 0).map(p => p.0).join(""), "TODAY()")
}

///|
test "suggest_json: 選んだ候補が入るように 8 件ずつ見せ、候補もヒントも無ければ null" {
  let names = Array::makei(12, i => "F\{i}")
  let first = (active : Int32) => {
    let s : Suggest = { start: 1, names, active, }
    match suggest_json(Some(s), []) {
      Object(o) => o.get("first")
      _ => None
    }
  }
  assert_eq(first(0), Some(Json::number(0.0)))
  assert_eq(first(7), Some(Json::number(0.0)))
  assert_eq(first(8), Some(Json::number(1.0)))
  assert_eq(first(11), Some(Json::number(4.0)))
  // 9 件目（8 番）を選ぶと、F1 から F8 の 8 件を見せ、F8 だけを選んだ形で出す
  let s : Suggest = { start: 1, names, active: 8, }
  assert_eq(suggest_json(Some(s), []), {
    "items": Json::array(
      Array::makei(8, k => {
        let j : Json = {
          "name": Json::string("F\{k + 1}"),
          "active": Json::boolean(k == 7),
        }
        j
      }),
    ),
    "first": 1,
    "hint": [],
  })
  assert_eq(suggest_json(None, []), Json::null())
  assert_true(suggest_json(None, [("SUM(", false)]) is Object(_))
}

///|
test "next_suggest: Esc の後は出さず、同じ一覧なら選んだ番号を残し、違えば先頭" {
  let prev : Suggest = { start: 1, names: ["ROUND", "ROW"], active: 1, }
  // (名前, 前, hidden, 今の候補, 期待)
  let cases : Array[(String, Suggest?, Bool, (Int32, Array[String])?, Suggest?)] = [
    (
      "同じ一覧なら選んだ番号を残す",
      Some(prev),
      false,
      Some((1, ["ROUND", "ROW"])),
      Some({ start: 1, names: ["ROUND", "ROW"], active: 1, }),
    ),
    (
      "一覧が変われば先頭",
      Some(prev),
      false,
      Some((1, ["ROUND"])),
      Some({ start: 1, names: ["ROUND"], active: 0, }),
    ),
    (
      "前が無ければ先頭",
      None,
      false,
      Some((4, ["SUM"])),
      Some({ start: 4, names: ["SUM"], active: 0, }),
    ),
    (
      "Esc の後は出さない",
      Some(prev),
      true,
      Some((1, ["ROUND", "ROW"])),
      None,
    ),
    ("候補が無ければ出さない", Some(prev), false, None, None),
  ]
  for c in cases {
    assert_eq(next_suggest(c.1, c.2, c.3), c.4, msg=c.0)
  }
}

///|
test "Suggest::step: ↑↓ で動き、端を越えたら反対の端へ回る" {
  let s = (active : Int32) => {
    let x : Suggest = { start: 1, names: ["A", "B", "C"], active, }
    x
  }
  // (選んでいる番号, 向き, 期待)
  let cases : Array[(Int32, Int32, Int32)] = [
    (0, 1, 1),
    (2, 1, 0),
    (1, -1, 0),
    (0, -1, 2),
  ]
  for c in cases {
    assert_eq(s(c.0).step(c.1).active, c.2, msg="\{c.0} \{c.1}")
  }
}

///|
test "replace_word: 打っている語を名前と ( に置き換え、caret を ( の後ろにする" {
  // (式, 語の始まり, caret, 名前, 期待)
  let cases : Array[(String, Int32, Int32, String, (String, Int32))] = [
    ("=vlo", 1, 4, "VLOOKUP", ("=VLOOKUP(", 9)),
    ("=1+xl", 3, 5, "XLOOKUP", ("=1+XLOOKUP(", 11)),
    // caret の後ろの文字は残す
    ("=vlo+A1", 1, 4, "VLOOKUP", ("=VLOOKUP(+A1", 9)),
  ]
  for c in cases {
    assert_eq(replace_word(c.0, c.1, c.2, c.3), c.4, msg=c.0)
  }
}
