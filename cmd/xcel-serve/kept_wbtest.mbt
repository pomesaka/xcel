///|
/// 種類 kind の控えの版。古いものから。
fn Edits::kept_versions(self : Edits, kind : KeptKind) -> Array[Int32] {
  self.kept.filter(k => k.part.kind() == kind).map(k => k.version)
}

///|
test "控えの上限は種類ごとに数え、超えたらその種類の一番古いものだけを捨てる" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  // 移動は、移動の控えと記録の控えを版 1 に積む
  let (status, reply, _) = send_move(
    s,
    e,
    cs,
    { "sheet": "Zeta", "from": "E1", "to": "F1" },
    writer=Human(client="web"),
  )
  assert_eq(status, 200, msg=reply.stringify())
  let none : RecordSnapshot = { areas: [], cells: [], }
  for v in 2..<(KEPT_FOR_UNDO + 3) {
    e.keep(v, Records(none))
  }
  let records = e.kept_versions(KeptRecords)
  assert_eq(records.length(), KEPT_FOR_UNDO)
  assert_eq(records[0], 3)
  // ほかの種類の控えは、記録の控えが増えても捨てない
  assert_eq(e.kept_versions(KeptMove), [1])
}

///|
test "forget は、その版のその種類の控えだけを捨てる" {
  let s = write_state()
  let e = Edits::new()
  // 人の移動は、移動の控えと記録の控えを同じ版 1 に積む
  let (status, reply, _) = send_move(
    s,
    e,
    @comment.Comments::new(),
    { "sheet": "Zeta", "from": "E1", "to": "F1" },
    writer=Human(client="web"),
  )
  assert_eq(status, 200, msg=reply.stringify())
  // 別の版の同じ種類の控え
  e.keep(2, Moved(e.kept_move(1).unwrap()))
  e.forget(1, KeptMove)
  assert_eq(e.kept_versions(KeptMove), [2])
  assert_eq(e.kept_versions(KeptRecords), [1])
}
