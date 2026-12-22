///|
/// border_patches の返事を「番地 上右下左」の文字にする。辺は . が変えない、D が引く、E が消す。
fn patches_text(list : Array[(@core.CellRef, @core.BorderPatch)]) -> String {
  let c = (p : @core.SidePatch?) => {
    match p {
      None => "."
      Some(Draw(_)) => "D"
      Some(Erase) => "E"
    }
  }
  list
  .map(p => {
    let b = p.1
    "\{p.0.to_a1()} \{c(b.top)}\{c(b.right)}\{c(b.bottom)}\{c(b.left)}"
  })
  .join(", ")
}

///|
test "border_patches: 範囲の操作をセルごとの辺に開き、触れる縁の外隣の向き合う辺を消す" {
  let b2c3 = @core.Range::parse("B2:C3").unwrap()
  // (名前, 操作, 範囲, 期待)
  let cases : Array[(String, @core.BorderOp, @core.Range, String)] = [
    (
      "外枠は縁だけ。内側の境は変えない",
      Outside,
      b2c3,
      "B1 ..E., C1 ..E., A2 .E.., B2 D..D, C2 DD.., D2 ...E, A3 .E.., B3 ..DD, C3 .DD., D3 ...E, B4 E..., C4 E...",
    ),
    (
      "格子は内側の境も、境の両側のセルに引く",
      All,
      b2c3,
      "B1 ..E., C1 ..E., A2 .E.., B2 DDDD, C2 DDDD, D2 ...E, A3 .E.., B3 DDDD, C3 DDDD, D3 ...E, B4 E..., C4 E...",
    ),
    (
      "罫線なしは縁と内側を消し、外隣の向き合う辺も消す",
      NoBorder,
      b2c3,
      "B1 ..E., C1 ..E., A2 .E.., B2 EEEE, C2 EEEE, D2 ...E, A3 .E.., B3 EEEE, C3 EEEE, D3 ...E, B4 E..., C4 E...",
    ),
    // 引くときも外隣の向き合う辺を消し、境の線を範囲の側の 1 本にする
    (
      "下罫線は下の縁と、下の外隣の上の辺だけ",
      Bottom,
      b2c3,
      "B3 ..D., C3 ..D., B4 E..., C4 E...",
    ),
    ("上罫線", Top, b2c3, "B1 ..E., C1 ..E., B2 D..., C2 D..."),
    ("左罫線", Left, b2c3, "A2 .E.., B2 ...D, A3 .E.., B3 ...D"),
    ("右罫線", Right, b2c3, "C2 .D.., D2 ...E, C3 .D.., D3 ...E"),
    (
      "シートの端の外隣は無い",
      Outside,
      @core.Range::parse("A1").unwrap(),
      "A1 DDDD, B1 ...E, A2 E...",
    ),
  ]
  for c in cases {
    assert_eq(
      patches_text(
        @core.border_patches({ op: c.1, line: Thin, color: None, }, c.2),
      ),
      c.3,
      msg=c.0,
    )
  }
  // 線は操作の線で、色は自動
  let medium = @core.border_patches(
    { op: Bottom, line: Medium, color: None, },
    @core.Range::parse("A1").unwrap(),
  )
  assert_eq(medium[0].1.bottom, Some(Draw({ style: Medium, color: None, })))
}

///|
test "border_patches: 色は引く辺だけに付き、消す辺は色に依らない" {
  let gray : @core.Color = Rgb(0xFFD9D9D9)
  let thin_gray = Some(
    @core.SidePatch::Draw({ style: Thin, color: Some(gray), }),
  )
  // B2:C2 に格子: 中の辺は全部灰色の細い線、外隣の向き合う辺は消すだけ
  let all = @core.border_patches(
    { op: All, line: Thin, color: Some(gray), },
    @core.Range::parse("B2:C2").unwrap(),
  )
  for p in all {
    let (at, patch) = p
    let sides = [patch.top, patch.right, patch.bottom, patch.left]
    let inside = at.row == 1 && (at.col == 1 || at.col == 2)
    for s in sides {
      match s {
        None => ()
        Some(Erase) => assert_false(inside, msg=at.to_a1())
        Some(Draw(_)) => assert_eq(s, thin_gray, msg=at.to_a1())
      }
    }
  }
  assert_eq(all.filter(p => p.0.to_a1() == "B2").map(p => p.1), [
    { top: thin_gray, right: thin_gray, bottom: thin_gray, left: thin_gray, },
  ])
  // 太い線にも色が付く
  let medium = @core.border_patches(
    { op: Bottom, line: Medium, color: Some(gray), },
    @core.Range::parse("A1").unwrap(),
  )
  assert_eq(
    medium[0].1.bottom,
    Some(Draw({ style: Medium, color: Some(gray), })),
  )
  // 罫線なしは色に依らず消すだけ
  assert_eq(
    @core.border_patches(
      { op: NoBorder, line: Thin, color: Some(gray), },
      @core.Range::parse("B2").unwrap(),
    ),
    @core.border_patches(
      { op: NoBorder, line: Thin, color: None, },
      @core.Range::parse("B2").unwrap(),
    ),
  )
}

///|
test "BorderPatch::apply: 書いた辺だけを替え、ほかの辺は残す" {
  let thin : @core.BorderSide = { style: Thin, color: None, }
  let now : @core.Border = {
    left: Some(thin),
    right: Some(thin),
    top: None,
    bottom: Some({ style: Double, color: Some(Rgb(0xFFFF0000)), }),
  }
  let patch : @core.BorderPatch = {
    left: Some(Erase),
    right: None,
    top: Some(Draw({ style: Medium, color: None, })),
    bottom: None,
  }
  assert_eq(patch.apply(now), {
    left: None,
    right: Some(thin),
    top: Some({ style: Medium, color: None, }),
    bottom: Some({ style: Double, color: Some(Rgb(0xFFFF0000)), }),
  })
}
