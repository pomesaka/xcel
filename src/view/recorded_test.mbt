///|
test "WriteOp::then: set の後の set は set で styled は一度でも真なら真、set でない操作は後の set で戻らない" {
  let plain = @view.WriteOp::SetCells(styled=false)
  let styled = @view.WriteOp::SetCells(styled=true)
  // (名前, 前, 後, 合わせた操作)
  let cases : Array[(String, @view.WriteOp, @view.WriteOp, @view.WriteOp)] = [
    ("値の set の後に値の set", plain, plain, plain),
    ("値の set の後に書式の変わる set", plain, styled, styled),
    ("書式の変わる set の後に値の set", styled, plain, styled),
    ("set の後に移動", plain, Move, Move),
    ("移動の後に set", Move, styled, Move),
    ("並べ替えの後に値の set", Sort, plain, Sort),
    ("移動の後に並べ替え", Move, Sort, Sort),
    ("行の編集の後に列の名前の変更", Lines, Rename, Rename),
  ]
  for c in cases {
    assert_eq(c.1.then(c.2), c.3, msg=c.0)
  }
}

///|
test "WriteOp::then: 操作の列を畳むと、全部 set なら set（styled は一つでも真なら真）、でなければ最後の set でない操作" {
  let ops : Array[@view.WriteOp] = [
    SetCells(styled=false),
    SetCells(styled=true),
    Move,
    Sort,
    Lines,
    Rename,
  ]
  let rand = @random.Rand::chacha8(seed=b"xcel-writeop-then-seed-000000000")
  for _ in 0..<500 {
    let n = 1 + rand.int(limit=6)
    let list = Array::makei(n, _ => ops[rand.int(limit=ops.length())])
    let mut got = list[0]
    for i in 1..<n {
      got = got.then(list[i])
    }
    let not_set = list.filter(o => !(o is SetCells(_)))
    let want : @view.WriteOp = if not_set.is_empty() {
      SetCells(styled=list.iter().any(o => o is SetCells(styled=true)))
    } else {
      not_set[not_set.length() - 1]
    }
    assert_eq(got, want, msg="\{n} 個の操作")
  }
}

///|
test "WriteOp: 値だけの set だけを元に戻せ、JSON を往復し、読めないものは None" {
  // (操作, 元に戻せるか, op, styled)
  let cases : Array[(@view.WriteOp, Bool, String, Bool)] = [
    (SetCells(styled=false), true, "set", false),
    (SetCells(styled=true), false, "set", true),
    (Move, false, "move", false),
    (Sort, false, "sort", false),
    (Lines, false, "lines", false),
    (Rename, false, "rename", false),
  ]
  for c in cases {
    assert_eq(c.0.revertible(), c.1, msg=c.2)
    let o : Map[String, Json] = Map([])
    c.0.write_json(o)
    assert_eq(o.get("op"), Some(Json::string(c.2)), msg=c.2)
    assert_eq(o.get("styled"), Some(Json::boolean(c.3)), msg=c.2)
    assert_eq(@view.WriteOp::of_json(o.get("op"), o.get("styled")), Some(c.0))
  }
  // (名前, op, styled)
  let unread : Array[(String, Json?, Json?)] = [
    ("op が無い", None, None),
    ("知らない op", Some(Json::string("paste")), Some(Json::boolean(false))),
    ("set に styled が無い", Some(Json::string("set")), None),
  ]
  for c in unread {
    assert_eq(@view.WriteOp::of_json(c.1, c.2), None, msg=c.0)
  }
}

///|
test "RecordedEntry: before と before_kind を往復し、値には種類を付けない" {
  // (名前, 記録, before, before_kind)
  let cases : Array[(String, @view.RecordedEntry, Json, Json?)] = [
    ("空", Value(Empty), { "value": Json::null() }, None),
    ("数", Value(Number(2.0)), { "value": 2 }, None),
    (
      "普通の式",
      Formula("A1+1", Normal),
      { "formula": "A1+1" },
      Some("normal"),
    ),
    (
      "こぼれる式",
      Formula("A1:A3", Spill),
      { "formula": "A1:A3" },
      Some("spill"),
    ),
    (
      "配列数式",
      Formula("A1:A3*2", Array),
      { "formula": "A1:A3*2" },
      Some("array"),
    ),
  ]
  for c in cases {
    let o : Map[String, Json] = Map([])
    c.1.write_json(o)
    assert_eq(o.get("before"), Some(c.2), msg=c.0)
    assert_eq(o.get("before_kind"), c.3, msg=c.0)
    assert_eq(
      @view.RecordedEntry::of_json(o.get("before"), o.get("before_kind")),
      Ok(c.1),
      msg=c.0,
    )
  }
  assert_eq(@view.RecordedEntry::of_json(None, None) is Err(_), true)
}
