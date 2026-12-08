///|
/// 打っているセル B3 の衝突。人は "ab" を打っていて、札をまだ見ていない。
fn test_clash() -> EditClash {
  {
    sheet: "S",
    at: @core.CellRef::parse("B3").unwrap(),
    author: Cli,
    now: Value(Text("x")),
    seen: Unseen(Value(Empty), "ab"),
  }
}

///|
fn typing(
  place : EditPlace,
  waiting~ : Bool = false,
  point~ : PointEdit? = None,
  held~ : Bool = false,
  suggest~ : SuggestView = Off,
  clash~ : EditClash? = None,
) -> Edit {
  Typing({ place, waiting, point, held, suggest, clash, })
}

///|
test "Edit::start: F2 とダブルクリックで編集を始める（状態遷移の表の行）" {
  let p : PointEdit = {
    start: 1,
    end: 3,
    anchor: { row: 0, col: 0, },
    corner: { row: 0, col: 0, },
  }
  // (行, 前, keep, 中身が届いたか, 後)
  let cases : Array[(String, Edit, Bool, Bool, Edit?)] = [
    ("F2（届いた）", Idle, true, true, Some(typing(Cell(arrows=Caret)))),
    (
      "F2（届く前）は中身を待つ",
      Idle,
      true,
      false,
      Some(typing(Cell(arrows=Caret), waiting=true)),
    ),
    (
      "空から始める（届く前でも待たない）",
      Idle,
      false,
      false,
      Some(typing(Cell(arrows=Caret))),
    ),
    ("確かめている間は始めない", Checking, true, true, None),
    (
      "打っている間のダブルクリックは、矢印を caret に戻し、衝突と待つ印を残す",
      typing(
        Cell(arrows=Point),
        waiting=true,
        point=Some(p),
        clash=Some(test_clash()),
      ),
      true,
      true,
      Some(
        typing(
          Cell(arrows=Caret),
          waiting=true,
          point=Some(p),
          clash=Some(test_clash()),
        ),
      ),
    ),
  ]
  for c in cases {
    assert_eq(c.1.start(keep=c.2, ready=c.3), c.4, msg=c.0)
  }
}

///|
test "Edit::typed: 打った文字（状態遷移の表の行）" {
  let p : PointEdit = {
    start: 1,
    end: 3,
    anchor: { row: 0, col: 0, },
    corner: { row: 0, col: 0, },
  }
  let s : Suggest = { start: 1, names: ["SUM"], active: 0, }
  // (行, 前, 数式バーか, 中身が届いたか, 打っている文, 後)
  let cases : Array[(String, Edit, Bool, Bool, String, Edit)] = [
    (
      "セルに打って始める。矢印は参照を差す",
      Idle,
      false,
      false,
      "a",
      typing(Cell(arrows=Point)),
    ),
    (
      "数式バーに打って始める（届いた）",
      Idle,
      true,
      true,
      "a",
      typing(Bar),
    ),
    (
      "数式バーに打って始める（届く前）は中身を待つ",
      Idle,
      true,
      false,
      "a",
      typing(Bar, waiting=true),
    ),
    (
      "確かめている間は Checking のまま",
      Checking,
      false,
      true,
      "a",
      Checking,
    ),
    (
      "打つと差していた参照が終わり、Esc で閉じた候補をまた出す",
      typing(Cell(arrows=Point), point=Some(p), held=true, suggest=Hidden),
      false,
      true,
      "=A1+",
      typing(Cell(arrows=Point), held=true),
    ),
    (
      "出している候補は残す",
      typing(Bar, suggest=Shown(s)),
      true,
      true,
      "=S",
      typing(Bar, suggest=Shown(s)),
    ),
    (
      "札の後に文を変えたら、札を見たことにする",
      typing(Cell(arrows=Caret), clash=Some(test_clash())),
      false,
      true,
      "abc",
      typing(Cell(arrows=Caret), clash=Some({ ..test_clash(), seen: Seen, })),
    ),
    (
      "札の出たときの文のままなら、まだ見ていない",
      typing(Cell(arrows=Caret), clash=Some(test_clash())),
      false,
      true,
      "ab",
      typing(Cell(arrows=Caret), clash=Some(test_clash())),
    ),
  ]
  for c in cases {
    assert_eq(c.1.typed(from_bar=c.2, ready=c.3, text=c.4), c.5, msg=c.0)
  }
}

///|
test "Edit::arrived: 打つ先の中身が届いた（状態遷移の表の行）" {
  // (行, 前, 後, 中身を前へ足す欄)
  let cases : Array[(String, Edit, Edit, EditPlace?)] = [
    (
      "セルで待っていた",
      typing(Cell(arrows=Caret), waiting=true),
      typing(Cell(arrows=Caret)),
      Some(Cell(arrows=Caret)),
    ),
    (
      "数式バーで待っていた",
      typing(Bar, waiting=true),
      typing(Bar),
      Some(Bar),
    ),
    (
      "待っていない編集はそのまま",
      typing(Cell(arrows=Point)),
      typing(Cell(arrows=Point)),
      None,
    ),
    ("編集していない", Idle, Idle, None),
    ("確かめている", Checking, Checking, None),
  ]
  for c in cases {
    assert_eq(c.1.arrived(), (c.2, c.3), msg=c.0)
  }
}

///|
test "Edit::commit: 確定（状態遷移の表の行）" {
  let b3 = @core.CellRef::parse("B3").unwrap()
  let c4 = @core.CellRef::parse("C4").unwrap()
  let held = typing(Cell(arrows=Caret), clash=Some(test_clash()))
  // (行, 前, 規則を確かめるか, シート, 打つ先, 後, すること)
  let cases : Array[
    (String, Edit, Bool, String, @core.CellRef, Edit, CommitStep),
  ] = [
    (
      "中身を待っている間は確定しない",
      typing(Bar, waiting=true),
      false,
      "S",
      b3,
      typing(Bar, waiting=true),
      Wait,
    ),
    (
      "規則が無ければ書く",
      typing(Cell(arrows=Point)),
      false,
      "S",
      b3,
      Idle,
      Send(None),
    ),
    (
      "規則があれば確かめる",
      typing(Cell(arrows=Point)),
      true,
      "S",
      b3,
      Checking,
      Check(None),
    ),
    (
      "打っているセルの衝突を持ち出す",
      held,
      false,
      "S",
      b3,
      Idle,
      Send(Some({ clash: test_clash(), typed: "abc", })),
    ),
    (
      "確かめるときも衝突を持ち出す",
      held,
      true,
      "S",
      b3,
      Checking,
      Check(Some({ clash: test_clash(), typed: "abc", })),
    ),
    (
      "別のセルの衝突は持ち出さない",
      held,
      false,
      "S",
      c4,
      Idle,
      Send(None),
    ),
    (
      "別のシートの衝突は持ち出さない",
      held,
      false,
      "T",
      b3,
      Idle,
      Send(None),
    ),
  ]
  for c in cases {
    assert_eq(
      c.1.commit(needs_check=c.2, sheet=c.3, at=c.4, text="abc"),
      (c.5, c.6),
      msg=c.0,
    )
  }
}

///|
test "Edit::answered、reopen、sheet_opened: 確かめの返事、編集に戻る、シートを開く（状態遷移の表の行）" {
  // (行, 前, 出来事, 後)。出来事が起きない（編集を奪わない）なら後は None
  let cases : Array[(String, Edit, (Edit) -> Edit?, Edit?)] = [
    (
      "確かめの返事（合う、確かめられない、捨てる）",
      Checking,
      e => Some(e.answered()),
      Some(Idle),
    ),
    (
      "確かめていない編集は、確かめの返事で変わらない",
      typing(Bar),
      e => Some(e.answered()),
      Some(typing(Bar)),
    ),
    (
      "打った文字のまま編集に戻る（Retry）。矢印は caret",
      Idle,
      e => e.reopen(),
      Some(typing(Cell(arrows=Caret))),
    ),
    (
      "衝突の確定が断られ、打っている間の衝突も戻す",
      Idle,
      e => e.reopen(clash=Some(test_clash())),
      Some(typing(Cell(arrows=Caret), clash=Some(test_clash()))),
    ),
    (
      "確かめている間に、別の確定の衝突の断りが届いても戻る",
      Checking,
      e => e.reopen(clash=Some(test_clash())),
      Some(typing(Cell(arrows=Caret), clash=Some(test_clash()))),
    ),
    (
      "ほかのセルで打ち始めていたら、その編集を奪わない",
      typing(Bar),
      e => e.reopen(clash=Some(test_clash())),
      None,
    ),
    (
      "シートを開くと、打っていた編集を捨てる",
      typing(Bar, clash=Some(test_clash())),
      e => Some(e.sheet_opened()),
      Some(Idle),
    ),
    (
      "確かめている間にシートを開いても、確かめは残す",
      Checking,
      e => Some(e.sheet_opened()),
      Some(Checking),
    ),
  ]
  for c in cases {
    assert_eq((c.2)(c.1), c.3, msg=c.0)
  }
}

///|
test "Typing: 打っている間の出来事（状態遷移の表の行）" {
  let p : PointEdit = {
    start: 1,
    end: 3,
    anchor: { row: 0, col: 0, },
    corner: { row: 0, col: 0, },
  }
  let s : Suggest = { start: 1, names: ["SUM", "SUMIF"], active: 0, }
  let t = Typing::new(Cell(arrows=Point), clash=Some(test_clash()))
  // (行, 出来事, 後)
  let cases : Array[(String, (Typing) -> Typing, Typing)] = [
    ("参照を差し込む", t => t.pointed(Some(p)), { ..t, point: Some(p), }),
    ("F4 で差し込みを終える", t => t.pointed(Some(p)).pointed(None), t),
    ("押して差し込む", t => t.pressed(true), { ..t, held: true, }),
    ("離す", t => t.pressed(true).pressed(false), t),
    (
      "候補を出し、↓ で動かす",
      t => t.suggested(Shown(s)).suggested(Shown(s.step(1))),
      { ..t, suggest: Shown(s.step(1)), },
    ),
    (
      "Esc で候補を閉じる",
      t => t.suggested(Hidden),
      { ..t, suggest: Hidden, },
    ),
    (
      "候補を確定すると、候補と差し込みを終える",
      t => t.pointed(Some(p)).suggested(Shown(s)).accepted(),
      t,
    ),
    (
      "文が変わったら、札を見たことにする",
      t => t.text_changed("abc"),
      { ..t, clash: Some({ ..test_clash(), seen: Seen, }), },
    ),
    (
      "ほかの書き手の change で、衝突が替わる",
      t => t.clashed(None),
      { ..t, clash: None, },
    ),
  ]
  for c in cases {
    assert_eq((c.1)(t), c.2, msg=c.0)
  }
}
