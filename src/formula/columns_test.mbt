///|
test "column_rewrite: 列の表を指す構造化参照の列の名前を変え、ほかは綴りのまま返す" {
  // (式, 場所, 新しい名前（None は列を消す）, 期待)。表は Sales、変える列は a
  let cases : Array[(String, String, String?, String?)] = [
    ("SUM(Sales[a])", "outside", Some("Qty"), Some("SUM(Sales[Qty])")),
    // 表の名前と列の名前は大文字と小文字を区別しない
    ("SUM(sales[A])", "outside", Some("Qty"), Some("SUM(sales[Qty])")),
    // #This Row と列の範囲の端
    (
      "Sales[[#This Row],[a]]*2",
      "outside",
      Some("Qty"),
      Some("Sales[[#This Row],[Qty]]*2"),
    ),
    (
      "SUM(Sales[[a]:[c]])",
      "outside",
      Some("Qty"),
      Some("SUM(Sales[[Qty]:[c]])"),
    ),
    // 名指していない列、ほかの表、表の名前だけの式は綴りのまま（空白も残す）
    ("SUM( Sales[b] )", "outside", Some("Qty"), Some("SUM( Sales[b] )")),
    ("SUM(Other[a])", "inside", Some("Qty"), Some("SUM(Other[a])")),
    ("SUM(Sales)", "outside", None, Some("SUM(Sales)")),
    // 名前を省いた参照: 表の中なら書き換え、外なら綴りのまま、場所で決められなければ断る
    ("[@a]*2", "inside", Some("Qty"), Some("[[#This Row],[Qty]]*2")),
    ("SUM([a])", "outside", Some("Qty"), Some("SUM([a])")),
    ("SUM([a])", "unplaced", Some("Qty"), None),
    ("SUM([b])", "unplaced", Some("Qty"), Some("SUM([b])")),
    ("SUM(Sales[a])", "unplaced", Some("Qty"), Some("SUM(Sales[Qty])")),
    // 列を消すなら、名指す式は断る。範囲の間の列は名指していない
    ("SUM(Sales[a])", "outside", None, None),
    ("SUM(Sales[[b]:[a]])", "outside", None, None),
    ("[@a]", "inside", None, None),
    ("[@a]", "outside", None, Some("[@a]")),
    ("SUM(Sales[b])", "outside", None, Some("SUM(Sales[b])")),
    // 定義された名前の、括弧の無い和
    ("Sales[a],Sales[b]", "unplaced", Some("Qty"), Some("Sales[Qty],Sales[b]")),
    // 読めない式
    ("SUM(", "outside", Some("Qty"), None),
  ]
  for c in cases {
    let rw = @formula.column_rewrite("Sales", "a", c.2)
    let f = match c.1 {
      "inside" => rw.inside
      "outside" => rw.outside
      _ => rw.unplaced
    }
    assert_eq(
      f(c.0, "Sheet1", 0, 0),
      c.3,
      msg="\{c.0} \{c.1} \{c.2.unwrap_or("(削除)")}",
    )
  }
}
