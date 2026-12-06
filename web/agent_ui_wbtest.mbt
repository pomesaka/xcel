///|
test "agent_rows: セルの変更を「前 → 後」で、消した帯を「削除した」で並べ、移る先を左上にする" {
  let j : Json = {
    "changes": [
      {
        "sheet": "S",
        "at": "A250",
        "before": { "value": 1 },
        "after": { "value": 2 },
      },
      {
        "sheet": "S",
        "at": "B2",
        "before": { "value": Json::null() },
        "after": { "formula": "SUM(A1:A3)" },
      },
      {
        "sheet": "T",
        "at": "C3",
        "before": { "value": "x" },
        "after": { "value": true },
      },
    ],
    "removed": [
      { "sheet": "S", "range": "3:5" },
      { "sheet": "S", "range": "B:C" },
      { "sheet": "S", "range": "B2:C4" },
    ],
  }
  assert_eq(
    agent_rows(j).map(r => (r.place, r.what, r.at.map(a => a.to_a1()))),
    [
      ("S!A250", "1 → 2", Some("A250")),
      ("S!B2", "空 → =SUM(A1:A3)", Some("B2")),
      ("T!C3", "x → TRUE", Some("C3")),
      ("S!3:5", "削除した", Some("A3")),
      ("S!B:C", "削除した", Some("B1")),
      ("S!B2:C4", "削除した", Some("B2")),
    ],
  )
}

///|
test "scroll_to_center: 固定した行の後ろの真ん中に置き、上の端より前には戻さない" {
  let rows = Axis::new(Array::make(1000, 20.0))
  // (固定した行の数, 行の番号, 見える高さ, 今のスクロール, 期待)
  let cases : Array[(Int32, Int32, Double, Double, Double)] = [
    (0, 100, 200.0, 0.0, 2000.0 - 90.0),
    (0, 2, 200.0, 50.0, 0.0),
    (2, 100, 240.0, 0.0, 2000.0 - 40.0 - 90.0),
    (2, 1, 240.0, 70.0, 70.0),
  ]
  for c in cases {
    assert_eq(
      scroll_to_center(rows, c.0, c.1, c.2, c.3),
      c.4,
      msg=c.1.to_string(),
    )
  }
}
