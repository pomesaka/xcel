///|
test "parse_move_body は moved を読み、to_json と往復する。数でない moved は断る" {
  // (moved の JSON, 読んだ moved か、断るなら None)
  let cases : Array[(Json?, Result[Int32?, Unit])] = [
    (None, Ok(None)),
    (Some(Json::null()), Ok(None)),
    (Some(Json::number(4.0)), Ok(Some(4))),
    (Some(Json::string("4")), Err(())),
    (Some(Json::number(-1.0)), Err(())),
    (Some(Json::number(1.5)), Err(())),
  ]
  for c in cases {
    let o : Map[String, Json] = Map([])
    o["sheet"] = Json::string("S")
    o["from"] = Json::string("A1:B2")
    o["to"] = Json::string("D1")
    if c.0 is Some(m) {
      o["moved"] = m
    }
    let label = Json::object(o).stringify()
    match (@view.parse_move_body(Json::object(o)), c.1) {
      (Ok(b), Ok(want)) => {
        assert_eq(b.moved, want, msg=label)
        assert_eq(@view.parse_move_body(b.to_json()), Ok(b), msg=label)
      }
      (Err(_), Err(_)) => ()
      _ => fail("食い違う: " + label)
    }
  }
}
