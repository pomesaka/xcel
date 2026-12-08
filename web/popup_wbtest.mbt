///|
fn popup_name(p : Popup) -> String {
  match p {
    Closed => "Closed"
    FilterLoading(c) => "FilterLoading(\{c})"
    LineMenu(_) => "LineMenu"
    FilterMenu(m) => "FilterMenu(\{m.col})"
  }
}

///|
test "Popup: ▼ の値は、その列を待っている間だけメニューを開き、右クリックのメニューの閉じは ▼ の状態を変えない" {
  let f : @core.AutoFilter = {
    range: @core.Range::parse("A1:C5").unwrap(),
    columns: [],
  }
  let menu = fn(col : Int32) -> FilterMenu {
    { sheet: "S", filter: f, col, choices: [], blank: None, }
  }
  let line = LineMenu({
    target: Cells({ r0: 0, c0: 0, r1: 0, c1: 0, }),
    at: (0, 0),
  })
  // (名前, 今, 届いた列, 開いた状態)
  let arrived : Array[(String, Popup, Int32, String?)] = [
    ("待っていた列", FilterLoading(1), 1, Some("FilterMenu(1)")),
    ("待つ間に別の ▼ を押した", FilterLoading(2), 1, None),
    ("待つ間に右クリックのメニューを開いた", line, 1, None),
    ("待つ間に閉じた", Closed, 1, None),
    ("もう開いている", FilterMenu(menu(1)), 1, None),
  ]
  for c in arrived {
    assert_eq(c.1.filter_arrived(c.2, menu(c.2)).map(popup_name), c.3, msg=c.0)
  }
  // (名前, 今, 閉じた後)
  let dismissed : Array[(String, Popup, String)] = [
    ("右クリックのメニュー", line, "Closed"),
    ("▼ のメニューは残す", FilterMenu(menu(1)), "FilterMenu(1)"),
    (
      "▼ の値を待っているのは残す",
      FilterLoading(1),
      "FilterLoading(1)",
    ),
    ("閉じている", Closed, "Closed"),
  ]
  for c in dismissed {
    assert_eq(popup_name(c.1.line_dismissed()), c.2, msg=c.0)
  }
}
