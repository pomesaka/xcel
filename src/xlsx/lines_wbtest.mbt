///|
test "mentions_sheet は式の参照の形でシートを指すかを見る" {
  // (XML の文字, シートの名前, 指すか)
  let cases : Array[(String, String, Bool)] = [
    ("S!A1", "S", true),
    ("s!A1", "S", true),
    ("Sx!A1", "S", false),
    ("xS!A1", "S", false),
    ("SUM(S!A1)", "S", true),
    ("'S'!A1", "S", true),
    ("&apos;O&apos;&apos;Brien&apos;!A1", "O'Brien", true),
    ("'Sheet 1'!A1", "Sheet 1", true),
    ("一覧表!A1", "表", false),
    ("<sheet name=\"S\"/>", "S", false),
  ]
  for c in cases {
    assert_eq(mentions_sheet(c.0, c.1), c.2, msg=c.0)
  }
}
