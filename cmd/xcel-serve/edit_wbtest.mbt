///|
test "change_event: 返事に書いた画面の client を足し、CLI は空にする" {
  // (client, 期待の data)
  let cases : Array[(String, Json)] = [
    ("c1", { "version": 3, "sheet": "S", "client": "c1", "agent_writes": 2 }),
    ("", { "version": 3, "sheet": "S", "client": "", "agent_writes": 2 }),
  ]
  for c in cases {
    let ev = change_event(
      "format",
      { "version": 3, "sheet": "S" },
      Writer::of_header(Some(c.0)),
      agent_writes=2,
    )
    assert_true(ev.has_prefix("event: format\ndata: "), msg=ev)
    assert_true(ev.has_suffix("\n\n"), msg=ev)
    let data = @json.parse(
      ev["event: format\ndata: ".length():ev.length() - 2].to_owned(),
    ) catch {
      _ => abort(ev)
    }
    assert_eq(data, c.1)
  }
}
