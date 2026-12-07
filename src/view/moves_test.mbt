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

///|
test "parse_move_body の restore: シートごとに POST /api/set の cells と同じ検査を通し、本文の並びのまま読む" {
  // (restore の JSON, 読んだ (シート, 番地) の並びか、断るときの文)
  let cases : Array[(String, Result[String, String])] = [
    (
      "[{\"sheet\":\"S\",\"at\":\"A1\",\"value\":1},{\"sheet\":\"T\",\"at\":\"A1\",\"value\":2},{\"sheet\":\"S\",\"at\":\"B1\",\"value\":3}]",
      Ok("S!A1 T!A1 S!B1"),
    ),
    (
      "[{\"sheet\":\"S\",\"at\":\"A1\",\"value\":1},{\"sheet\":\"S\",\"at\":\"A1\",\"value\":2}]",
      Err(
        "restore（シート S）: A1: 同じセルを cells に 2 回書かない",
      ),
    ),
    // シートの名前は、サーバーが探すのと同じく大文字と小文字を区別せずにまとめる。誤りの文は最初の綴りと読んだ番地で返す
    (
      "[{\"sheet\":\"S\",\"at\":\"h6\",\"value\":1},{\"sheet\":\"s\",\"at\":\"H6\",\"value\":2}]",
      Err(
        "restore（シート S）: H6: 同じセルを cells に 2 回書かない",
      ),
    ),
    (
      "[{\"sheet\":\"S\",\"at\":\"A1\",\"value\":1},{\"sheet\":\"s\",\"at\":\"B1\",\"value\":2}]",
      Ok("S!A1 s!B1"),
    ),
    // 式の先頭の = は 1 つまで（POST /api/set と同じ）
    (
      "[{\"sheet\":\"S\",\"at\":\"A1\",\"formula\":\"==B1\"}]",
      Err(
        "restore（シート S）: A1: 式の先頭の = は 1 つまで: ==B1",
      ),
    ),
    (
      "[{\"at\":\"A1\",\"value\":1}]",
      Err(
        "restore の項目は {\"sheet\": …, \"at\": …, \"value\" か \"formula\": …}",
      ),
    ),
    ("{}", Err("restore は配列で書く")),
  ]
  for c in cases {
    let body = "{\"sheet\":\"S\",\"from\":\"A1\",\"to\":\"D1\",\"restore\":\{c.0}}"
    let got = match @view.parse_move_body(@json.parse(body)) {
      Ok(b) => Ok(b.restore.map(p => p.0 + "!" + p.1.at.to_a1()).join(" "))
      Err(m) => Err(m)
    }
    assert_eq((c.0, got), (c.0, c.1))
  }
}

///|
test "parse_move_body の restore は、POST /api/set の件数の上限で断らない（サーバーが組んだ undo を送り返せる）" {
  let n = @view.cell_write_limit + 1
  let items : Array[Json] = Array::makei(n, i => {
    "sheet": "S",
    "at": Json::string(@core.CellRef::{ row: i, col: 0, }.to_a1()),
    "value": 1,
  })
  let body : Json = {
    "sheet": "S",
    "from": "A1",
    "to": "D1",
    "restore": Json::array(items),
  }
  guard @view.parse_move_body(body) is Ok(b) else { fail("断った") }
  assert_eq(b.restore.length(), n)
}
