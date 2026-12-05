///|
fn comment_json(
  id : String,
  range : String,
  by : Array[String],
  resolved : Bool,
  unsent : Bool,
) -> Json {
  {
    "id": Json::string(id),
    "sheet": "S",
    "range": Json::string(range),
    "thread": Json::array(
      by.map(b => {
        "by": Json::string(b),
        "at": "2026-12-05T21:03:00+09:00",
        "text": "t",
      }),
    ),
    "resolved": Json::boolean(resolved),
    "unsent": Json::boolean(unsent),
  }
}

///|
test "comment_status: 解決、届いていない、返事待ち、返事あり" {
  // (やりとりの書き手, resolved, unsent, 状態)
  let cases : Array[(Array[String], Bool, Bool, CommentStatus)] = [
    (["human"], false, false, Waiting),
    (["human"], false, true, Unsent),
    (["human", "claude"], false, false, Replied),
    (["human", "claude", "human"], false, false, Waiting),
    (["human"], true, false, Resolved),
    (["human"], true, true, Resolved),
  ]
  for i, x in cases {
    let c = @comment.Comment::from_json(comment_json("c1", "A1", x.0, x.1, x.2))
    assert_eq(comment_status(c), x.3, msg="case \{i}")
  }
}

///|
test "CommentBook: 全部を読み、id で置き換え、セルと印は未解決だけ" {
  let book = CommentBook::new()
  let list : Json = {
    "book": "/w/b.xlsx",
    "comments": [
      comment_json("c1", "B2:C3", ["human"], false, false),
      comment_json("c2", "C3", ["human", "claude"], true, false),
      { "id": "bad" },
    ],
  }
  assert_eq(book.reset(list), 1)
  assert_eq(book.items.length(), 2)
  assert_eq(book.at("S", 2, 2).map(c => c.id), ["c1"])
  assert_eq(book.at("S", 0, 0).length(), 0)
  assert_eq(book.at("T", 2, 2).length(), 0)
  assert_eq(book.marks("S").map(m => m.0.to_a1()), ["B2:C3"])
  // 返事が届くと置き換わり、並びは変わらない
  book.put(
    @comment.Comment::from_json(
      comment_json("c1", "B2:C3", ["human", "claude"], false, false),
    ),
  )
  assert_eq(book.items.map(c => c.id), ["c1", "c2"])
  assert_eq(book.marks("S").map(m => m.1), [Replied])
  book.put(
    @comment.Comment::from_json(
      comment_json("c3", "A1", ["human"], false, true),
    ),
  )
  assert_eq(book.items.map(c => c.id), ["c1", "c2", "c3"])
  // 読み直すと前の中身は残らない
  assert_eq(book.reset({ "comments": [] }), 0)
  assert_eq(book.items.length(), 0)
}
