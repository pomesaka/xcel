///|
test "time_locale_name: LC_ALL、LC_TIME、LANG の順に、空でない最初の値" {
  // (LC_ALL, LC_TIME, LANG, 期待)
  let cases : Array[(String?, String?, String?, String)] = [
    (None, None, None, ""),
    (None, None, Some("ja_JP.UTF-8"), "ja_JP.UTF-8"),
    (None, Some("C"), Some("ja_JP.UTF-8"), "C"),
    (Some("en_US.UTF-8"), Some("C"), Some("ja_JP.UTF-8"), "en_US.UTF-8"),
    (Some(""), Some(""), Some("ja"), "ja"),
    (Some(""), None, Some(""), ""),
  ]
  for i, c in cases {
    let get = fn(name : String) -> String? {
      match name {
        "LC_ALL" => c.0
        "LC_TIME" => c.1
        "LANG" => c.2
        _ => None
      }
    }
    assert_eq(time_locale_name(get), c.3, msg="#\{i}")
  }
}
