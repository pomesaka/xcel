///|
test "Checks::is_last: 確かめの返事を待つ間に同じセルへ書き直したら、前の確定の返事では書かない" {
  let b3 = @core.CellRef::parse("B3").unwrap()
  let b4 = @core.CellRef::parse("B4").unwrap()
  // (行, 確定の並び, 照らす確定の位置, セル, 最後か)
  let cases : Array[
    (String, Array[(String, @core.CellRef)], Int32, @core.CellRef, Bool),
  ] = [
    ("1 つだけ", [("S", b3)], 0, b3, true),
    (
      "次のセルへの確定は、前のセルを古くしない",
      [("S", b3), ("S", b4)],
      0,
      b3,
      true,
    ),
    (
      "同じセルへ書き直すと、前の確定は古い",
      [("S", b3), ("S", b3)],
      0,
      b3,
      false,
    ),
    (
      "書き直した後の確定は最後",
      [("S", b3), ("S", b3)],
      1,
      b3,
      true,
    ),
    (
      "別のシートの同じ番地は別のセル",
      [("S", b3), ("T", b3)],
      0,
      b3,
      true,
    ),
  ]
  for c in cases {
    let checks = Checks::new()
    let paid = c.1.map(x => checks.committed(x.0, x.1))
    let (sheet, _) = c.1[c.2]
    assert_eq(checks.is_last(sheet, c.3, paid[c.2]), c.4, msg=c.0)
  }
}

///|
test "Checks::asked と answered: 断りの dialog は 1 つずつ、届いた順に開く" {
  let checks = Checks::new()
  let r = fn(title : String) -> Refusal {
    { title, text: "", buttons: [("OK", KeepInput)], }
  }
  let t : Typed = { sheet: "S", at: { row: 0, col: 0, }, text: "x", }
  let titles = []
  assert_true(
    checks.asked(r("1"), t, _ => ()),
    msg="開いていなければすぐ開く",
  )
  assert_false(
    checks.asked(r("2"), t, _ => ()),
    msg="開いている間は積む",
  )
  assert_false(
    checks.asked(r("3"), t, _ => ()),
    msg="開いている間は積む",
  )
  while checks.answered() is Some((next, _, _)) {
    titles.push(next.title)
  }
  assert_eq(titles, ["2", "3"])
  assert_true(
    checks.asked(r("4"), t, _ => ()),
    msg="全部答えた後は、またすぐ開く",
  )
}
