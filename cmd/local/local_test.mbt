///|
test "absolute_path" {
  let cases : Array[(String, String, String)] = [
    ("/w", "book.xlsx", "/w/book.xlsx"),
    ("/w", "./a/../book.xlsx", "/w/book.xlsx"),
    ("/w/x", "../book.xlsx", "/w/book.xlsx"),
    ("/w", "/abs//dir/./b.xlsx", "/abs/dir/b.xlsx"),
    ("/", "../../b.xlsx", "/b.xlsx"),
  ]
  for c in cases {
    assert_eq(@local.absolute_path(c.0, c.1), c.2, msg="\{c.0} \{c.1}")
  }
}
