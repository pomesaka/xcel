///|
test "set: 打った式はこぼれ、こぼれたセルへの書き込みは断らず、元に戻すとこぼし直す" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"E1\",\"formula\":\"SEQUENCE(3)\"}]}",
  )
  assert_eq(status, 200)
  // 返事の cells に、こぼれたセルが入る
  let cells = get(reply, "cells").stringify()
  assert_true(cells.contains("\"E3\""), msg=cells)
  // (セル, 表示) こぼれた範囲のセルに書くと、持ち主が #SPILL!。空にしたセルも返事に入る
  let (status, reply, _) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"E2\",\"value\":7}]}",
    writer=c1,
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "skipped").stringify(), "[]")
  for c in [("E1", "#SPILL!"), ("E2", "7"), ("E3", "")] {
    assert_eq(shown(s, "Zeta", c.0), c.1, msg=c.0)
  }
  let cells = get(reply, "cells").stringify()
  assert_true(cells.contains("\"E3\""), msg=cells)
  // 書く前の中身は、こぼした値でなく空
  let written = get(reply, "written").stringify()
  assert_true(written.contains("\"before\":{\"value\":null}"), msg=written)
  // 元に戻すと、空を書き戻すので、持ち主がこぼし直す
  send(s, e, revert_body(reply), writer=c1) |> ignore
  for c in [("E1", "1"), ("E2", "2"), ("E3", "3")] {
    assert_eq(shown(s, "Zeta", c.0), c.1, msg=c.0)
  }
  // 元に戻したセルは、人の変更の一覧に出ない
  assert_eq(change_list(s, e), "")
}
