///|
test "text_parts: Claude の文の中の番地を、押すと移る片にする" {
  let names = ["S", "見積 1", "Q1", "O'Neil"]
  let r = (text : String, go : String) => TextPart::Ref(text~, go~)
  let p = (t : String) => TextPart::Plain(t)
  let used = @core.Range::parse("A1:Z100")
  // (名前, 文, 片)。コメントのシートは S で、使っている範囲は A1:Z100
  let cases : Array[(String, String, Array[TextPart])] = [
    ("番地だけ", "G41", [r("G41", "'S'!G41")]),
    (
      "日本語の文の中",
      "セルG41に合計を入れた。B2:C4 も直した",
      [
        p("セル"),
        r("G41", "'S'!G41"),
        p("に合計を入れた。"),
        r("B2:C4", "'S'!B2:C4"),
        p(" も直した"),
      ],
    ),
    ("$ の付いた番地", "$A$1:$B$2", [r("$A$1:$B$2", "'S'!A1:B2")]),
    (
      "シート名の付いた番地",
      "Q1!A1:B2 を見て",
      [r("Q1!A1:B2", "'Q1'!A1:B2"), p(" を見て")],
    ),
    (
      "囲んだシート名と、中の ''",
      "'見積 1'!C3 と 'O''Neil'!D4",
      [
        r("'見積 1'!C3", "'見積 1'!C3"),
        p(" と "),
        r("'O''Neil'!D4", "'O''Neil'!D4"),
      ],
    ),
    (
      "シート名は大文字小文字を区別しない",
      "s!A1",
      [r("s!A1", "'S'!A1")],
    ),
    (
      "ブックに無いシートの番地は拾わない",
      "Other!A1 を見て",
      [p("Other!A1 を見て")],
    ),
    (
      "英数字の続く語の中は拾わない",
      "XA1B と A1B と xA1",
      [p("XA1B と A1B と xA1")],
    ),
    ("関数の名前は拾わない", "LOG10(2)", [p("LOG10(2)")]),
    ("小文字は拾わない", "a1", [p("a1")]),
    ("列が 4 字は拾わない", "ABCD1", [p("ABCD1")]),
    (
      "範囲の後ろが番地でなければ、前だけ",
      "A1:説明",
      [r("A1", "'S'!A1"), p(":説明")],
    ),
    ("番地の無い文", "直した", [p("直した")]),
    (
      "使っている範囲の外の番地は拾わない",
      "Q3 と AA1",
      [r("Q3", "'S'!Q3"), p(" と AA1")],
    ),
    ("範囲の端が外なら拾わない", "Y99:Z101", [p("Y99:Z101")]),
    (
      "シート名の付いた番地は範囲で絞らない",
      "S!AA1",
      [r("S!AA1", "'S'!AA1")],
    ),
    ("空", "", []),
  ]
  for c in cases {
    assert_eq(text_parts(c.1, "S", names, used), c.2, msg=c.0)
  }
}

///|
test "text_parts: 使っている範囲が分からないか、セルが無いシートでは、シート名の無い番地を拾わない" {
  // 使っている範囲が A1:H50 のシートの「Q3」（問いの番号など）は拾わない
  assert_eq(
    text_parts("Q3 は G41 で", "S", ["S"], @core.Range::parse("A1:H50")),
    [Plain("Q3 は "), Ref(text="G41", go="'S'!G41"), Plain(" で")],
  )
  assert_eq(text_parts("G41 と S!G41", "S", ["S"], None), [
    Plain("G41 と "),
    Ref(text="S!G41", go="'S'!G41"),
  ])
}

///|
test "text_parts の行き先は、link_target でブックの中の番地に読める" {
  for go in ["'S'!G41", "'見積 1'!B2:C4", "'O''Neil'!D4"] {
    assert_true(@view.link_target("#" + go) is InBook(..), msg=go)
  }
  assert_eq(
    @view.link_target("#'O''Neil'!D4"),
    InBook(sheet=Some("O'Neil"), range=@core.Range::parse("D4").unwrap()),
  )
}

///|
test "thread_model: Claude の文にだけ、番地を押せる片（parts）を付ける。シート名の無い番地はコメントのシート" {
  let c = @comment.Comment::from_json({
    "id": "c1",
    "sheet": "T",
    "range": "A1",
    "thread": [
      {
        "by": "human",
        "at": "2026-12-06T10:00:00+09:00",
        "text": "G41 を見て",
      },
      {
        "by": "claude",
        "at": "2026-12-06T10:01:00+09:00",
        "text": "G41 を直した",
      },
    ],
    "resolved": false,
    "unsent": false,
  })
  let msgs = match
    field(
      thread_model(c, "2026-12-06", ["S", "T"], @core.Range::parse("A1:H50")),
      "messages",
    ) {
    Some(Array(a)) => a
    _ => []
  }
  assert_eq(msgs.map(m => field(m, "parts")), [
    None,
    Some([{ "text": "G41", "go": "'T'!G41" }, { "text": " を直した" }]),
  ])
}
