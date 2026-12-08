///|
test "RowsLayout::fits: 最後の番地のずれる編集より後か、same にある版の並びは今と同じ" {
  let l : @view.RowsLayout = { version: 5, same: [5, 2], }
  // (名前, 版, 同じか)
  let cases : Array[(String, Int32, Bool)] = [
    ("same にある前の版", 2, true),
    ("same に無い前の版", 3, false),
    ("今の版", 5, true),
    ("後の版", 6, true),
  ]
  for c in cases {
    assert_eq(l.fits(c.1), c.2, msg=c.0)
  }
  assert_true(@view.RowsLayout::start().fits(0))
}

///|
test "put_same と read_event: same_rows の欄を往復し、欄が無ければ版だけを読む" {
  let l : @view.RowsLayout = { version: 5, same: [5, 2], }
  let o : Map[String, Json] = { "version": 5 }
  l.put_same(o)
  assert_eq(
    @view.RowsLayout::read_event(Json::object(o)),
    Some((5, Some([5, 2]))),
  )
  assert_eq(@view.RowsLayout::read_event({ "version": 5 }), Some((5, None)))
  assert_eq(@view.RowsLayout::read_event({ "same_rows": [1] }), None)
}
