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
      { "sheet": "S", "range": "250:250" },
      { "sheet": "S", "range": "B2:C4" },
    ],
  }
  assert_eq(
    agent_rows(j).map(r => (r.place, r.what, r.at.map(a => a.to_a1()))),
    [
      ("S!A250", "1 → 2", Some("A250")),
      ("S!B2", "空 → =SUM(A1:A3)", Some("B2")),
      ("T!C3", "x → TRUE", Some("C3")),
      ("S!3〜5行目", "削除した", Some("A3")),
      ("S!B〜C列", "削除した", Some("B1")),
      ("S!250行目", "削除した", Some("A250")),
      ("S!B2:C4", "削除した", Some("B2")),
    ],
  )
}
