///|
test "open_comments_refused: 消える未解決のコメントの id と番地を文と open_comments に全部入れる" {
  let cs = @comment.Comments::new()
  let _ = cs.add(
    sheet="S",
    range=@core.Range::parse("B5:C6").unwrap(),
    text="a",
    at="t",
  )
  let _ = cs.add(
    sheet="シート 2",
    range=@core.Range::parse("D2").unwrap(),
    text="b",
    at="t",
  )
  let r = open_comments_refused([cs.get("c1").unwrap(), cs.get("c2").unwrap()])
  assert_eq(r.status, 409)
  assert_eq(
    r.message,
    "消す範囲に、解決していないコメントがある（c1 'S'!B5:C6、c2 'シート 2'!D2）。xcel comments で人の頼みを読み、xcel reply で返事をするか xcel resolve で解決にしてから消す。頼みを読んでコメントごと消してよいと分かったときだけ --drop-comments を付ける（HTTP は本文に \"drop_comments\": true）",
  )
  assert_eq(r.to_json(), {
    "error": r.message,
    "open_comments": [
      { "id": "c1", "sheet": "S", "range": "B5:C6" },
      { "id": "c2", "sheet": "シート 2", "range": "D2" },
    ],
  })
}
