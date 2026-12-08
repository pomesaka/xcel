///|
test "bump は版を 1 つずつ上げ、上げた後の版を証に持つ。保存は保存を始めたときの版を持つ" {
  let v = @version.Version::new()
  assert_eq(v.next(), 1)
  assert_eq(v.bump().version, 1)
  assert_eq(v.bump().version, 2)
  assert_eq(v.now, 2)
  v.saved_at(1)
  assert_eq(v.saved, 1)
}

///|
test "bump_if は changed のときだけ版を上げる" {
  let v = @version.Version::new()
  assert_true(v.bump_if(false) is None)
  assert_eq(v.now, 0)
  assert_true(v.bump_if(true) is Some({ version: 1, }))
  assert_eq(v.now, 1)
}
