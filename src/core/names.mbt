///|
/// Excel の名前（シート、表、定義された名前、表の列、LET と LAMBDA の名前）を比べる鍵。名前は大文字と小文字を区別しない。
/// 名前を比べるのは、この鍵と same_name だけにする（scripts/lint.sh の rule_names が、ほかの .to_lower() を止める）。
/// 約束: 1 文字を 1 文字に写し、ASCII の英字は小文字にする。式や文の中から名前を探す所（鍵にした文字の長さで切る、
/// 'a' から 'z' で名前の続きを見る）と、鍵を小文字の固定の語（"sheet" の接頭辞など）と比べる所がこれに頼る。畳み方を変えても
/// この約束は守る（names_test が止める）。
/// FIXME: 今は ASCII の A から Z だけを小文字にする（MoonBit 1.0.0-rc1 の String::to_lower）。Ä と ä、全角の Ａ と ａ は別の
/// 名前になる。Excel はこれらも同じ名前とみなすかもしれないが、確かめていない
pub fn name_key(name : String) -> String {
  name.to_lower()
}

///|
/// 名前が同じか（大文字と小文字を区別しない）。多くは同じ綴りで来るので、鍵を作る前に比べる。
pub fn same_name(a : String, b : String) -> Bool {
  a == b || name_key(a) == name_key(b)
}
