///|
test "save_view: ファイル、待ち、版と保存した版の差で決める" {
  // (名前, ファイルがあるか, version, saved_version, 待っているか, 期待)
  let cases : Array[(String, Bool, Int32, Int32, Bool, SaveView)] = [
    ("--demo は書いても保存できない", false, 3, 0, false, NoFile),
    ("開いた直後", true, 0, 0, false, Saved),
    (
      "保存の後に書いた（人でもエージェントでも）",
      true,
      5,
      3,
      false,
      Unsaved,
    ),
    ("保存した版まで", true, 5, 5, false, Saved),
    ("返事を待っている", true, 5, 3, true, Saving),
    // 版の event より先に saved が届いても、保存済みにする（同じ版まで保存している）
    ("saved が先に届いた", true, 4, 5, false, Saved),
  ]
  for c in cases {
    assert_eq(save_view(c.1, c.2, c.3, c.4), c.5, msg=c.0)
  }
}

///|
test "save_button: 押せるのは保存していない変更があるときだけ" {
  assert_eq(
    [NoFile, Saving, Unsaved, Saved].map(v => {
      let (label, _, disabled, unsaved) = save_button(v)
      (label, disabled, unsaved)
    }),
    [
      ("保存", true, false),
      ("保存中…", true, true),
      ("保存", false, true),
      ("保存済み", true, false),
    ],
  )
}

///|
test "save_failure_text: サーバーの error を出し、届かない返事と読めない返事を分ける" {
  // (状態, 返事, 含む文字)
  let cases : Array[(Int32, Json, String)] = [
    (
      409,
      { "error": "読み取り専用なので保存できない" },
      "読み取り専用",
    ),
    (0, Json::null(), "返事が無い"),
    (502, Json::null(), "読めない返事を返した（502）"),
  ]
  for c in cases {
    let t = save_failure_text(c.0, c.1)
    assert_true(t.contains(c.2), msg=t)
  }
}
