///|
test "key_action: 編集していない間と、編集中のキー" {
  let cases : Array[(String, Bool, Bool, Bool, KeyAction)] = [
    ("ArrowUp", false, false, false, Move(-1, 0)),
    ("ArrowDown", false, false, false, Move(1, 0)),
    ("ArrowLeft", false, false, false, Move(0, -1)),
    ("ArrowRight", false, false, false, Move(0, 1)),
    ("ArrowUp", true, false, false, Extend(-1, 0)),
    ("ArrowDown", true, false, false, Extend(1, 0)),
    ("ArrowLeft", true, false, false, Extend(0, -1)),
    ("ArrowRight", true, false, false, Extend(0, 1)),
    ("ArrowRight", true, false, true, Pass),
    ("Enter", false, false, false, Advance(1, 0)),
    ("Enter", true, false, false, Advance(-1, 0)),
    ("Tab", false, false, false, Advance(0, 1)),
    ("Tab", true, false, false, Advance(0, -1)),
    ("F2", false, false, false, Edit),
    ("F6", false, false, false, FocusBand),
    ("Delete", false, false, false, Clear),
    ("Backspace", false, false, false, Clear),
    ("z", false, true, false, Undo),
    ("z", true, true, false, Redo),
    ("Z", true, true, false, Redo),
    ("y", false, true, false, Redo),
    ("l", true, true, false, ToggleFilter),
    ("a", false, true, false, SelectAll),
    ("A", false, true, false, SelectAll),
    ("a", true, true, false, Pass),
    ("L", true, true, false, ToggleFilter),
    ("l", false, true, false, Pass),
    ("L", true, false, false, Pass),
    ("c", false, true, false, Pass),
    ("b", false, true, false, Bold),
    ("B", false, true, false, Bold),
    ("b", true, true, false, Pass),
    ("b", false, true, true, Bold),
    ("b", false, false, true, Pass),
    ("s", false, true, false, Save),
    ("S", false, true, false, Save),
    ("s", true, true, false, Pass),
    ("s", false, true, true, Save),
    ("s", false, false, false, Pass),
    ("f", false, true, false, Find(false)),
    ("F", false, true, false, Find(false)),
    ("f", false, false, false, Pass),
    ("f", false, true, true, Pass),
    ("h", false, true, false, Find(true)),
    ("H", false, true, false, Find(true)),
    ("h", false, true, true, Pass),
    ("a", false, false, false, Pass),
    ("Enter", false, false, true, Commit(1, 0)),
    ("Enter", true, false, true, Commit(-1, 0)),
    ("Tab", false, false, true, Commit(0, 1)),
    ("Tab", true, false, true, Commit(0, -1)),
    ("Escape", false, false, true, Cancel),
    ("ArrowUp", false, false, true, Pass),
    ("Delete", false, false, true, Pass),
    ("z", false, true, true, Pass),
    ("L", true, true, true, Pass),
  ]
  for c in cases {
    assert_eq(
      key_action(c.0, c.1, c.2, c.3),
      c.4,
      msg="\{c.0} shift=\{c.1} cmd=\{c.2} editing=\{c.3}",
    )
  }
}

///|
test "move_cell: 端で止まり、非表示を飛ばし、結合から出る" {
  // 行 4 本（2 本目は非表示）、列 3 本
  let rows = Axis::new([20.0, 0.0, 20.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0])
  let merges : Array[Merge] = [{ r0: 2, c0: 1, r1: 3, c1: 2, }]
  let cases : Array[(Int32, Int32, Int32, Int32, (Int32, Int32))] = [
    (0, 0, -1, 0, (0, 0)),
    (0, 0, 0, -1, (0, 0)),
    (0, 0, 1, 0, (2, 0)),
    (3, 0, 1, 0, (3, 0)),
    (0, 2, 0, 1, (0, 2)),
    (0, 1, 1, 0, (2, 1)),
    (2, 1, 0, -1, (2, 0)),
    (2, 0, 0, 1, (2, 1)),
    (2, 1, 1, 0, (2, 1)),
    (2, 1, 0, 1, (2, 1)),
  ]
  for c in cases {
    assert_eq(
      move_cell(rows, cols, merges, rc(c.0, c.1), c.2, c.3),
      rc(c.4.0, c.4.1),
      msg="(\{c.0},\{c.1}) + (\{c.2},\{c.3})",
    )
  }
}

///|
test "hit_index: 見出しの上は None、固定した部分はスクロールしない" {
  let axis = Axis::new([10.0, 10.0, 10.0, 10.0, 10.0])
  let cases : Array[(Int32, Double, Double, Int32?)] = [
    (0, 0.0, 5.0, None),
    (0, 0.0, 15.0, Some(0)),
    (0, 0.0, 25.0, Some(1)),
    (0, 20.0, 15.0, Some(2)),
    (1, 20.0, 15.0, Some(0)),
    (1, 20.0, 25.0, Some(3)),
    (0, 0.0, 500.0, Some(4)),
  ]
  for c in cases {
    assert_eq(
      hit_index(axis, c.0, 10.0, c.1, c.2),
      c.3,
      msg=@debug.to_string(c),
    )
  }
}

///|
test "scroll_to_show: 見えていれば動かさず、外なら最小限だけ動かす" {
  let axis = Axis::new([10.0, 10.0, 10.0, 10.0, 10.0, 10.0])
  // 固定 1 本（10px）、見える長さ 30px（固定の後ろに 20px）
  let cases : Array[(Int32, Double, Double)] = [
    (0, 25.0, 25.0),
    (1, 0.0, 0.0),
    (2, 0.0, 0.0),
    (3, 0.0, 10.0),
    (5, 0.0, 30.0),
    (1, 25.0, 0.0),
    // 格子より先（帯の知らせの遠い列）は最後の列を見せ、落ちない
    (60, 0.0, 30.0),
  ]
  for c in cases {
    assert_eq(
      scroll_to_show(axis, 1, c.0, 30.0, c.1),
      c.2,
      msg=@debug.to_string(c),
    )
  }
}

///|
test "scroll_to_keep: 帯が変わる前に見えていた行は見えるままにし、見えていなかった行では動かさない" {
  let axis = Axis::new([10.0, 10.0, 10.0, 10.0, 10.0, 10.0])
  // 固定 1 本（10px）。(行, 変わった後の長さ, 変わった長さ, 今のスクロール, 期待)
  let cases : Array[(Int32, Double, Double, Double, Double)] = [
    // 帯が 20px 高くなり、下の端で見えていた行 5 が隠れる。見える所まで戻す
    (5, 30.0, 20.0, 10.0, 30.0),
    // 前も後も見えている
    (2, 30.0, 20.0, 0.0, 0.0),
    // 前から見えていない（人がよそへスクロールした）
    (5, 30.0, 20.0, 0.0, 0.0),
    // 固定した行はスクロールに依らず見える
    (0, 30.0, 20.0, 25.0, 25.0),
    // 帯が低くなれば、見えていた行は見えたまま
    (3, 50.0, -20.0, 10.0, 10.0),
  ]
  for c in cases {
    assert_eq(
      scroll_to_keep(axis, 1, c.0, c.1, c.2, c.3),
      c.4,
      msg=@debug.to_string(c),
    )
  }
}

///|
/// 返事の形（POST /api/set の written）。
fn reply_of(cells : Array[(String, String, String)]) -> Json {
  let written = cells.map(c => {
    let j : Json = {
      "at": Json::string(c.0),
      "before": @json.parse(c.1),
      "after": @json.parse(c.2),
    }
    j
  }) catch {
    _ => []
  }
  { "version": 7, "sheet": "S", "written": Json::array(written), "skipped": [] }
}

///|
test "revert_request: before を after の expect 付きで、書き込みの版を undoes に入れて送る。やり直しも同じ形" {
  let step = step_of_reply(
    SetApi,
    reply_of([
      ("A1", "{\"value\":1}", "{\"formula\":\"B1\"}"),
      ("A2", "{\"value\":null}", "{\"value\":\"x\"}"),
    ]),
  ).unwrap()
  assert_eq(
    revert_request(step).stringify(),
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"value\":1,\"expect\":{\"formula\":\"B1\"}},{\"at\":\"A2\",\"value\":null,\"expect\":{\"value\":\"x\"}}],\"undoes\":7}",
  )
  // 戻した返事（before と after が入れ替わる）を戻すと、やり直しになる
  let undone = step_of_reply(
    SetApi,
    reply_of([("A1", "{\"formula\":\"B1\"}", "{\"value\":1}")]),
  ).unwrap()
  assert_eq(
    revert_request(undone).stringify(),
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"formula\":\"B1\",\"expect\":{\"value\":1}}],\"undoes\":7}",
  )
  assert_true(step_of_reply(SetApi, reply_of([])) is None)
}

///|
test "History: 新しく書くとやり直しの列を消し、やり直しでは消さない" {
  let step = (at : String) => {
    write_of(
      "S",
      [
        {
          at: @core.CellRef::parse(at).unwrap(),
          before: Value(Empty),
          after: Value(Empty),
          style_before: None,
          style_after: None,
          before_kind: None,
        },
      ],
      fit=None,
    )
  }
  let h : History = { undo: [], redo: [], }
  h.wrote(step("A1"))
  h.undone(h.undo.pop().unwrap())
  assert_eq(h.redo.length(), 1)
  h.redone(h.redo.pop().unwrap())
  assert_eq((h.undo.length(), h.redo.length()), (1, 0))
  h.undone(h.undo.pop().unwrap())
  h.wrote(step("B1"))
  assert_eq((h.undo.length(), h.redo.length()), (1, 0))
}

///|
test "history_buttons: 帯の元に戻すとやり直すは、それぞれの列に歩があれば押せる" {
  let step = Step::Format(sheet="S", restyled=[])
  let h : History = { undo: [], redo: [], }
  assert_eq(history_buttons(h), (false, false))
  h.wrote(step)
  assert_eq(history_buttons(h), (true, false))
  h.undone(h.undo.pop().unwrap())
  assert_eq(history_buttons(h), (false, true))
  h.wrote(step)
  // 新しく書くとやり直しの列は消える
  assert_eq(history_buttons(h), (true, false))
}

///|
test "skipped_text: 書かなかったセルを理由ごとにまとめる" {
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  // (名前, 返事, 文)
  let cases : Array[(String, String, String)] = [
    ("無い", "{\"skipped\":[]}", ""),
    ("返事でない", "null", ""),
    (
      "ほかで変わった", "{\"skipped\":[{\"at\":\"A1\",\"why\":\"changed\"},{\"at\":\"B2\",\"why\":\"changed\"}]}",
      "ほかで変わったので、変えなかったセル: A1、B2",
    ),
    (
      "ほかで変わったセルは今の中身を言う", "{\"skipped\":[{\"at\":\"B3\",\"why\":\"changed\",\"now\":{\"formula\":\"A1+2\"}},{\"at\":\"C3\",\"why\":\"changed\",\"now\":{\"value\":null}}]}",
      "ほかで変わったので、変えなかったセル: B3（今は =A1+2）、C3（今は 空）",
    ),
    (
      "3 セルまでは全部挙げる", "{\"skipped\":[{\"at\":\"A1\",\"why\":\"merged\"},{\"at\":\"A2\",\"why\":\"merged\"},{\"at\":\"A3\",\"why\":\"merged\"}]}",
      "結合したセルの中なので、書かなかったセル: A1、A2、A3",
    ),
    (
      "4 セルからは 3 セルと残りの数", "{\"skipped\":[{\"at\":\"A1\",\"why\":\"merged\"},{\"at\":\"A2\",\"why\":\"merged\"},{\"at\":\"A3\",\"why\":\"merged\"},{\"at\":\"A4\",\"why\":\"merged\"}]}",
      "結合したセルの中なので、書かなかったセル: A1、A2、A3 ほか 1 セル",
    ),
    (
      "理由が混ざる", "{\"skipped\":[{\"at\":\"C8\",\"why\":\"merged\"},{\"at\":\"A1\",\"why\":\"changed\"},{\"at\":\"E1\",\"why\":\"array\"}]}",
      "ほかで変わったので、変えなかったセル: A1。結合したセルの中なので、書かなかったセル: C8。配列数式の範囲なので、書かなかったセル: E1",
    ),
    (
      "知らない理由は message を添える", "{\"skipped\":[{\"at\":\"A1\",\"why\":\"invalid\",\"message\":\"style 9 が書式の表に無い\"}]}",
      "書けなかったセル: A1（style 9 が書式の表に無い）",
    ),
  ]
  for c in cases {
    assert_eq(skipped_text(parse(c.1)), c.2, msg=c.0)
  }
}

///|
test "selection_range: 2 つの角の長方形を、重なる結合の全体まで広げる" {
  // B2:C3 と E2:E5 が結合
  let merges : Array[Merge] = [
    { r0: 1, c0: 1, r1: 2, c1: 2, },
    { r0: 1, c0: 4, r1: 4, c1: 4, },
  ]
  // (選んだセル, 動く角, 期待する範囲, 番地)
  let cases : Array[((Int32, Int32), (Int32, Int32), Merge, String)] = [
    ((0, 0), (0, 0), { r0: 0, c0: 0, r1: 0, c1: 0, }, "A1"),
    ((3, 3), (0, 0), { r0: 0, c0: 0, r1: 3, c1: 3, }, "A1:D4"),
    // 結合の一部に掛かると、結合の全体まで広げる
    ((0, 0), (1, 1), { r0: 0, c0: 0, r1: 2, c1: 2, }, "A1:C3"),
    // 広げた先で別の結合に掛かれば、それも入れる
    ((2, 2), (2, 4), { r0: 1, c0: 1, r1: 4, c1: 4, }, "B2:E5"),
    // 結合 1 つだけなら番地は左上
    ((1, 1), (2, 2), { r0: 1, c0: 1, r1: 2, c1: 2, }, "B2"),
  ]
  for i, c in cases {
    let m = selection_range(merges, c.0.0, c.0.1, c.1.0, c.1.1)
    assert_eq(m, c.2, msg="case \{i}")
    assert_eq(range_address(merges, m, 100, 26), c.3, msg="case \{i}")
  }
}

///|
test "range_address: 行を丸ごと選べば 3:5、列なら C:E、全部なら範囲の形" {
  // 格子は 100 行 × 26 列。B2:C3 が結合
  let merges : Array[Merge] = [{ r0: 1, c0: 1, r1: 2, c1: 2, }]
  // (名前, 範囲, 番地)
  let cases : Array[(String, Merge, String)] = [
    ("行 1 本", { r0: 2, c0: 0, r1: 2, c1: 25, }, "3:3"),
    ("行いくつか", { r0: 2, c0: 0, r1: 4, c1: 25, }, "3:5"),
    ("列 1 本", { r0: 0, c0: 2, r1: 99, c1: 2, }, "C:C"),
    ("列いくつか", { r0: 0, c0: 2, r1: 99, c1: 4, }, "C:E"),
    ("最後の列", { r0: 0, c0: 25, r1: 99, c1: 25, }, "Z:Z"),
    ("全部", { r0: 0, c0: 0, r1: 99, c1: 25, }, "A1:Z100"),
    ("右端の手前まで", { r0: 2, c0: 0, r1: 2, c1: 24, }, "A3:Y3"),
    ("左端から始まらない", { r0: 2, c0: 1, r1: 2, c1: 25, }, "B3:Z3"),
    ("結合 1 つ", { r0: 1, c0: 1, r1: 2, c1: 2, }, "B2"),
  ]
  for c in cases {
    assert_eq(range_address(merges, c.1, 100, 26), c.2, msg=c.0)
  }
}

///|
fn step_at(sheet : String, rows : Array[Int32]) -> Step {
  write_of(
    sheet,
    rows.map(r => {
      at: { row: r, col: 0, },
      before: Value(Empty),
      after: Value(Empty),
      style_before: None,
      style_after: None,
      before_kind: None,
    }),
    fit=None,
  )
}

///|
/// 1 歩ごとの (シート, 変えたセルの行)。
fn step_rows(list : Array[Step]) -> Array[(String, Array[Int32])] {
  list.map(s => {
    match s {
      Write(w) => (w.sheet, w.written.map(x => x.at.row))
      Format(sheet~, restyled~) => (sheet, restyled.map(r => r.at.row))
      Move(b) => (b.mv.from_sheet, [b.mv.from.start.row])
      Filter(sheet~, ..) => (sheet, [])
      Sort(b) => (b.sheet, [b.range.start.row])
      Lines(l) => (l.sheet, [])
    }
  })
}

///|
test "History::shift_lines: 同じシートの番地をずらし、消えた行を書いた 1 歩は捨てる" {
  // 元に戻すの列は、S の 2 行目と 3 行目、S の 4 行目、T の 3 行目を書いた 3 歩。やり直すの列は S の 1 行目
  // (名前, 編集, 元に戻すの列の期待, やり直すの列の期待, 捨てた歩の数)
  let cases : Array[
    (
      String,
      @core.LineEdit,
      Array[(String, Array[Int32])],
      Array[(String, Array[Int32])],
      Int32,
    ),
  ] = [
    (
      "3 行目に 3 行足すと、3 行目から下が 3 つ下がる",
      Insert(axis=Rows, at=2, count=3, across=Whole),
      [("S", [1, 5]), ("S", [6]), ("T", [2])],
      [("S", [0])],
      0,
    ),
    (
      "3 行目から 2 行消すと、そこを書いた 1 歩は一部でも捨てる",
      Delete(axis=Rows, at=2, count=2, across=Whole),
      [("T", [2])],
      [("S", [0])],
      2,
    ),
    (
      "1 行目を消すと、下の行が上がり、1 行目を書いたやり直しは捨てる",
      Delete(axis=Rows, at=0, count=1, across=Whole),
      [("S", [0, 1]), ("S", [2]), ("T", [2])],
      [],
      1,
    ),
  ]
  for c in cases {
    let h : History = {
      undo: [step_at("S", [1, 2]), step_at("S", [3]), step_at("T", [2])],
      redo: [step_at("S", [0])],
    }
    assert_eq(h.shift_lines("S", c.1), c.4, msg=c.0)
    assert_eq(step_rows(h.undo), c.2, msg=c.0)
    assert_eq(step_rows(h.redo), c.3, msg=c.0)
  }
}

///|
test "shift_selected: ずらし、消えたら消した所の行、シートの外なら最後の行" {
  // (編集, 選んでいた行, 編集の後の行の数, 期待)
  let cases : Array[(@core.LineEdit, Int32, Int32, Int32)] = [
    (Insert(axis=Rows, at=2, count=3, across=Whole), 1, 20, 1),
    (Insert(axis=Rows, at=2, count=3, across=Whole), 2, 20, 5),
    (Delete(axis=Rows, at=2, count=2, across=Whole), 5, 20, 3),
    (Delete(axis=Rows, at=2, count=2, across=Whole), 3, 20, 2),
    (Delete(axis=Rows, at=8, count=2, across=Whole), 9, 8, 7),
  ]
  for i, c in cases {
    assert_eq(shift_selected(c.0, c.1, c.2), c.3, msg="case \{i}")
  }
}

///|
test "History::shift_lines: 戻す中身の式の参照も書き換える。ほかのシートの式も、編集したシートを指していれば" {
  let w = fn(
    row : Int32,
    before : @view.Entry,
    after : @view.Entry,
  ) -> @view.Written {
    {
      at: { row, col: 0, },
      before,
      after,
      style_before: None,
      style_after: None,
      before_kind: None,
    }
  }
  let h : History = {
    undo: [
      // S の A5 の =A1 を 3 に変えた
      write_of("S", [w(4, Formula("A1"), Value(Number(3.0)))], fit=None),
      // T の A1 に =S!A2 を書いた
      write_of("T", [w(0, Value(Empty), Formula("S!A2"))], fit=None),
      // T の A2 の =A1 は T の中だけを指す
      write_of("T", [w(1, Formula("A1"), Value(Empty))], fit=None),
    ],
    redo: [],
  }
  h.shift_lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)) |> ignore
  let got = h.undo.map(s => {
    let x = written_of(s)[0]
    (sheet_of(s), x.at.row, x.before, x.after)
  })
  assert_eq(got, [
    ("S", 5, Formula("A2"), Value(Number(3.0))),
    ("T", 0, Value(Empty), Formula("S!A3")),
    ("T", 1, Formula("A1"), Value(Empty)),
  ])
}

///|
test "PointerKind::of_code: setup_editing の番号を読み、知らない番号は None" {
  let cases : Array[(Int32, PointerKind?)] = [
    (0, Some(Press)),
    (1, Some(Double)),
    (2, Some(ShiftPress)),
    (3, Some(Drag)),
    (4, Some(Release)),
    (5, Some(Hover)),
    (6, Some(LinkPress)),
    (7, None),
    (-1, None),
  ]
  for c in cases {
    assert_eq(PointerKind::of_code(c.0), c.1, msg="\{c.0}")
  }
}

///|
test "History::shift_lines: 列の編集は列をずらし、消えた列を書いた 1 歩は捨てる" {
  let w = fn(col : Int32) -> @view.Written {
    {
      at: { row: 0, col, },
      before: Formula("A1"),
      after: Value(Empty),
      style_before: None,
      style_after: None,
      before_kind: None,
    }
  }
  let h : History = {
    undo: [
      write_of("S", [w(2)], fit=None),
      write_of("S", [w(1)], fit=None),
      write_of("T", [w(1)], fit=None),
    ],
    redo: [],
  }
  assert_eq(
    h.shift_lines("S", Delete(axis=Cols, at=1, count=1, across=Whole)),
    1,
  )
  let got = h.undo.map(s => {
    let x = written_of(s)[0]
    (sheet_of(s), x.at.col, x.before)
  })
  // S の C1 は B1 へ。B1 を書いた 1 歩は消える。T は T の A1 を指す式なので変わらない
  assert_eq(got, [("S", 1, Formula("A1")), ("T", 1, Formula("A1"))])
}

///|
test "next_in_range: Enter は列の中を下へ、Tab は行の中を右へ回り、非表示と結合の中を飛ばす" {
  // 行 4 本（3 本目は非表示）、列 4 本。C1:D2 が結合
  let rows = Axis::new([20.0, 20.0, 0.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 64.0])
  let merges : Array[Merge] = [{ r0: 0, c0: 2, r1: 1, c1: 3, }]
  let ab : Merge = { r0: 0, c0: 0, r1: 3, c1: 1, } // A1:B4
  let ad : Merge = { r0: 0, c0: 0, r1: 1, c1: 3, } // A1:D2
  // (名前, 範囲, 打つ先, 向き, 期待)
  let cases : Array[
    (String, Merge, (Int32, Int32), (Int32, Int32), (Int32, Int32)?),
  ] = [
    ("Enter は下へ", ab, (0, 0), (1, 0), Some((1, 0))),
    ("非表示の行を飛ばす", ab, (1, 0), (1, 0), Some((3, 0))),
    (
      "下の端を越えたら次の列の上へ",
      ab,
      (3, 0),
      (1, 0),
      Some((0, 1)),
    ),
    (
      "最後のセルの次は最初のセル",
      ab,
      (3, 1),
      (1, 0),
      Some((0, 0)),
    ),
    ("Shift+Enter は逆へ回る", ab, (0, 0), (-1, 0), Some((3, 1))),
    ("Tab は右へ、端で次の行へ", ab, (0, 1), (0, 1), Some((1, 0))),
    (
      "Shift+Tab は左へ、端で前の行へ",
      ab,
      (1, 0),
      (0, -1),
      Some((0, 1)),
    ),
    (
      "結合の左上に止まり、中は飛ばす",
      ad,
      (0, 1),
      (0, 1),
      Some((0, 2)),
    ),
    (
      "結合の中を飛ばして次の行へ",
      ad,
      (0, 2),
      (0, 1),
      Some((1, 0)),
    ),
    (
      "Enter で結合の下の段を飛ばす",
      ad,
      (1, 1),
      (1, 0),
      Some((0, 2)),
    ),
    // 3 行目は非表示なので、3:4 行目の範囲で送れるのは 4 行目だけ。1 周して元のセルに戻る
    (
      "ほかが全部飛ばされるなら動かない",
      { r0: 2, c0: 0, r1: 3, c1: 0, },
      (3, 0),
      (1, 0),
      Some((3, 0)),
    ),
    (
      "1 つのセルの範囲は None",
      { r0: 0, c0: 0, r1: 0, c1: 0, },
      (0, 0),
      (1, 0),
      None,
    ),
    ("1 つの結合の範囲は None", merges[0], (0, 2), (1, 0), None),
  ]
  for c in cases {
    assert_eq(
      next_in_range(rows, cols, merges, c.1, rc(c.2.0, c.2.1), c.3.0, c.3.1),
      c.4.map(p => rc(p.0, p.1)),
      msg=c.0,
    )
  }
}

///|
/// 書き込みの 1 歩の written。書式の 1 歩なら空。
fn written_of(s : Step) -> Array[@view.Written] {
  match s {
    Write(w) => w.written
    Format(..) | Move(_) | Filter(..) | Sort(_) | Lines(_) => []
  }
}

///|
test "書式の 1 歩: 返事から作り、restore で戻し、戻した返事はやり直しになる" {
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  let reply = parse(
    "{\"version\":3,\"sheet\":\"S\",\"range\":\"A1:B1\",\"formatted\":[{\"at\":\"A1\",\"style_before\":0,\"style_after\":5},{\"at\":\"B1\",\"style_before\":2,\"style_after\":6}],\"skipped\":[],\"cells\":[]}",
  )
  let step = step_of_reply(FormatApi, reply).unwrap()
  assert_eq(step.api().route(), Format)
  assert_eq(
    revert_request(step).stringify(),
    "{\"sheet\":\"S\",\"restore\":[{\"at\":\"A1\",\"style\":0,\"expect\":5},{\"at\":\"B1\",\"style\":2,\"expect\":6}]}",
  )
  // 戻した返事（前と後が入れ替わる）から作った 1 歩を戻すと、やり直しになる
  let undone = step_of_reply(
    FormatApi,
    parse(
      "{\"sheet\":\"S\",\"formatted\":[{\"at\":\"A1\",\"style_before\":5,\"style_after\":0}]}",
    ),
  ).unwrap()
  assert_eq(
    revert_request(undone).stringify(),
    "{\"sheet\":\"S\",\"restore\":[{\"at\":\"A1\",\"style\":5,\"expect\":0}]}",
  )
  // (名前, 返事) 1 歩にならない返事
  let cases : Array[(String, String)] = [
    ("何も変わらない", "{\"sheet\":\"S\",\"formatted\":[]}"),
    (
      "番地が読めない", "{\"sheet\":\"S\",\"formatted\":[{\"at\":\"?\",\"style_before\":0,\"style_after\":1}]}",
    ),
    (
      "番号が無い", "{\"sheet\":\"S\",\"formatted\":[{\"at\":\"A1\",\"style_before\":0}]}",
    ),
    (
      "シートが無い", "{\"formatted\":[{\"at\":\"A1\",\"style_before\":0,\"style_after\":1}]}",
    ),
  ]
  for c in cases {
    assert_true(step_of_reply(FormatApi, parse(c.1)) is None, msg=c.0)
  }
}

///|
test "History::shift_lines: 書式の 1 歩も番地をずらし、消えた行を含む 1 歩は捨てる" {
  let f = (sheet : String, rows : Array[Int32]) => {
    Step::Format(
      sheet~,
      restyled=rows.map(r => { at: { row: r, col: 0, }, before: 0, after: 1, }),
    )
  }
  let h : History = {
    undo: [f("S", [1, 2]), step_at("S", [3]), f("S", [5]), f("T", [2])],
    redo: [],
  }
  assert_eq(
    h.shift_lines("S", Delete(axis=Rows, at=2, count=1, across=Whole)),
    1,
  )
  assert_eq(step_rows(h.undo), [("S", [2]), ("S", [4]), ("T", [2])])
  assert_true(h.undo[1] is Format(..))
}

///|
test "format_patch: 操作を書式の差分にし、太字と揃えは打つ先の今の書式から決める" {
  let none : @core.FormatPatch = {
    num_fmt: None,
    bold: None,
    fill: None,
    horizontal: None,
    wrap: None,
  }
  let plain : FormatState = {
    bold: false,
    fill: None,
    align: Some(General),
    num_fmt: Some("General"),
  }
  let cases : Array[(String, FormatAction, FormatState?, @core.FormatPatch)] = [
    (
      "太字でないセルで切り替えると付ける",
      ToggleBold,
      Some(plain),
      { ..none, bold: Some(true), },
    ),
    (
      "太字のセルで切り替えると外す",
      ToggleBold,
      Some({ ..plain, bold: true, }),
      { ..none, bold: Some(false), },
    ),
    (
      "書式が届く前の切り替えは付ける",
      ToggleBold,
      None,
      { ..none, bold: Some(true), },
    ),
    (
      "塗りを外す",
      Fill(ClearFill),
      Some(plain),
      { ..none, fill: Some(ClearFill), },
    ),
    (
      "標準のセルを中央に揃える",
      Align(Center),
      Some(plain),
      { ..none, horizontal: Some(Center), },
    ),
    (
      "左のセルを中央に揃える",
      Align(Center),
      Some({ ..plain, align: Some(Left), }),
      { ..none, horizontal: Some(Center), },
    ),
    (
      "中央のセルでもう一度中央を押すと標準に戻す",
      Align(Center),
      Some({ ..plain, align: Some(Center), }),
      { ..none, horizontal: Some(General), },
    ),
    (
      "帯に無い揃えのセルは押した揃えにする",
      Align(Left),
      Some({ ..plain, align: None, }),
      { ..none, horizontal: Some(Left), },
    ),
    (
      "書式が届く前の揃えは押した揃えにする",
      Align(Right),
      None,
      { ..none, horizontal: Some(Right), },
    ),
    (
      "表示の形式",
      NumFmt("0.00"),
      Some(plain),
      { ..none, num_fmt: Some(@core.NumFmtSpec::Code("0.00")), },
    ),
    (
      "罫線は差分に入れない（本文の border で送る）",
      Border({ op: All, line: Thin, }),
      Some(plain),
      none,
    ),
  ]
  for c in cases {
    assert_eq(format_patch(c.1, c.2), c.3, msg=c.0)
  }
}

///|
test "FormatAction::parse: 帯のボタンの綴りを読み、読めないものは None" {
  let cases : Array[(String, String, FormatAction?)] = [
    ("bold", "", Some(ToggleBold)),
    ("fill", "#fff2cc", Some(Fill(SolidFill(Rgb(0xFFFFF2CC))))),
    ("fill", "none", Some(Fill(ClearFill))),
    ("fill", "red", None),
    ("align", "center", Some(Align(Center))),
    ("align", "justify", None),
    ("num", "0.00", Some(NumFmt("0.00"))),
    ("num", "", None),
    ("italic", "", None),
    ("border", "bottom thin", Some(Border({ op: Bottom, line: Thin, }))),
    ("border", "outside medium", Some(Border({ op: Outside, line: Medium, }))),
    ("border", "none thin", Some(Border({ op: NoBorder, line: Thin, }))),
    ("border", "diagonal thin", None),
    ("border", "bottom thick", None),
    ("border", "bottom", None),
    ("border", "", None),
  ]
  for c in cases {
    assert_eq(FormatAction::parse(c.0, c.1), c.2, msg="\{c.0} \{c.1}")
  }
}

///|
test "border_items: 罫線のメニューの項目の arg は、同じ罫線として読み戻せる" {
  assert_eq(border_items.map(b => border_arg(b.1)), [
    "bottom thin", "top thin", "left thin", "right thin", "outside thin", "all thin",
    "outside medium", "none thin",
  ])
  for b in border_items {
    assert_eq(
      FormatAction::parse("border", border_arg(b.1)),
      Some(Border(b.1)),
      msg=b.0,
    )
  }
}

///|
test "FormatState::of_reply: /api/cell の format を読む" {
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  let cases : Array[(String, String, FormatState?)] = [
    (
      "太字で塗りで中央",
      "{\"input\":\"x\",\"format\":{\"bold\":true,\"fill\":\"#FFFF00\",\"align\":\"center\",\"num_fmt\":\"0.00\"}}",
      Some({
        bold: true,
        fill: Some("#FFFF00"),
        align: Some(Center),
        num_fmt: Some("0.00"),
      }),
    ),
    (
      "塗りなしで標準",
      "{\"format\":{\"bold\":false,\"fill\":null,\"align\":\"general\",\"num_fmt\":null}}",
      Some({ bold: false, fill: None, align: Some(General), num_fmt: None, }),
    ),
    (
      "帯に無い揃え",
      "{\"format\":{\"bold\":false,\"fill\":null,\"align\":null}}",
      Some({ bold: false, fill: None, align: None, num_fmt: None, }),
    ),
    ("format が無い（古いサーバー）", "{\"input\":\"x\"}", None),
    ("bold が無い", "{\"format\":{\"fill\":null}}", None),
  ]
  for c in cases {
    assert_eq(FormatState::of_reply(parse(c.1)), c.2, msg=c.0)
  }
}

///|
test "decimals_step: 打つ先の形式から次の形式を決め、変えられないときと分からないときを分ける" {
  let plain : FormatState = {
    bold: false,
    fill: None,
    align: Some(General),
    num_fmt: Some("General"),
  }
  let fmt_of = (code : String) => Some({ ..plain, num_fmt: Some(code), })
  // (名前, 打つ先の書式, 増やすか, 見えている文字, 期待)
  let cases : Array[(String, FormatState?, Bool, String, DecimalsStep)] = [
    ("小数の桁を増やす", fmt_of("0.00"), true, "1.50", Next("0.000")),
    (
      "標準のセルは見えている文字から",
      Some(plain),
      true,
      "12",
      Next("0.0"),
    ),
    ("小数の無い形式は減らさない", fmt_of("0"), false, "3", Fixed),
    ("日付は変えない", fmt_of("yyyy/mm/dd"), true, "2026/12/06", Fixed),
    ("書式が届く前", None, true, "1.5", Unknown),
    (
      "形式の文字が分からない",
      Some({ ..plain, num_fmt: None, }),
      true,
      "1.5",
      Unknown,
    ),
  ]
  for c in cases {
    assert_eq(decimals_step(c.1, c.2, c.3), c.4, msg=c.0)
  }
}

///|
test "num_fmt_name: メニューの項目と同じ形式はその名前、ほかは None" {
  let cases : Array[(String?, String?)] = [
    (Some("\"¥\"#,##0"), Some("通貨")),
    (Some("h:mm"), Some("時刻")),
    (Some("#,##0.00"), Some("小数2桁")),
    (Some("General"), Some("標準")),
    (Some("0.000"), None),
    (None, None),
  ]
  for c in cases {
    assert_eq(num_fmt_name(c.0), c.1, msg=c.0.unwrap_or("None"))
  }
  // メニューの書式はどれも読める
  for n in num_fmt_items {
    assert_true(@core.NumFmt::parse(n.1) is Ok(_), msg=n.0)
  }
}

///|
test "fill_label: 見本の色は名前で、ほかの色は番号で言う" {
  assert_eq(fill_label(None), "塗りの色、今は塗りなし")
  assert_eq(fill_label(Some("#fff2cc")), "塗りの色、今は薄い黄")
  assert_eq(fill_label(Some("#123456")), "塗りの色、今は #123456")
}

///|
/// 1 歩のシート。
fn sheet_of(s : Step) -> String {
  match s {
    Write(w) => w.sheet
    Format(sheet~, ..) | Filter(sheet~, ..) => sheet
    Move(b) => b.mv.from_sheet
    Sort(b) => b.sheet
    Lines(l) => l.sheet
  }
}

///|
test "group_digits: 3 桁ごとに区切る" {
  let cases : Array[(Int32, String)] = [
    (0, "0"),
    (999, "999"),
    (1000, "1,000"),
    (65536, "65,536"),
    (1234567, "1,234,567"),
  ]
  for c in cases {
    assert_eq(group_digits(c.0), c.1)
  }
}

///|
test "format_refusal と dropped_steps_text: 帯に出す断りと知らせ" {
  assert_eq(format_refusal(true), None)
  assert_true(format_refusal(false) is Some(_))
  assert_eq(dropped_steps_text(0), None)
  assert_eq(
    dropped_steps_text(3),
    Some(
      "ほかで行、列、範囲かシートが動いたので、その前に行った 3 件の操作を元に戻せなくなった",
    ),
  )
}

///|
/// 移動の返事。undo は S の D1:D2 を A1 へ戻す本文で、D1 を上書きする前の中身を expect に持つ。
fn move_reply(undo : String) -> Json {
  @json.parse(
    "{\"version\":4,\"sheet\":\"S\",\"from\":\"A1:A2\",\"to_sheet\":\"S\",\"to\":\"D1:D2\",\"changed\":2,\"undo\":" +
    undo +
    "}",
  ) catch {
    _ => Json::null()
  }
}

///|
test "移動の 1 歩: 返事の undo から作り、戻すときはそのまま送る" {
  let undo = "{\"sheet\":\"S\",\"from\":\"D1:D2\",\"to\":\"A1\",\"expect\":[{\"at\":\"A1\",\"value\":7}],\"moved\":4}"
  guard step_of_reply(MoveApi, move_reply(undo)) is Some(Move(b) as step) else {
    fail("移動の 1 歩にならなかった")
  }
  assert_eq(b.mv.from.to_a1(), "D1:D2")
  assert_eq(b.mv.to.to_a1(), "A1")
  let sent = revert_request(step)
  guard @view.parse_move_body(sent) is Ok(back) else {
    fail("送る本文を読めなかった")
  }
  assert_eq(back, b)
  assert_eq(sent.stringify().contains("\"expect\""), true)
  assert_eq(back.moved, Some(4))
  // やり直しの返事（MoveBackApi で送った返事）からも 1 歩になる
  assert_eq(step_of_reply(MoveBackApi, move_reply(undo)) is Some(Move(_)), true)
}

///|
test "移動の 1 歩: 元と同じ所への移動（undo が null）は積まない" {
  assert_eq(step_of_reply(MoveApi, move_reply("null")) is None, true)
}

///|
test "移動の断り: 動かすときと戻すときで文を分け、サーバーの理由を付ける" {
  assert_eq(
    MoveApi.fail_text(409, "理由"),
    "動かせなかった（409）: 理由。もう一度切り取ってから貼る",
  )
  assert_eq(
    MoveBackApi.fail_text(409, "理由"),
    "移動を戻せなかった（409）: 理由",
  )
  // 移動の 1 歩は、戻すときに MoveBackApi で送る
  assert_eq(move_step("S").api() is MoveBackApi, true)
}

///|
/// S の A1 を T の B1 へ動かした 1 歩を戻す本文（restore で R に書く）。
fn move_step(restore_sheet : String) -> Step {
  Move({
    mv: {
      from_sheet: "T",
      from: { start: { row: 0, col: 1, }, end: { row: 0, col: 1, }, },
      to_sheet: "S",
      to: { row: 0, col: 0, },
    },
    restore: [
      (
        restore_sheet,
        {
          at: { row: 0, col: 0, },
          entry: Value(Empty),
          expect: None,
          style: None,
          kind: None,
        },
      ),
    ],
    expect: None,
    moved: None,
    base: None,
    undoes: None,
  })
}

///|
test "移動の 1 歩: 行かシートの編集が触れるシートなら捨て、触れなければ残す" {
  // (名前, restore のシート, 編集, 残るか)
  let line : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  let cases : Array[(String, String, (History) -> Int32, Bool)] = [
    ("行: 元のシート", "S", h => h.shift_lines("T", line), false),
    ("行: 先のシート", "S", h => h.shift_lines("S", line), false),
    ("行: restore のシート", "R", h => h.shift_lines("R", line), false),
    ("行: 関わらないシート", "S", h => h.shift_lines("U", line), true),
    (
      "名前の変更: 先のシート",
      "S",
      h => h.apply_sheet_edit(Rename(from="S", to="S2"), sheets=[]),
      false,
    ),
    (
      "削除: 元のシート",
      "S",
      h => h.apply_sheet_edit(Delete(name="T"), sheets=[]),
      false,
    ),
    (
      "名前の変更: 関わらないシート",
      "S",
      h => h.apply_sheet_edit(Rename(from="U", to="U2"), sheets=[]),
      true,
    ),
    ("足す", "S", h => h.apply_sheet_edit(Add(name="S"), sheets=[]), true),
  ]
  for c in cases {
    let h : History = { undo: [move_step(c.1)], redo: [move_step(c.1)], }
    let dropped = (c.2)(h)
    assert_eq(h.undo.length() == 1, c.3, msg=c.0)
    assert_eq(h.redo.length() == 1, c.3, msg=c.0)
    assert_eq(dropped, if c.3 { 0 } else { 2 }, msg=c.0)
  }
}

///|
test "フィルターの 1 歩: 返事の before に sheet を足して戻し、変わらない送り直しは積まない" {
  let reply : Json = {
    "version": 4,
    "sheet": "S",
    "filter": {
      "range": "A1:B9",
      "columns": [{ "col": "A", "values": ["x"], "blank": false }],
    },
    "rows": [{ "at": 2, "count": 1, "hidden": true }],
    "before": {
      "filter": null,
      "rows": [{ "at": 2, "count": 1, "hidden": false }],
    },
  }
  let step = step_of_reply(FilterApi, reply).unwrap()
  assert_eq(step.api().route(), AutoFilter)
  assert_eq(revert_request(step), {
    "filter": null,
    "rows": [{ "at": 2, "count": 1, "hidden": false }],
    "sheet": "S",
  })
  let same : Json = {
    "version": 4,
    "sheet": "S",
    "filter": null,
    "rows": [],
    "before": { "filter": null, "rows": [] },
  }
  assert_true(step_of_reply(FilterApi, same) is None)
}

///|
test "並べ替えの 1 歩: 返事の undo をそのまま送り、undo が null なら積まない" {
  let undo : Json = {
    "sheet": "S",
    "range": "A2:B4",
    "rows": [3, 2, 4],
    "base": 7,
  }
  let step = step_of_reply(SortApi, { "version": 7, "sheet": "S", "undo": undo }).unwrap()
  assert_eq(step.api().route(), Sort)
  assert_eq(revert_request(step), {
    "sheet": "S",
    "range": "A2:B4",
    "rows": [3, 2, 4],
    "base": 7,
  })
  assert_true(step_of_reply(SortApi, { "version": 7, "undo": null }) is None)
}

///|
test "line_step_of_reply: 挿入と削除は返事の undo を逆の口へ、隠すは before を 1 つずつ、大きさは before の並びを 1 つの本文で戻し、戻せない削除は歩にしない" {
  let ins = line_step_of_reply(
    @view.Route::Lines(Rows, Insert),
    { "sheet": "S", "at": 2, "count": 3 },
    {
      "version": 5,
      "sheet": "S",
      "edit": { "axis": "rows", "kind": "insert", "at": 2, "count": 3 },
      "undo": { "sheet": "S", "at": 2, "count": 3, "base": 5 },
    },
  ).unwrap()
  assert_eq(ins.undo, [
    (
      @view.Route::Lines(Rows, Delete),
      { "sheet": "S", "at": 2, "count": 3, "base": 5 },
    ),
  ])
  assert_eq(ins.redo, [
    (
      @view.Route::Lines(Rows, Insert),
      { "sheet": "S", "at": 2, "count": 3, "base": 5 },
    ),
  ])
  let del = line_step_of_reply(
    @view.Route::Lines(Cols, Delete),
    { "sheet": "S", "at": 1, "count": 2 },
    {
      "version": 7,
      "sheet": "S",
      "edit": { "axis": "cols", "kind": "delete", "at": 1, "count": 2 },
      "undo": { "sheet": "S", "at": 1, "count": 2, "base": 7, "deleted": 7 },
    },
  ).unwrap()
  assert_eq(del.undo, [
    (
      @view.Route::Lines(Cols, Insert),
      { "sheet": "S", "at": 1, "count": 2, "base": 7, "deleted": 7 },
    ),
  ])
  assert_eq(del.redo, [
    (
      @view.Route::Lines(Cols, Delete),
      { "sheet": "S", "at": 1, "count": 2, "base": 7 },
    ),
  ])
  let blocked = line_step_of_reply(
    @view.Route::Lines(Rows, Delete),
    { "sheet": "S", "at": 2 },
    {
      "version": 5,
      "sheet": "S",
      "edit": { "axis": "rows", "kind": "delete", "at": 2, "count": 1 },
      "undo": null,
    },
  )
  assert_true(blocked is None)
  let hid = line_step_of_reply(
    @view.Route::Hidden(Rows),
    { "sheet": "S", "at": 1, "count": 3, "hidden": true },
    {
      "version": 6,
      "sheet": "S",
      "before": [
        { "at": 1, "count": 1, "hidden": false, "expect": true },
        { "at": 2, "count": 2, "hidden": true, "expect": true },
      ],
    },
  ).unwrap()
  assert_eq(hid.undo.map(p => p.1), [
    {
      "at": 1,
      "count": 1,
      "hidden": false,
      "expect": true,
      "sheet": "S",
      "base": 6,
    },
    {
      "at": 2,
      "count": 2,
      "hidden": true,
      "expect": true,
      "sheet": "S",
      "base": 6,
    },
  ])
  assert_true(
    line_step_of_reply(@view.Route::Hidden(Rows), {}, {
      "version": 6,
      "sheet": "S",
      "before": [],
    })
    is None,
  )
  let widths : Json = {
    "sheet": "S",
    "widths": [{ "at": 4, "count": 1, "width": 8 }, { "at": 0, "width": 15 }],
  }
  let before : Json = [
    { "at": 4, "count": 1, "width": 20, "expect": 8 },
    { "at": 0, "count": 1, "width": null, "expect": 15 },
  ]
  let size = line_step_of_reply(@view.Route::Size(Cols), widths, {
    "version": 8,
    "sheet": "S",
    "before": before,
    "skipped": [],
  }).unwrap()
  assert_eq(size.undo, [
    (@view.Route::Size(Cols), { "sheet": "S", "widths": before, "base": 8 }),
  ])
  // 版が本文の base から上がらない（同じ幅の書き直し）なら歩にしない
  assert_true(
    line_step_of_reply(
      @view.Route::Size(Cols),
      { "sheet": "S", "widths": [{ "at": 4, "width": 20 }], "base": 8 },
      { "version": 8, "sheet": "S", "before": before, "skipped": [] },
    )
    is None,
  )
  assert_eq(size.redo, [
    (
      @view.Route::Size(Cols),
      {
        "sheet": "S",
        "widths": [
          { "at": 4, "count": 1, "width": 8 },
          { "at": 0, "width": 15 },
        ],
        "base": 8,
      },
    ),
  ])
}

///|
test "next_line_step: 挿入と削除は最後の返事の undo を逆の本文にし、ほかは base を替え、やり直した削除が戻せなければ None" {
  let del_edit : Json = {
    "axis": "rows",
    "kind": "delete",
    "at": 2,
    "count": 1,
  }
  let ins_edit : Json = {
    "axis": "rows",
    "kind": "insert",
    "at": 2,
    "count": 1,
  }
  let step : LineStep = {
    sheet: "S",
    undo: [
      (
        @view.Route::Lines(Rows, Insert),
        { "sheet": "S", "at": 2, "count": 1, "base": 5, "deleted": 5 },
      ),
    ],
    redo: [
      (
        @view.Route::Lines(Rows, Delete),
        { "sheet": "S", "at": 2, "count": 1, "base": 5 },
      ),
    ],
    layout: 5,
  }
  let hid : LineStep = {
    sheet: "S",
    undo: [
      (
        @view.Route::Hidden(Rows),
        { "sheet": "S", "at": 1, "hidden": false, "base": 3 },
      ),
    ],
    redo: [
      (
        @view.Route::Hidden(Rows),
        { "sheet": "S", "at": 1, "hidden": true, "base": 3 },
      ),
    ],
    layout: 3,
  }
  // (名前, 歩, undo か, 最後の返事の版, 最後の返事, 次の歩の (undo, redo))
  let cases : Array[
    (
      String,
      LineStep,
      Bool,
      Int32,
      Json,
      (Array[(@view.Route, Json)], Array[(@view.Route, Json)])?,
    ),
  ] = [
    (
      "削除を戻すと、redo は挿入の返事の undo（削除）",
      step,
      true,
      6,
      {
        "edit": ins_edit,
        "undo": { "sheet": "S", "at": 2, "count": 1, "base": 6 },
      },
      Some(
        (
          [
            (
              @view.Route::Lines(Rows, Insert),
              { "sheet": "S", "at": 2, "count": 1, "base": 6, "deleted": 5 },
            ),
          ],
          [
            (
              @view.Route::Lines(Rows, Delete),
              { "sheet": "S", "at": 2, "count": 1, "base": 6 },
            ),
          ],
        ),
      ),
    ),
    (
      "削除をやり直すと、undo は新しい控えの版を指す",
      step,
      false,
      7,
      {
        "edit": del_edit,
        "undo": { "sheet": "S", "at": 2, "count": 1, "base": 7, "deleted": 7 },
      },
      Some(
        (
          [
            (
              @view.Route::Lines(Rows, Insert),
              { "sheet": "S", "at": 2, "count": 1, "base": 7, "deleted": 7 },
            ),
          ],
          [
            (
              @view.Route::Lines(Rows, Delete),
              { "sheet": "S", "at": 2, "count": 1, "base": 7 },
            ),
          ],
        ),
      ),
    ),
    (
      "やり直した削除が戻せなければ積まない",
      step,
      false,
      7,
      { "edit": del_edit, "undo": null },
      None,
    ),
    (
      "隠すは base を替える",
      hid,
      true,
      4,
      { "sheet": "S" },
      Some(
        (
          [
            (
              @view.Route::Hidden(Rows),
              { "sheet": "S", "at": 1, "hidden": false, "base": 4 },
            ),
          ],
          [
            (
              @view.Route::Hidden(Rows),
              { "sheet": "S", "at": 1, "hidden": true, "base": 4 },
            ),
          ],
        ),
      ),
    ),
    (
      "隠すをやり直しても、両方の base を替える",
      hid,
      false,
      5,
      { "sheet": "S" },
      Some(
        (
          [
            (
              @view.Route::Hidden(Rows),
              { "sheet": "S", "at": 1, "hidden": false, "base": 5 },
            ),
          ],
          [
            (
              @view.Route::Hidden(Rows),
              { "sheet": "S", "at": 1, "hidden": true, "base": 5 },
            ),
          ],
        ),
      ),
    ),
  ]
  for c in cases {
    assert_eq(
      next_line_step(c.1, c.2, c.3, c.4).map(s => (s.undo, s.redo)),
      c.5,
      msg=c.0,
    )
  }
}

///|
test "delete_blocked と restore_skipped_text: undo が null の削除だけ戻せない、書き戻さなかった数を伝える" {
  let edit = (kind : String) => {
    let j : Json = { "axis": "cols", "kind": kind, "at": 0, "count": 1 }
    j
  }
  assert_eq(
    delete_blocked({
      "edit": edit("delete"),
      "undo": null,
      "undo_blocked": "表に掛かる",
    }),
    Some("この削除は元に戻せない（表に掛かる）"),
  )
  assert_eq(
    delete_blocked({ "edit": edit("delete"), "undo": null }),
    Some("この削除は元に戻せない"),
  )
  assert_eq(delete_blocked({ "edit": edit("insert"), "undo": null }), None)
  assert_eq(delete_blocked({ "edit": edit("delete"), "undo": {} }), None)
  assert_eq(restore_skipped_text({ "restored": { "skipped": [] } }), "")
  assert_eq(
    restore_skipped_text({
      "restored": {
        "skipped": [{ "part": "names" }, { "sheet": "S", "at": "A1" }],
      },
    }),
    "削除を元に戻したが、削除の後にほかで変わった 2 か所（結合、規則、名前、式など）は書き戻さなかった",
  )
}

///|
test "行と列の 1 歩: 行の編集では捨てず（送るときに pop_sendable が決める）、シートの編集では捨てる" {
  let line : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  let step = () => {
    Step::Lines({
      sheet: "S",
      undo: [
        (
          @view.Route::Lines(Rows, Delete),
          { "sheet": "S", "at": 0, "count": 1, "base": 5 },
        ),
      ],
      redo: [
        (
          @view.Route::Lines(Rows, Insert),
          { "sheet": "S", "at": 0, "count": 1, "base": 5 },
        ),
      ],
      layout: 5,
    })
  }
  // (名前, 編集, 残るか)
  let cases : Array[(String, (History) -> Int32, Bool)] = [
    ("同じシートの行の編集", h => h.shift_lines("S", line), true),
    ("ほかのシートの行の編集", h => h.shift_lines("T", line), true),
    // シートの編集は、どのシートのどの編集でも捨てる。代表に、ほかのシートの名前の変更
    (
      "ほかのシートの名前の変更",
      h => h.apply_sheet_edit(Rename(from="U", to="U2"), sheets=[]),
      false,
    ),
  ]
  for c in cases {
    let h : History = { undo: [step()], redo: [step()], }
    let dropped = (c.1)(h)
    assert_eq(h.undo.length() == 1, c.2, msg=c.0)
    assert_eq(dropped, if c.2 { 0 } else { 2 }, msg=c.0)
  }
}

///|
test "pop_sendable: 並びの版が same_rows にあるか、最後の event より後の歩を送り、ほかは捨てる" {
  let lines = (made : Int32) => {
    Step::Lines({ sheet: "S", undo: [], redo: [], layout: made, })
  }
  let sorted = (base : Int32?) => {
    Step::Sort({
      sheet: "S",
      range: @core.Range::parse("A1:B3").unwrap(),
      how: Rows([2, 1, 3]),
      restore: [],
      base,
      undoes: None,
    })
  }
  let moved = (base : Int32?) => {
    match move_step("S") {
      Move(b) => Step::Move({ ..b, base, })
      s => s
    }
  }
  // (名前, 歩, 版 5 で same_rows [5, 2] の event の後に送れるか)
  let cases : Array[(String, Step, Bool)] = [
    ("この版の行の歩", lines(5), true),
    ("event より後に届いた返事の行の歩", lines(6), true),
    // 上の歩を元に戻して、番地がこの歩を作ったときの並びに戻った
    ("same_rows にある前の版の行の歩", lines(2), true),
    ("same_rows に無い前の版の行の歩", lines(4), false),
    ("same_rows にある版の並べ替え", sorted(Some(2)), true),
    ("same_rows に無い版の並べ替え", sorted(Some(4)), false),
    ("版の無い並べ替え", sorted(None), true),
    ("same_rows にある版の移動", moved(Some(2)), true),
    ("same_rows に無い版の移動", moved(Some(4)), false),
    ("版の無い移動", moved(None), true),
    ("書き込み", write_of("S", [], fit=None), true),
  ]
  for c in cases {
    for undo in [true, false] {
      // 送れない歩の下に、送れる書き込みを積む。捨てた後に、その書き込みを取り出す
      let below = write_of("T", [], fit=None)
      let h : History = if undo {
        { undo: [below, c.1], redo: [], }
      } else {
        { undo: [], redo: [below, c.1], }
      }
      let (step, dropped) = h.pop_sendable(if undo { Undo } else { Redo }, {
        layout: 5,
        same_rows: [5, 2],
      })
      let msg = "\{c.0} \{undo}"
      // 送れる歩なら、その歩を取り出して下の書き込みが残る。送れなければ捨てて、下の書き込みを取り出す
      let rest = h.undo.length() + h.redo.length()
      assert_eq((step is Some(_), rest), (true, if c.2 { 1 } else { 0 }), msg~)
      assert_eq(dropped, if c.2 { 0 } else { 1 }, msg~)
    }
  }
}

///|
test "key_action: ⌘矢印、Home、⌘Home、PageUp と PageDown（⌥ で横）。編集中は使わない。編集中の ⌥Enter は改行" {
  // (キー, shift, cmd, alt, editing, 期待)
  let cases : Array[(String, Bool, Bool, Bool, Bool, KeyAction)] = [
    ("ArrowUp", false, true, false, false, Edge(Up, false)),
    ("ArrowDown", false, true, false, false, Edge(Down, false)),
    ("ArrowLeft", false, true, false, false, Edge(Left, false)),
    ("ArrowRight", false, true, false, false, Edge(Right, false)),
    ("ArrowDown", true, true, false, false, Edge(Down, true)),
    ("ArrowLeft", true, true, false, false, Edge(Left, true)),
    ("Home", false, false, false, false, RowStart(false)),
    ("Home", true, false, false, false, RowStart(true)),
    ("Home", false, true, false, false, SheetStart(false)),
    ("Home", true, true, false, false, SheetStart(true)),
    ("PageDown", false, false, false, false, Page(1, 0, false)),
    ("PageUp", false, false, false, false, Page(-1, 0, false)),
    ("PageDown", true, false, false, false, Page(1, 0, true)),
    ("PageDown", false, false, true, false, Page(0, 1, false)),
    ("PageUp", false, false, true, false, Page(0, -1, false)),
    ("PageUp", true, false, true, false, Page(0, -1, true)),
    ("ArrowDown", false, true, false, true, Pass),
    ("ArrowDown", true, true, false, true, Pass),
    ("Home", false, false, false, true, Pass),
    ("Home", false, true, false, true, Pass),
    ("PageDown", false, false, false, true, Pass),
    ("PageDown", false, false, true, true, Pass),
    // 編集中の ⌥Enter、⌃⌥Enter（cmd は Ctrl も含む）、⇧⌥Enter は改行。編集していなければ ⌥ を見ない
    ("Enter", false, false, true, true, NewLine),
    ("Enter", false, true, true, true, NewLine),
    ("Enter", true, false, true, true, NewLine),
    ("Enter", false, false, false, true, Commit(1, 0)),
    ("Enter", false, false, true, false, Advance(1, 0)),
  ]
  for c in cases {
    assert_eq(
      key_action(c.0, c.1, c.2, c.4, alt=c.3),
      c.5,
      msg="\{c.0} shift=\{c.1} cmd=\{c.2} alt=\{c.3} editing=\{c.4}",
    )
  }
}

///|
test "page_index: 見える長さだけ進み、非表示に止まらず、端と固定で止まる" {
  let even = Axis::new(Array::make(50, 20.0))
  // 行 3 から 5 は非表示、行 10 は 60 の高さ
  let mixed_sizes = Array::make(50, 20.0)
  mixed_sizes[3] = 0.0
  mixed_sizes[4] = 0.0
  mixed_sizes[5] = 0.0
  mixed_sizes[10] = 60.0
  let mixed = Axis::new(mixed_sizes)
  // 最後の 2 本が非表示
  let tail_sizes = Array::make(20, 20.0)
  tail_sizes[18] = 0.0
  tail_sizes[19] = 0.0
  let tail = Axis::new(tail_sizes)
  // (名前, 軸, 固定, 始点, 見える長さ, 向き, 期待)
  let cases : Array[(String, Axis, Int32, Int32, Double, Int32, Int32)] = [
    ("同じ高さで 10 本分下へ", even, 0, 5, 200.0, 1, 15),
    ("同じ高さで 10 本分上へ", even, 0, 15, 200.0, -1, 5),
    ("下の端で止まる", even, 0, 45, 200.0, 1, 49),
    ("上の端で止まる", even, 0, 3, 200.0, -1, 0),
    ("非表示の行は長さに数えない", mixed, 0, 0, 100.0, 1, 8),
    ("高い行を位置で数える", mixed, 0, 6, 100.0, 1, 10),
    (
      "見える長さが 1 本より短くても 1 本進む", even, 0, 5, 5.0,
      1, 6,
    ),
    ("端の非表示に止まらない", tail, 0, 10, 400.0, 1, 17),
    (
      "固定の外から上へは固定に入らない", even, 2, 6, 200.0, -1,
      2,
    ),
    ("固定の中からはそのまま上へ", even, 2, 1, 200.0, -1, 0),
    ("いちばん下から下へは動かない", even, 0, 49, 200.0, 1, 49),
  ]
  for c in cases {
    assert_eq(page_index(c.1, c.2, c.3, c.4, c.5), c.6, msg=c.0)
  }
}

///|
test "page_index: 見える長さが行の高さの倍数でなくても、PageDown の後の PageUp で元の行に戻る" {
  let rows = Axis::new(Array::make(200, 20.0))
  for start in [5, 39, 40, 41, 100] {
    let down = page_index(rows, 0, start, 658.0, 1)
    assert_eq(down - start, 32, msg="下へ \{start}")
    assert_eq(page_index(rows, 0, down, 658.0, -1), start, msg="上へ \{down}")
  }
}

///|
test "sheet_start: 固定の外で最初の見える行と列" {
  let axis = fn(hidden : Array[Int32]) {
    let sizes = Array::make(10, 20.0)
    for i in hidden {
      sizes[i] = 0.0
    }
    Axis::new(sizes)
  }
  // (名前, 非表示の行, 非表示の列, 固定の行, 固定の列, 期待)
  let cases : Array[
    (String, Array[Int32], Array[Int32], Int32, Int32, (Int32, Int32)),
  ] = [
    ("固定が無ければ A1", [], [], 0, 0, (0, 0)),
    ("固定 2 行 1 列なら B3", [], [], 2, 1, (2, 1)),
    ("固定の直後の行が非表示なら次の行", [2], [], 2, 1, (3, 1)),
    ("A 列が非表示なら B 列", [], [0], 0, 0, (0, 1)),
    (
      "固定の外が全部非表示なら 0",
      [],
      [1, 2, 3, 4, 5, 6, 7, 8, 9],
      0,
      1,
      (0, 0),
    ),
  ]
  for c in cases {
    assert_eq(
      sheet_start(axis(c.1), axis(c.2), c.3, c.4),
      rc(c.5.0, c.5.1),
      msg=c.0,
    )
  }
}

///|
test "edge_landing: 格子の外は最後の見える行と列で切り、広げるなら打つ先を残す" {
  let rows = Axis::new([20.0, 20.0, 20.0, 20.0, 20.0, 0.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 0.0])
  let merges : Array[Merge] = [{ r0: 2, c0: 1, r1: 3, c1: 2, }]
  let sel = Selection::at(merges, rc(0, 0))
  // (名前, 行き先, 広げるか, 期待の Selection, 見せるセル)
  let cases : Array[(String, (Int32, Int32), Bool, Selection, (Int32, Int32))] = [
    (
      "格子の中ならそのセル",
      (1, 1),
      false,
      { cursor: rc(1, 1), anchor: rc(1, 1), corner: rc(1, 1), tab_col: None, },
      (1, 1),
    ),
    (
      "結合の中なら左上",
      (3, 2),
      false,
      { cursor: rc(2, 1), anchor: rc(2, 1), corner: rc(2, 1), tab_col: None, },
      (2, 1),
    ),
    (
      "格子の外は最後の見える行と列",
      (1048575, 16383),
      false,
      { cursor: rc(4, 2), anchor: rc(4, 2), corner: rc(4, 2), tab_col: None, },
      (4, 2),
    ),
    (
      "広げるなら打つ先を残して角だけ動く",
      (1048575, 0),
      true,
      { cursor: rc(0, 0), anchor: rc(0, 0), corner: rc(4, 0), tab_col: None, },
      (4, 0),
    ),
  ]
  for c in cases {
    assert_eq(
      edge_landing(sel, rows, cols, merges, rc(c.1.0, c.1.1), c.2),
      (c.3, rc(c.4.0, c.4.1)),
      msg=c.0,
    )
  }
}

///|
test "with_fit: 行を伸ばした返事の高さの歩を値の歩に付け、伸ばさなかった返事では値の歩のまま" {
  let body : Json = { "sheet": "S", "at": 3, "height": 25.5, "fit": true }
  let fitted = (s : Step) => {
    match s {
      Write(w) => w.fit
      _ => None
    }
  }
  // (名前, 返事, 付く高さの歩の undo と redo)
  let cases : Array[
    (String, Json, (Array[(@view.Route, Json)], Array[(@view.Route, Json)])?),
  ] = [
    (
      "既定の行を伸ばした",
      {
        "version": 9,
        "sheet": "S",
        "before": [{ "at": 3, "count": 1, "height": null, "expect": 25.5 }],
        "skipped": [],
      },
      Some(
        (
          [
            (
              @view.Route::Size(Rows),
              {
                "sheet": "S",
                "heights": [
                  { "at": 3, "count": 1, "height": null, "expect": 25.5 },
                ],
                "base": 9,
              },
            ),
          ],
          [
            (
              @view.Route::Size(Rows),
              { "sheet": "S", "at": 3, "height": 25.5, "fit": true, "base": 9 },
            ),
          ],
        ),
      ),
    ),
    (
      "中身に合わせた行を伸ばした。戻すと中身に合わせた高さに戻す",
      {
        "version": 9,
        "sheet": "S",
        "before": [
          { "at": 3, "count": 1, "height": 15, "expect": 25.5, "fit": true },
        ],
        "skipped": [],
      },
      Some(
        (
          [
            (
              @view.Route::Size(Rows),
              {
                "sheet": "S",
                "heights": [
                  {
                    "at": 3,
                    "count": 1,
                    "height": 15,
                    "expect": 25.5,
                    "fit": true,
                  },
                ],
                "base": 9,
              },
            ),
          ],
          [
            (
              @view.Route::Size(Rows),
              { "sheet": "S", "at": 3, "height": 25.5, "fit": true, "base": 9 },
            ),
          ],
        ),
      ),
    ),
    (
      "手で決めた高さの行なので、サーバーが飛ばした",
      {
        "version": 8,
        "sheet": "S",
        "before": [],
        "skipped": [{ "at": 3, "count": 1, "height": 40, "why": "custom" }],
      },
      None,
    ),
  ]
  for c in cases {
    let step = with_fit(
      step_at("S", [3]),
      @view.Route::Size(Rows),
      body,
      c.1,
      layout=0,
    )
    assert_eq(written_of(step).map(w => w.at.row), [3], msg=c.0)
    assert_eq(fitted(step).map(l => (l.undo, l.redo)), c.2, msg=c.0)
  }
  // 値の書き込みでない歩には付けない
  let lines = Step::Lines({ sheet: "S", undo: [], redo: [], layout: 1, })
  assert_true(
    with_fit(lines, @view.Route::Size(Rows), body, grown_reply(), layout=0)
    is Lines(_),
  )
}

///|
/// 既定の行 3 を 25.5 に伸ばした返事。
fn grown_reply() -> Json {
  {
    "version": 9,
    "sheet": "S",
    "before": [{ "at": 3, "count": 1, "height": null, "expect": 25.5 }],
  }
}

///|
test "値と高さの 1 歩: 高さの並びが古ければ送るときに高さだけを外し、シートの編集では高さを外して値の歩を残す" {
  let fit : LineStep = { sheet: "S", undo: [], redo: [], layout: 4, }
  let both = () => write_of("S", written_of(step_at("S", [3])), fit=Some(fit))
  let has_fit = (s : Step?) => s is Some(Write({ fit: Some(_), .. }))
  // (名前, same_rows, layout, 高さを残すか)
  let cases : Array[(String, Array[Int32], Int32, Bool)] = [
    ("作った版の並び", [4], 4, true),
    ("後の版だが same_rows にある", [6, 4], 6, true),
    ("same_rows に無い前の版", [6], 6, false),
  ]
  for c in cases {
    let h : History = { undo: [both()], redo: [], }
    let (step, dropped) = h.pop_sendable(Undo, { layout: c.2, same_rows: c.1, })
    assert_eq((has_fit(step), dropped), (c.3, 0), msg=c.0)
    assert_eq(step.map(s => step_rows([s])), Some([("S", [3])]), msg=c.0)
  }
  // 行の挿入: 値の歩の番地はずらし、高さは残す（送るときに pop_sendable が決める）
  let h : History = { undo: [both()], redo: [], }
  h.shift_lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)) |> ignore
  assert_eq(step_rows(h.undo), [("S", [4])])
  assert_true(has_fit(h.undo.last()))
  // シートの名前の変更: 値の歩は新しい名前で残し、高さは外す
  let h : History = { undo: [both()], redo: [], }
  h.apply_sheet_edit(Rename(from="S", to="R"), sheets=["S"]) |> ignore
  assert_eq(step_rows(h.undo), [("R", [3])])
  assert_false(has_fit(h.undo.last()))
}

///|
test "History::replace: 元に戻すの列の同じ歩を差し替え、その後に積んだ歩の順を保つ" {
  let first = step_at("S", [1])
  let second = step_at("S", [2])
  let h : History = { undo: [first, second], redo: [], }
  h.replace(first, step_at("S", [7]))
  assert_eq(step_rows(h.undo), [("S", [7]), ("S", [2])])
  // 列に無い歩（その間に捨てた）は何もしない
  h.replace(step_at("S", [7]), step_at("S", [9]))
  assert_eq(step_rows(h.undo), [("S", [7]), ("S", [2])])
}

///|
test "shift_lines: 版を持つ移動と並べ替えの歩は残し（送るときに pop_sendable が決める）、版の無い移動は触れれば捨てる" {
  let lines = (layout : Int32) => {
    Step::Lines({ sheet: "S", undo: [], redo: [], layout, })
  }
  let sorted = (base : Int32?) => {
    Step::Sort({
      sheet: "S",
      range: @core.Range::parse("A1:B3").unwrap(),
      how: Rows([2, 1, 3]),
      restore: [],
      base,
      undoes: None,
    })
  }
  let moved = (base : Int32?) => {
    match move_step("S") {
      Move(b) => Step::Move({ ..b, base, })
      s => s
    }
  }
  let line : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  // (名前, 歩, 同じシートの行の編集の後に残るか)
  let cases : Array[(String, Step, Bool)] = [
    ("行の歩", lines(2), true),
    ("版のある並べ替え", sorted(Some(2)), true),
    ("版のある移動", moved(Some(2)), true),
    // 版を持たない移動（画面が作る revert_request）は、編集したシートに触れれば捨てる
    ("版の無い移動", moved(None), false),
  ]
  for c in cases {
    let h : History = { undo: [c.1], redo: [], }
    h.shift_lines("S", line) |> ignore
    assert_eq(h.undo.length() == 1, c.2, msg=c.0)
  }
}

///|
test "scroll_to_center: 固定した行の後ろの真ん中に置き、上の端より前には戻さない" {
  let rows = Axis::new(Array::make(1000, 20.0))
  // (固定した行の数, 行の番号, 見える高さ, 今のスクロール, 期待)
  let cases : Array[(Int32, Int32, Double, Double, Double)] = [
    (0, 100, 200.0, 0.0, 2000.0 - 90.0),
    (0, 2, 200.0, 50.0, 0.0),
    (2, 100, 240.0, 0.0, 2000.0 - 40.0 - 90.0),
    (2, 1, 240.0, 70.0, 70.0),
    // 格子より先は最後の行を真ん中へ寄せようとする（落ちない）
    (0, 5000, 200.0, 0.0, 20000.0 - 110.0),
  ]
  for c in cases {
    assert_eq(
      scroll_to_center(rows, c.0, c.1, c.2, c.3),
      c.4,
      msg=c.1.to_string(),
    )
  }
}

///|
/// 書き込みの 1 歩（版は 0）。
fn write_of(
  sheet : String,
  written : Array[@view.Written],
  fit~ : LineStep?,
) -> Step {
  Write({ sheet, written, version: 0, fit, })
}
