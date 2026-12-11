///|
test "name_key と same_name: ASCII の大文字と小文字だけを畳む" {
  // (名前, a, b, 同じ名前か)
  let cases : Array[(String, String, String, Bool)] = [
    ("同じ綴り", "Sheet1", "Sheet1", true),
    ("ASCII の大文字と小文字", "Sheet1", "sHEET1", true),
    ("違う名前", "Sheet1", "Sheet2", false),
    // Excel が ASCII の外をどう畳むかは確かめていない（names.mbt の FIXME）。今は畳まない
    ("アクセント付きの文字は畳まない", "Ä", "ä", false),
    ("全角の英字は畳まない", "Ａ", "ａ", false),
    ("全角と半角は別", "Ａ", "A", false),
  ]
  for c in cases {
    assert_eq(@core.same_name(c.1, c.2), c.3, msg=c.0)
    assert_eq(@core.name_key(c.1) == @core.name_key(c.2), c.3, msg=c.0)
  }
}

///|
test "name_key: 1 文字を 1 文字に写し、ASCII の英字は小文字にする（文の中から名前を探す所が頼る）" {
  let cases = ["Sheet1", "売上 Q1", "Ä_ａ'B", ""]
  for c in cases {
    let k = @core.name_key(c)
    assert_eq(k.length(), c.length(), msg=c)
    assert_false(k.iter().any(ch => ch >= 'A' && ch <= 'Z'), msg=c)
  }
}
