///|
/// base の無い書き込みとして確かめた証。
fn fresh(v : @version.Version) -> @version.Fresh {
  v.admit(None, same_layout=_ => true).unwrap()
}

///|
test "bump は版を 1 つずつ上げ、上げた後の版を証に持つ。保存は保存を始めたときの版（後で上げた版でない）を持つ" {
  let v = @version.Version::new()
  assert_eq(v.next(), 1)
  assert_eq(v.bump(fresh(v)).version, 1)
  assert_eq(v.bump(fresh(v)).version, 2)
  assert_eq(v.now, 2)
  let saving = v.saving()
  v.bump(fresh(v)) |> ignore
  v.saved_at(saving)
  assert_eq(v.saved, 2)
}

///|
test "bump_if は changed のときだけ版を上げる" {
  let v = @version.Version::new()
  assert_true(v.bump_if(fresh(v), false) is None)
  assert_eq(v.now, 0)
  assert_true(v.bump_if(fresh(v), true) is Some({ version: 1, }))
  assert_eq(v.now, 1)
}

///|
test "admit: base が無いか、今の版以下で番地の並びが同じなら受け、新しすぎれば TooNew、並びが違えば Shifted" {
  let v = @version.Version::new()
  v.bump(fresh(v)) |> ignore
  v.bump(fresh(v)) |> ignore
  let cases : Array[(String, Int32?, Bool, Result[Int32, @version.StaleBase])] = [
    ("base 無し", None, false, Ok(2)),
    ("今の版", Some(2), true, Ok(2)),
    ("前の版で並びが同じ", Some(1), true, Ok(2)),
    ("今の版より新しい", Some(3), true, Err(TooNew(base=3, now=2))),
    ("前の版で並びが違う", Some(1), false, Err(Shifted(base=1))),
  ]
  for c in cases {
    let got = v.admit(c.1, same_layout=_ => c.2).map(f => f.at)
    assert_eq(got, c.3, msg=c.0)
  }
}

///|
test "panic bump は、確かめた後にほかの書き込みが版を上げた証では上げない" {
  let v = @version.Version::new()
  let stale = fresh(v)
  v.bump(fresh(v)) |> ignore
  v.bump(stale) |> ignore
}
