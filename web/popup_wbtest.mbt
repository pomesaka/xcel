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
test "Popup: ▼ の値は、その押しを待っている間だけメニューを開くか閉じ、右クリックのメニューの閉じは ▼ の状態を変えない" {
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
  // (名前, 今, 届いた押しの番号, 開いた状態)
  let arrived : Array[(String, Popup, Int32, String?)] = [
    ("待っていた押し", FilterLoading(1), 1, Some("FilterMenu(1)")),
    (
      "待つ間に ▼ を押し直した（同じ列でも）",
      FilterLoading(2),
      1,
      None,
    ),
    ("待つ間に右クリックのメニューを開いた", line, 1, None),
    ("待つ間に閉じた", Closed, 1, None),
    ("もう開いている", FilterMenu(menu(1)), 1, None),
  ]
  for c in arrived {
    assert_eq(c.1.filter_arrived(c.2, menu(c.2)).map(popup_name), c.3, msg=c.0)
  }
  // (名前, 今, 読めなかった押しの番号, 次)
  let failed : Array[(String, Popup, Int32, String)] = [
    ("待っていた押し", FilterLoading(1), 1, "Closed"),
    (
      "待つ間に ▼ を押し直した（同じ列でも）",
      FilterLoading(2),
      1,
      "FilterLoading(2)",
    ),
    (
      "待つ間に右クリックのメニューを開いた", line, 1, "LineMenu",
    ),
    ("閉じている", Closed, 1, "Closed"),
  ]
  for c in failed {
    assert_eq(popup_name(c.1.filter_failed(c.2)), c.3, msg=c.0)
  }
  // (名前, 今, 押した後の状態。開いていなければ None)
  let picked : Array[(String, Popup, String?)] = [
    ("右クリックのメニュー", line, Some("Closed")),
    ("▼ のメニュー", FilterMenu(menu(1)), None),
    ("▼ の値を待っている", FilterLoading(1), None),
    ("閉じている", Closed, None),
  ]
  for c in picked {
    assert_eq(c.1.line_picked().map(x => popup_name(x.1)), c.2, msg=c.0)
  }
  // (名前, 今, 格子を押した後)
  let pressed : Array[(String, Popup, String)] = [
    ("▼ の値を待っていたらやめる", FilterLoading(1), "Closed"),
    (
      "右クリックのメニューは DOM の閉じの知らせに任せる",
      line, "LineMenu",
    ),
    (
      "▼ のメニューは cancel に任せる",
      FilterMenu(menu(1)),
      "FilterMenu(1)",
    ),
    ("閉じている", Closed, "Closed"),
  ]
  for c in pressed {
    assert_eq(popup_name(c.1.grid_pressed()), c.2, msg=c.0)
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
