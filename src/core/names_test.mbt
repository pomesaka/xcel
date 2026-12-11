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

///|
test "sheet_after: 名前の変更は新しい名前、削除は Gone、ほかの編集は元の名前" {
  // (名前, シート, 編集, 期待)
  let cases : Array[(String, String, @core.SheetEdit, @core.SheetFate)] = [
    ("名前の変更", "S", Rename(from="S", to="T"), Named("T")),
    (
      "大文字と小文字の違う名前の変更",
      "s",
      Rename(from="S", to="T"),
      Named("T"),
    ),
    (
      "ほかのシートの名前の変更",
      "U",
      Rename(from="S", to="T"),
      Named("U"),
    ),
    (
      "大文字と小文字だけを変える名前の変更",
      "S",
      Rename(from="S", to="s"),
      Named("s"),
    ),
    ("削除", "s", Delete(name="S"), Gone),
    ("ほかのシートの削除", "U", Delete(name="S"), Named("U")),
    ("足す", "S", Add(name="T"), Named("S")),
  ]
  for c in cases {
    assert_eq(@core.sheet_after(c.1, c.2), c.3, msg=c.0)
  }
}

///|
test "find_name: same_name で同じ名前の最初の位置" {
  let names = ["Sheet1", "売上", "sheet2"]
  // (名前, 探す名前, 期待)
  let cases : Array[(String, String, Int32?)] = [
    ("同じ綴り", "売上", Some(1)),
    ("大文字と小文字の違う綴り", "SHEET2", Some(2)),
    ("無い", "Sheet3", None),
  ]
  for c in cases {
    assert_eq(@core.find_name(names, c.1), c.2, msg=c.0)
  }
}
