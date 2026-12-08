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
  checking~ : Bool = false,
) -> Edit {
  Typing({ place, waiting, point, held, suggest, clash, checking, })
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
      "確かめを待ちながら打っている間のダブルクリックも、始め直さない",
      typing(Cell(arrows=Point), checking=true),
      true,
      true,
      None,
    ),
    (
      "打っている間に、中身が届く前にダブルクリックしたら中身を待つ",
      typing(Cell(arrows=Point)),
      true,
      false,
      Some(typing(Cell(arrows=Caret), waiting=true)),
    ),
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
      // 待つ間は中身（規則）が届いていないので、規則を確かめる組だけが起きる
      "中身を待っている間は確定しない",
      typing(Bar, waiting=true),
      true,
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
      "確かめを待ちながら打った編集は、書いても確かめに戻る",
      typing(Cell(arrows=Point), checking=true),
      false,
      "S",
      b3,
      Checking,
      Send(None),
    ),
    (
      "確かめを待ちながら打った編集で規則を確かめる",
      typing(Cell(arrows=Point), checking=true),
      true,
      "S",
      b3,
      Checking,
      Check(None),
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
test "Edit::answered、reopen、ended、sheet_opened: 確かめの返事、編集に戻る、やめる、シートを開く（状態遷移の表の行）" {
  // (行, 前, 出来事, 後)。出来事が起きない（編集を奪わない）なら後は None
  let cases : Array[(String, Edit, (Edit) -> Edit?, Edit?)] = [
    (
      "確かめの返事（合う、確かめられない、捨てる）",
      Checking,
      e => Some(e.answered()),
      Some(Idle),
    ),
    (
      "確かめを待ちながら打っている編集は、返事で印を下ろす",
      typing(Bar, checking=true),
      e => Some(e.answered()),
      Some(typing(Bar)),
    ),
    (
      "確かめを待ちながら打っている間にシートを開くと、確かめに戻る",
      typing(Bar, checking=true),
      e => Some(e.sheet_opened()),
      Some(Checking),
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
      e => e.reopen(same_sheet=true),
      Some(typing(Cell(arrows=Caret))),
    ),
    (
      "衝突の確定が断られ、打っている間の衝突も戻す",
      Idle,
      e => e.reopen(clash=Some(test_clash()), same_sheet=true),
      Some(typing(Cell(arrows=Caret), clash=Some(test_clash()))),
    ),
    (
      "確かめている間に、別の確定の衝突の断りが届いても戻る",
      Checking,
      e => e.reopen(clash=Some(test_clash()), same_sheet=true),
      Some(typing(Cell(arrows=Caret), clash=Some(test_clash()), checking=true)),
    ),
    (
      "ほかのセルで打ち始めていたら、その編集を奪わない",
      typing(Bar),
      e => e.reopen(clash=Some(test_clash()), same_sheet=true),
      None,
    ),
    (
      "別のシートへ移っていたら戻らない",
      Idle,
      e => e.reopen(clash=Some(test_clash()), same_sheet=false),
      None,
    ),
    (
      "確かめている間でも、別のシートへ移っていたら戻らない",
      Checking,
      e => e.reopen(same_sheet=false),
      None,
    ),
    (
      "Esc で編集をやめる",
      typing(Bar, clash=Some(test_clash())),
      e => Some(e.ended()),
      Some(Idle),
    ),
    (
      "確かめを待ちながら打っている編集を Esc でやめると、確かめに戻る",
      typing(Cell(arrows=Caret), checking=true),
      e => Some(e.ended()),
      Some(Checking),
    ),
    (
      "確かめている間に編集をやめても、確かめは残す",
      Checking,
      e => Some(e.ended()),
      Some(Checking),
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
  ]
  for c in cases {
    assert_eq((c.1)(t), c.2, msg=c.0)
  }
}

///|
test "Edit: 衝突の断りで編集に戻っても、待っている確かめの返事までは新しく編集を始めない" {
  let b3 = @core.CellRef::parse("B3").unwrap()
  // B の確かめを待つ間（Checking）に、A の衝突の断りで A の編集に戻り、規則なしで確定し直した
  let (after, step) = Checking
    .reopen(clash=Some(test_clash()), same_sheet=true)
    .unwrap()
    .commit(needs_check=false, sheet="S", at=b3, text="abc")
  assert_eq(step, Send(Some({ clash: test_clash(), typed: "abc", })))
  assert_eq(
    after.start(keep=true, ready=true),
    None,
    msg="B の返事の前は始めない",
  )
  assert_eq(
    after.typed(from_bar=false, ready=true, text="x"),
    after,
    msg="B の返事の前に打っても始めない",
  )
  // B の返事が来たら始められる
  assert_eq(
    after.answered().start(keep=true, ready=true),
    Some(typing(Cell(arrows=Caret))),
  )
}
