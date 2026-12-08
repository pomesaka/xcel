///|
fn found(a1 : String, input~ : String = "x") -> FoundCell {
  let at = @core.CellRef::parse(a1).unwrap()
  { row: at.row, col: at.col, input, }
}

///|
fn cell_ref(a1 : String) -> @core.CellRef {
  @core.CellRef::parse(a1).unwrap()
}

///|
test "find_step: 選んだセルの次（前）から行の順に選び、端で回る" {
  let hits = [found("B2"), found("D2"), found("A5")]
  // (選んだセル, 次か, 選ぶ番号)
  let cases : Array[(String, Bool, Int32)] = [
    ("A1", true, 0),
    ("B2", true, 1),
    ("C2", true, 1),
    ("A5", true, 0),
    ("Z9", true, 0),
    ("B2", false, 2),
    ("D2", false, 0),
    ("A3", false, 1),
    // 行が先。列を先に比べると、A3 の次は B2、D3 の前は A5 になる
    ("A3", true, 2),
    ("D3", false, 1),
    ("A1", false, 2),
  ]
  for c in cases {
    assert_eq(
      find_step(hits, cell_ref(c.0), c.1),
      Some(c.2),
      msg="\{c.0} \{c.1}",
    )
  }
  assert_eq(find_step([found("B2")], cell_ref("B2"), true), Some(0))
  assert_eq(find_step([found("B2")], cell_ref("B2"), false), Some(0))
  assert_eq(find_step([], cell_ref("A1"), true), None)
}

///|
test "find_count_text: 件数と、選んだセルが何番目か" {
  // (件数, 切れたか, 何番目, 文)
  let cases : Array[(Int32, Bool, Int32?, String)] = [
    (0, false, None, "見つからない"),
    (12, false, None, "12 件"),
    (12, false, Some(2), "3 / 12 件"),
    (65536, true, Some(0), "1 / 65,536 件以上"),
  ]
  for c in cases {
    assert_eq(find_count_text(c.0, c.1, c.2), c.3)
  }
}

///|
test "found_of_reply: GET /api/find の返事を読み、形が違えば None" {
  let ok : Json = {
    "hits": [{ "at": "B3", "row": 2, "col": 1, "text": "x", "input": "=A1" }],
    "truncated": true,
  }
  assert_eq(
    found_of_reply(ok),
    Some(([{ row: 2, col: 1, input: "=A1", }], true)),
  )
  let bad : Array[Json] = [
    { "hits": [] },
    { "hits": [{ "row": 2, "col": 1 }], "truncated": false },
    Json::null(),
  ]
  for j in bad {
    assert_eq(found_of_reply(j), None)
  }
}

///|
test "replace_all_writes: 数式バーの文字を書き換え、打ったときと同じに読み、探したときの中身を expect に付ける" {
  let q : @view.FindQuery = {
    text: "A1",
    look_in: Formulas,
    match_case: false,
    whole_cell: false,
  }
  let merges : Array[Merge] = [{ r0: 9, c0: 0, r1: 10, c1: 1, }]
  let hits = [
    found("B1", input="=a1+1"),
    // 結合 A10:B11 の左上でないセル（書かない）
    found("B10", input="A1"),
    // 合わない（書かない）
    found("C1", input="xyz"),
  ]
  let got = replace_all_writes(
    hits,
    false,
    q,
    "B1",
    merges,
    Date1900,
    today=None,
  )
  assert_eq(
    got,
    Ok([
      {
        at: @core.CellRef::parse("B1").unwrap(),
        entry: Formula("B1+1"),
        expect: Some(Formula("a1+1")),
        style: None,
        kind: None,
      },
    ]),
  )
  // 打ったときと同じに読む: ' を残せば文字、外れれば数
  let q12 : @view.FindQuery = { ..q, text: "12", }
  assert_eq(
    replace_all_writes(
      [found("A1", input="'0012"), found("A2", input="a12")],
      false,
      { ..q12, text: "a", },
      "",
      [],
      Date1900,
      today=None,
    ).map(w => w.map(c => c.entry)),
    Ok([Value(Number(12.0))]),
  )
  assert_eq(
    replace_all_writes(
      [found("A1", input="'0012")],
      false,
      q12,
      "34",
      [],
      Date1900,
      today=None,
    ).map(w => w.map(c => c.entry)),
    Ok([Value(Text("0034"))]),
  )
}

///|
test "replace_all_writes: 一覧が切れているか上限を超えれば送らない" {
  let q : @view.FindQuery = {
    text: "x",
    look_in: Formulas,
    match_case: false,
    whole_cell: false,
  }
  let many = Array::makei(@view.cell_write_limit, i => {
    row: i,
    col: 0,
    input: "x",
  })
  assert_eq(
    replace_all_writes(many, false, q, "y", [], Date1900, today=None).map(w => {
      w.length()
    }),
    Ok(@view.cell_write_limit),
  )
  assert_true(
    replace_all_writes(many, true, q, "y", [], Date1900, today=None) is Err(_),
  )
  many.push({ row: @view.cell_write_limit, col: 0, input: "x", })
  assert_true(
    replace_all_writes(many, false, q, "y", [], Date1900, today=None) is Err(_),
  )
}

///|
test "replace_target: 選んだセルが合うセルのときだけ、その番号" {
  let hits = [found("B2"), found("D2")]
  assert_eq(replace_target(hits, cell_ref("D2")), Some(1))
  assert_eq(replace_target(hits, cell_ref("C2")), None)
  assert_eq(replace_target([], cell_ref("B2")), None)
}

///|
test "find_count: このシートで今の版に取った hits の数を出し、ほかのシートか古い版の hits なら空" {
  let f = FindState::new()
  let url = @view.Route::Find.url([("name", "S"), ("q", "x")])
  f.hits = [{ row: 1, col: 1, input: "x", }]
  f.key = Some({ sheet: "S", version: 3, url, })
  let b2 = @core.CellRef::parse("B2").unwrap()
  // 文の言い回しは find_count_text のテストが照らす。ここは同じ文が出るかだけを見る
  assert_eq(find_count(f, "S", 3, b2), find_count_text(1, false, Some(0)))
  assert_eq(find_count(f, "T", 3, b2), "")
  // 版が上がって取り直すまでの間
  assert_eq(find_count(f, "S", 4, b2), "")
  // 取っていなければ空
  f.key = None
  assert_eq(find_count(f, "S", 3, b2), "")
}
