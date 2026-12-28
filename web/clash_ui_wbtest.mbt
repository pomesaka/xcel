///|
/// 値の書き込みの event。client が書き手、written は (番地, before, after) を Entry::to_json の形で。
fn clash_event(
  sheet : String,
  client : String,
  written : Array[(String, Json, Json)],
) -> @view.ChangeEvent {
  let entry = (j : Json) => @view.entry_of_json(j).unwrap()
  sample_event(
    set_change(sheet, written.map(w => (w.0, entry(w.1), entry(w.2)))),
    client,
  )
}

///|
/// シート S の B3 の ab を xb に置き換えた replace の変更。
fn replace_on_b3() -> @view.Change {
  guard set_change("S", [("B3", Value(Text("ab")), Value(Text("xb")))])
    is CellValues(set) else {
    abort("set_change は CellValues を返す")
  }
  Replace({
    set,
    dry_run: false,
    replaced: [{ at: sample_cell("B3"), before: "ab", after: "xb", count: 1, }],
    kept: [],
  })
}

///|
test "clash_of_event: ほかの書き手が打っているセルを書いたときだけ衝突にし、札を見ていないことにする" {
  let b3 = @core.CellRef::parse("B3").unwrap()
  let empty : Json = { "value": Json::null() }
  let x : Json = { "value": "x" }
  let clash = (author : Author, seen_before : @view.Entry, now : @view.Entry) => {
    Some(EditClash::{
      sheet: "S",
      at: b3,
      author,
      now,
      seen: Unseen(seen_before, "ab"),
    })
  }
  // (名前, 前の衝突, event, 後の衝突)
  let cases : Array[(String, EditClash?, @view.ChangeEvent, EditClash?)] = [
    (
      "同じシートの同じセルを CLI が書いた",
      None,
      clash_event("S", "", [("B3", empty, x)]),
      clash(Cli, Value(Empty), Value(Text("x"))),
    ),
    (
      "ほかの画面が書いた",
      None,
      clash_event("S", "other", [("B3", x, { "formula": "A1+2" })]),
      clash(OtherScreen, Value(Text("x")), Formula("A1+2")),
    ),
    (
      "自分の書き込み",
      None,
      clash_event("S", "me", [("B3", empty, x)]),
      None,
    ),
    (
      "同じシートの別のセル",
      None,
      clash_event("S", "", [("B4", empty, x)]),
      None,
    ),
    (
      "別のシートの同じ番地",
      None,
      clash_event("T", "", [("B3", empty, x)]),
      None,
    ),
    (
      "続けて届くと、expect は最初の before のまま、今の中身は新しいもの",
      clash(Cli, Value(Empty), Value(Text("x"))),
      clash_event("S", "", [("B3", x, { "value": 2 })]),
      clash(Cli, Value(Empty), Value(Number(2.0))),
    ),
    (
      "CLI の replace が打っているセルを書いた",
      None,
      sample_event(replace_on_b3(), ""),
      clash(Cli, Value(Text("ab")), Value(Text("xb"))),
    ),
    (
      "値の直しも、打っているセルを書けば衝突",
      None,
      sample_event(fix_change(Some("S"), [("S", "B3", true)]), ""),
      clash(Cli, Value(Text(" x")), Value(Text("x"))),
    ),
    (
      "書式の直しは衝突にしない",
      None,
      sample_event(fix_change(Some("S"), [("S", "B3", false)]), ""),
      None,
    ),
    (
      "関係の無い event では前の衝突のまま",
      clash(Cli, Value(Empty), Value(Text("x"))),
      clash_event("S", "", [("C9", empty, x)]),
      clash(Cli, Value(Empty), Value(Text("x"))),
    ),
  ]
  for c in cases {
    assert_eq(clash_of_event(c.1, "S", b3, c.2, "me", "ab"), c.3, msg=c.0)
  }
}

///|
test "entry_body: 衝突があれば expect を付け、無ければ今までの本文のまま" {
  let at = @core.CellRef::parse("B3").unwrap()
  let input = @view.parse_input("7", date_system=Date1900, today=None)
  // (名前, expect, 本文)
  let cases : Array[(String, @view.Entry?, String)] = [
    (
      "衝突なし",
      None,
      "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B3\",\"value\":7}],\"base\":4}",
    ),
    (
      "打ち始めが空",
      Some(Value(Empty)),
      "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B3\",\"value\":7,\"expect\":{\"value\":null}}],\"base\":4}",
    ),
    (
      "打ち始めが式",
      Some(Formula("A1+1")),
      "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B3\",\"value\":7,\"expect\":{\"formula\":\"A1+1\"}}],\"base\":4}",
    ),
  ]
  for c in cases {
    assert_eq(
      entry_body("S", at, input, 4, c.1).to_json().stringify(),
      c.2,
      msg=c.0,
    )
  }
  // 打った ==A1 は、サーバーが断れるように = を残して送る（Excel も ==A1 を式の誤りにする）
  let twice = @view.parse_input("==A1", date_system=Date1900, today=None)
  assert_eq(
    entry_body("S", at, twice, 4, None).to_json().stringify(),
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B3\",\"formula\":\"==A1\"}],\"base\":4}",
  )
}

///|
test "clash_refused: 打ったセルが「ほかで変わった」で断られたときだけ、今の中身を返す" {
  let b3 = @core.CellRef::parse("B3").unwrap()
  let reply = (skipped : Json) => {
    let j : Json = {
      "version": 6,
      "sheet": "S",
      "circular": null,
      "written": [],
      "skipped": skipped,
    }
    j
  }
  // (名前, 返事, 今の中身)
  let cases : Array[(String, Json, @view.Entry?)] = [
    (
      "断られた",
      reply([{ "at": "B3", "why": "changed", "now": { "value": "x" } }]),
      Some(Value(Text("x"))),
    ),
    ("書けた", reply([]), None),
    (
      "ほかのセル",
      reply([{ "at": "B4", "why": "changed", "now": { "value": "x" } }]),
      None,
    ),
    (
      "ほかの理由",
      reply([
        {
          "at": "B3",
          "why": "merged",
          "now": { "value": "x" },
          "merge": "B3:C3",
        },
      ]),
      None,
    ),
  ]
  for c in cases {
    assert_eq(clash_refused(c.1, b3), c.2, msg=c.0)
  }
}

///|
/// 衝突のあるセルで起きること。
priv enum ClashStep {
  /// ほかの書き手が y を書いた change が届いた（前は before）
  Wrote(Json, Json)
  /// 入力欄の input のイベント（そのときの打っている文）
  Input(String)
  /// 確定が断られた（今の中身）
  Refused(@view.Entry)
}

///|
test "EditClash: 札が出た後に打っている文を変えたら上書き、変えずに確定したら 1 回だけ断る" {
  let b3 = @core.CellRef::parse("B3").unwrap()
  let empty : Json = { "value": Json::null() }
  let y : Json = { "value": "y" }
  let z : Json = { "value": "z" }
  // 札が出たとき、人は "ab" を打っている（Wrote はそのときの文を "ab" にする）。
  // (名前, 起きたこと, 確定で expect に付ける中身)。expect が今の中身なら上書き、違えばサーバーが断る
  let cases : Array[(String, Array[ClashStep], @view.Entry)] = [
    (
      "打たずに確定（change が確定の直前に届いた）は断る",
      [Wrote(empty, y)],
      Value(Empty),
    ),
    (
      "札の後に文字を打った",
      [Wrote(empty, y), Input("abc")],
      Value(Text("y")),
    ),
    (
      "札の後に Backspace で消した",
      [Wrote(empty, y), Input("a")],
      Value(Text("y")),
    ),
    (
      "IME の確定のように、文の変わらない input だけでは見たことにしない",
      [Wrote(empty, y), Input("ab"), Input("ab")],
      Value(Empty),
    ),
    (
      "文を変えてから元の文に戻しても、見たことにする",
      [Wrote(empty, y), Input("abc"), Input("ab")],
      Value(Text("y")),
    ),
    (
      "1 回断られた後は上書き",
      [Wrote(empty, y), Refused(Value(Text("y")))],
      Value(Text("y")),
    ),
    (
      "断りの今の中身が届いた change より新しい",
      [Wrote(empty, y), Refused(Value(Text("z")))],
      Value(Text("z")),
    ),
    (
      "打った後に次の change が届いたら、また見ていないことにし、見ていた中身を expect にする",
      [Wrote(empty, y), Input("abc"), Wrote(y, z)],
      Value(Text("y")),
    ),
    (
      "次の change が届いた後は、届いたときの文と比べる",
      [Wrote(empty, y), Input("abc"), Wrote(y, z), Input("abc")],
      Value(Text("y")),
    ),
    (
      "見ていないうちに続けて届いたら、最初の中身のまま",
      [Wrote(empty, y), Wrote(y, z)],
      Value(Empty),
    ),
    (
      "続けて届いた後に打てば、最後の中身で上書き",
      [Wrote(empty, y), Wrote(y, z), Input("abd")],
      Value(Text("z")),
    ),
  ]
  for c in cases {
    let mut clash : EditClash? = None
    let mut typed = "ab"
    for step in c.1 {
      clash = match step {
        Wrote(before, after) =>
          clash_of_event(
            clash,
            "S",
            b3,
            clash_event("S", "", [("B3", before, after)]),
            "me",
            typed,
          )
        Input(t) => {
          typed = t
          clash.map(x => x.on_input(t))
        }
        Refused(now) => clash.map(x => x.refused(now))
      }
    }
    assert_eq(clash.map(x => x.commit_expect()), Some(c.2), msg=c.0)
  }
}

///|
test "clash_text: 札は選べる操作で書き、長い今の中身は切る" {
  let c = (author : Author, now : @view.Entry) => {
    clash_text({
      sheet: "S",
      at: @core.CellRef::parse("B3").unwrap(),
      author,
      now,
      seen: Seen,
    })
  }
  // (名前, 札, 文)
  let cases : Array[(String, String, String)] = [
    (
      "Claude が文字を書いた",
      c(Cli, Value(Text("y"))),
      "Claude がこのセルを y にした。Esc で y を残す、Enter で上書き",
    ),
    (
      "ほかの画面が式を書いた",
      c(OtherScreen, Formula("A1+2")),
      "ほかの画面でこのセルを =A1+2 にした。Esc で =A1+2 を残す、Enter で上書き",
    ),
    (
      "空にした",
      c(Cli, Value(Empty)),
      "Claude がこのセルを 空 にした。Esc で 空 を残す、Enter で上書き",
    ),
    (
      "16 文字より長い中身は切る",
      c(Cli, Value(Text("abcdefghijklmnopq"))),
      "Claude がこのセルを abcdefghijklmno… にした。Esc で abcdefghijklmno… を残す、Enter で上書き",
    ),
    (
      "16 文字ちょうどは切らない",
      c(Cli, Value(Text("abcdefghijklmnop"))),
      "Claude がこのセルを abcdefghijklmnop にした。Esc で abcdefghijklmnop を残す、Enter で上書き",
    ),
  ]
  for x in cases {
    assert_eq(x.1, x.2, msg=x.0)
  }
}

///|
test "clash_full_text: title の全文は長い今の中身も切らない" {
  let c = EditClash::{
    sheet: "S",
    at: @core.CellRef::parse("B3").unwrap(),
    author: Cli,
    now: Value(Text("abcdefghijklmnopq")),
    seen: Seen,
  }
  assert_eq(
    clash_full_text(c),
    "Claude がこのセルを abcdefghijklmnopq にした。Esc で abcdefghijklmnopq を残す、Enter で上書き",
  )
}
