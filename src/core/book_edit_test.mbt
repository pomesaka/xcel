///|
/// 式を書き換えない Rewrites。
let keep_all : @core.Rewrites = {
  stay: keep_formulas,
  moving: keep_formulas,
  shift: None,
}

///|
fn book_ab() -> @core.Workbook {
  let wb = @core.Workbook::new()
  wb.add_sheet(@core.SheetDraft::new("A")).unwrap() |> ignore
  wb.add_sheet(@core.SheetDraft::new("B")).unwrap() |> ignore
  wb
}

///|
test "セルの無いシートへの行の挿入も記録する（保存で図などの部品をずらすのに当て直す）" {
  let wb = book_ab()
  let r = wb.setup_writer().apply(Lines("A", ins(0, 1)), keep_all).unwrap()
  assert_eq(r.formulas, [])
  assert_eq(wb.history(), [Lines("A", ins(0, 1))])
  assert_eq(wb.line_edits(), [("A", ins(0, 1))])
}

///|
test "何も変えない編集（同じ綴りへの名前の変更、動かない並べ替え）は記録しない" {
  let wb = book_ab()
  let cases : Array[@core.BookEdit] = [
    Sheet(Rename(from="A", to="A")),
    Sort({ sheet: "A", range: rng("A1:A2"), rows: [0, 1], }),
  ]
  for e in cases {
    let r = wb.setup_writer().apply(e, keep_all).unwrap()
    assert_eq(r.formulas, [])
    assert_eq(r.changed, [])
  }
  assert_eq(wb.history(), [])
}

///|
test "history は当てた順で、line_edits、sheet_edits、range_moves はそこから導く" {
  let wb = book_ab()
  let s = wb.sheet("A").unwrap()
  wb.setup_writer().set(s, at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  wb.setup_writer().set(s, at("A2"), @core.Cell::new(Number(2.0))).unwrap()
  let edits : Array[@core.BookEdit] = [
    Lines("A", ins(5, 1)),
    Sheet(Add(name="C")),
    Move({ from_sheet: "A", from: rng("A1"), to_sheet: "B", to: at("C3"), }),
    Lines("B", del(0, 1)),
    Sort({ sheet: "A", range: rng("A1:A2"), rows: [1, 0], }),
    Sheet(Rename(from="C", to="D")),
  ]
  // 報告の line_index は、行の編集なら line_edits の何番目か、ほかは None
  let indexes = edits.map(e => {
    wb.setup_writer().apply(e, keep_all).unwrap().line_index
  })
  assert_eq(indexes, [Some(0), None, None, Some(1), None, None])
  assert_eq(wb.history(), edits)
  assert_eq(wb.line_edits(), [("A", ins(5, 1)), ("B", del(0, 1))])
  assert_eq(wb.sheet_edits(), [
    (1, Add(name="C")),
    (2, Rename(from="C", to="D")),
  ])
  assert_eq(wb.range_moves(), 2)
}

///|
test "BookEdit::locate は、編集の前のセルが編集の後にどこにあるかを返す" {
  let mv : @core.RangeMove = {
    from_sheet: "A",
    from: rng("A1:B2"),
    to_sheet: "B",
    to: at("C3"),
  }
  // (編集, シート, 番地, 行き先)
  let cases : Array[(@core.BookEdit, String, String, @core.Located)] = [
    (Lines("A", ins(1, 2)), "A", "C5", To("A", at("C7"))),
    (Lines("A", ins(1, 2)), "A", "C1", Stays),
    // 綴りだけが違う名前で引くと、編集の綴りを返す
    (Lines("A", ins(1, 2)), "a", "C1", To("A", at("C1"))),
    (Sheet(Rename(from="A", to="a")), "A", "B2", To("a", at("B2"))),
    (Lines("A", ins(1, 2)), "B", "C5", Stays),
    (Lines("A", del(1, 2)), "A", "C2", Gone),
    (Lines("A", del(1, 2)), "A", "C4", To("A", at("C2"))),
    (Sheet(Rename(from="A", to="X")), "A", "B2", To("X", at("B2"))),
    (Sheet(Rename(from="A", to="X")), "B", "B2", Stays),
    (Sheet(Delete(name="A")), "A", "B2", Gone),
    (Sheet(Add(name="C")), "A", "B2", Stays),
    (Move(mv), "A", "B2", To("B", at("D4"))),
    (Move(mv), "B", "D4", Gone),
    (Move(mv), "B", "E5", Stays),
    (Move(mv), "A", "C3", Stays),
    (
      Sort({ sheet: "A", range: rng("A1:B3"), rows: [2, 0, 1], }),
      "A",
      "B1",
      To("A", at("B2")),
    ),
    (
      Sort({ sheet: "A", range: rng("A1:B3"), rows: [2, 0, 1], }),
      "A",
      "C1",
      Stays,
    ),
  ]
  for i, c in cases {
    assert_eq(c.0.locate(c.1, at(c.2)), c.3, msg="\{i} \{c.1}!\{c.2}")
  }
}

///|
test "BookEdit::inverse を当てると、動いたセルが元の番地に戻る" {
  let mv : @core.RangeMove = {
    from_sheet: "A",
    from: rng("A1"),
    to_sheet: "B",
    to: at("C3"),
  }
  // (編集, 戻ることを見るセル)
  let cases : Array[(@core.BookEdit, String, String)] = [
    (Lines("A", ins(0, 2)), "A", "A1"),
    (Move(mv), "A", "A1"),
    (Sort({ sheet: "A", range: rng("A1:A3"), rows: [2, 0, 1], }), "A", "A1"),
    (Sheet(Rename(from="A", to="X")), "A", "A1"),
  ]
  for i, c in cases {
    let back = c.0.inverse().unwrap()
    let after = match c.0.locate(c.1, at(c.2)) {
      To(s, a) => (s, a)
      Stays => (c.1, at(c.2))
      Gone => abort("消えない")
    }
    assert_eq(
      back.locate(after.0, after.1),
      if after == (c.1, at(c.2)) {
        Stays
      } else {
        To(c.1, at(c.2))
      },
      msg="\{i}",
    )
  }
  assert_eq(
    @core.BookEdit::Sheet(Add(name="C")).inverse(),
    Some(Sheet(Delete(name="C"))),
  )
  assert_eq(@core.BookEdit::Sheet(Delete(name="C")).inverse(), None)
  assert_eq(
    @core.BookEdit::Lines("A", del(3, 1)).inverse(),
    Some(Lines("A", ins(3, 1))),
  )
}

///|
test "行の編集の EditReport は、式の編集の前と後の場所と綴りを持つ" {
  let wb = book_ab()
  let a = wb.sheet("A").unwrap()
  wb
  .setup_writer()
  .set(a, at("A3"), @core.Cell::new(Empty, formula=@core.Formula::normal("X")))
  .unwrap()
  wb
  .setup_writer()
  .set(
    wb.sheet("B").unwrap(),
    at("A1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("X")),
  )
  .unwrap()
  let rw : @core.FormulaRewrite = (t, _, _, _) => Some(t + "+1")
  let r = wb
    .setup_writer()
    .apply(Lines("A", ins(0, 2)), { ..keep_all, stay: rw, })
    .unwrap()
  assert_eq(r.formulas, [
    {
      sheet: "A",
      at: at("A5"),
      before_sheet: "A",
      before_at: at("A3"),
      before: "X",
      after: "X+1",
    },
    {
      sheet: "B",
      at: at("A1"),
      before_sheet: "B",
      before_at: at("A1"),
      before: "X",
      after: "X+1",
    },
  ])
  assert_eq(r.moved, [("A", at("A5"))])
  assert_eq(r.changed, [
    (
      "A",
      {
        start: at("A1"),
        end: { row: @core.MAX_ROWS - 1, col: @core.MAX_COLS - 1, },
      },
    ),
  ])
}

///|
test "apply_with_undo と undo で、消した行が戻る" {
  let wb = book_ab()
  let a = wb.sheet("A").unwrap()
  wb.setup_writer().set(a, at("A2"), @core.Cell::new(Number(7.0))).unwrap()
  let (_, r) = wb
    .setup_writer()
    .apply_with_undo(Lines("A", del(1, 1)), keep_all)
    .unwrap()
  assert_true(a.get(at("A2")) is None)
  let (report, skipped) = wb.setup_writer().undo(r.unwrap(), keep_all).unwrap()
  assert_eq(skipped, [])
  assert_eq(report.edit, Lines("A", ins(1, 1)))
  assert_eq(a.get(at("A2")).map(c => c.value), Some(Number(7.0)))
  // 削除でない編集は控えを返さない
  let (_, none) = wb
    .setup_writer()
    .apply_with_undo(Lines("A", ins(1, 1)), keep_all)
    .unwrap()
  assert_true(none is None)
}

///|
test "シートの名前の変更の EditReport は、式の場所を新しい名前で、前の場所を古い名前で持つ" {
  let wb = book_ab()
  wb
  .setup_writer()
  .set(
    wb.sheet("A").unwrap(),
    at("B2"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("X")),
  )
  .unwrap()
  let rw : @core.FormulaRewrite = (t, _, _, _) => Some(t + "+1")
  let r = wb
    .setup_writer()
    .apply(Sheet(Rename(from="A", to="X")), { ..keep_all, stay: rw, })
    .unwrap()
  assert_eq(r.formulas, [
    {
      sheet: "X",
      at: at("B2"),
      before_sheet: "A",
      before_at: at("B2"),
      before: "X",
      after: "X+1",
    },
  ])
}

///|
test "範囲の移動の EditReport は、動いた式と残った式の前と後、動いた式のセルを持つ" {
  let wb = book_ab()
  let a = wb.sheet("A").unwrap()
  wb
  .setup_writer()
  .set(a, at("A1"), @core.Cell::new(Empty, formula=@core.Formula::normal("M")))
  .unwrap()
  wb
  .setup_writer()
  .set(a, at("A2"), @core.Cell::new(Empty, formula=@core.Formula::normal("K")))
  .unwrap()
  let r = wb
    .setup_writer()
    .apply(
      Move({ from_sheet: "A", from: rng("A1"), to_sheet: "B", to: at("C3"), }),
      {
        stay: (t, _, _, _) => Some(t + "+s"),
        moving: (t, _, _, _) => Some(t + "+m"),
        shift: None,
      },
    )
    .unwrap()
  assert_eq(r.formulas, [
    {
      sheet: "B",
      at: at("C3"),
      before_sheet: "A",
      before_at: at("A1"),
      before: "M",
      after: "M+m",
    },
    {
      sheet: "A",
      at: at("A2"),
      before_sheet: "A",
      before_at: at("A2"),
      before: "K",
      after: "K+s",
    },
  ])
  assert_eq(r.moved, [("B", at("C3"))])
}

///|
test "削除を元に戻した報告は、同じセルを 1 件にし、後の綴りをセルの今の綴りにする" {
  let wb = book_ab()
  let a = wb.sheet("A").unwrap()
  wb
  .setup_writer()
  .set(a, at("A3"), @core.Cell::new(Empty, formula=@core.Formula::normal("X")))
  .unwrap()
  // 消す時と戻す時（挿入）で式の綴りを変える。戻すと、消す前の綴りを書き戻す
  let (_, r) = wb
    .setup_writer()
    .apply_with_undo(Lines("A", del(0, 1)), {
      ..keep_all,
      stay: (t, _, _, _) => Some(t + "+d"),
    })
    .unwrap()
  let (report, _) = wb
    .setup_writer()
    .undo(r.unwrap(), { ..keep_all, stay: (t, _, _, _) => Some(t + "+i"), })
    .unwrap()
  let now = a.get(at("A3")).unwrap().formula.unwrap().text
  assert_eq(now, "X")
  let here = report.formulas.filter(f => f.sheet == "A" && f.at == at("A3"))
  assert_eq(here.length(), 1)
  assert_eq(here[0].after, now)
}

///|
test "断った編集と、断った元に戻すは history に残らない" {
  let wb = book_ab()
  let a = wb.sheet("A").unwrap()
  wb.setup_writer().set(a, at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  wb.setup_writer().add_merge(a, rng("C1:D1")).unwrap()
  let cases : Array[@core.BookEdit] = [
    // 結合を割る移動
    Move({ from_sheet: "A", from: rng("C1"), to_sheet: "A", to: at("E1"), }),
    Move({ from_sheet: "Nope", from: rng("A1"), to_sheet: "A", to: at("E1"), }),
    Sheet(Add(name="b")),
    Sheet(Add(name="a/b")),
    Sort({ sheet: "A", range: rng("C1:D2"), rows: [1, 0], }),
    Lines("Nope", ins(0, 1)),
  ]
  for i, e in cases {
    assert_true(wb.setup_writer().apply(e, keep_all) is Err(_), msg="\{i}")
  }
  assert_eq(wb.history(), [])
  // 元に戻す挿入を断る（消したシートが無い）
  let (_, r) = wb
    .setup_writer()
    .apply_with_undo(Lines("B", del(0, 1)), keep_all)
    .unwrap()
  wb.setup_writer().apply(Sheet(Rename(from="B", to="C")), keep_all).unwrap()
  |> ignore
  let n = wb.history().length()
  assert_true(wb.setup_writer().undo(r.unwrap(), keep_all) is Err(_))
  assert_eq(wb.history().length(), n)
}

///|
test "元に戻すは、逆の編集（削除には挿入、移動には逆向きの移動）を history に足す" {
  let wb = book_ab()
  let a = wb.sheet("A").unwrap()
  wb.setup_writer().set(a, at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  let mv : @core.RangeMove = {
    from_sheet: "a",
    from: rng("A1"),
    to_sheet: "b",
    to: at("C3"),
  }
  let (_, d) = wb
    .setup_writer()
    .apply_with_undo(Lines("A", del(4, 1)), keep_all)
    .unwrap()
  wb.setup_writer().undo(d.unwrap(), keep_all).unwrap() |> ignore
  let (_, m) = wb.setup_writer().apply_with_undo(Move(mv), keep_all).unwrap()
  wb.setup_writer().undo(m.unwrap(), keep_all).unwrap() |> ignore
  // 移動のシートの名前はブックの綴りにそろえて残す
  let back : @core.RangeMove = {
    from_sheet: "B",
    from: rng("C3"),
    to_sheet: "A",
    to: at("A1"),
  }
  assert_eq(wb.history(), [
    Lines("A", del(4, 1)),
    Lines("A", ins(4, 1)),
    Move({ ..mv, from_sheet: "A", to_sheet: "B", }),
    Move(back),
  ])
}

///|
test "元に戻した報告の names は、元に戻す前と、名前を書き戻した後の名前" {
  let wb = book_ab()
  wb
  .add_defined_name({
    name: "X",
    local_sheet: None,
    formula: "A!$A$5",
    hidden: false,
  })
  .unwrap()
  // 削除は名前を #REF! に書き換え、元に戻すと書き戻す
  let rw : @core.Rewrites = {
    ..keep_all,
    stay: (t, _, _, _) => Some(if t == "A!$A$5" { "#REF!" } else { t }),
  }
  let (_, d) = wb
    .setup_writer()
    .apply_with_undo(Lines("A", del(4, 1)), rw)
    .unwrap()
  let (report, _) = wb.setup_writer().undo(d.unwrap(), keep_all).unwrap()
  match report.names {
    Changed(before~, after~) => {
      assert_eq(before.map(n => n.formula), ["#REF!"])
      assert_eq(after.map(n => n.formula), ["A!$A$5"])
      assert_eq(after, wb.defined_names())
    }
    Same => fail("名前は変わった")
  }
}

///|
test "元に戻すを計画で断る（式が読めない）と、ブックも history も変えない" {
  let refuse : @core.Rewrites = {
    stay: (_, _, _, _) => None,
    moving: (_, _, _, _) => None,
    shift: None,
  }
  // (編集, 元に戻す前に見るセル)
  let cases : Array[(@core.BookEdit, String)] = [
    (Lines("A", del(0, 1)), "A2"),
    (
      Move({ from_sheet: "A", from: rng("B1"), to_sheet: "B", to: at("C3"), }),
      "A3",
    ),
  ]
  for i, c in cases {
    let wb = book_ab()
    let a = wb.sheet("A").unwrap()
    wb.setup_writer().set(a, at("B1"), @core.Cell::new(Number(1.0))).unwrap()
    wb
    .setup_writer()
    .set(
      a,
      at("A3"),
      @core.Cell::new(Empty, formula=@core.Formula::normal("X")),
    )
    .unwrap()
    let (_, r) = wb.setup_writer().apply_with_undo(c.0, keep_all).unwrap()
    let history = wb.history()
    let cell = a.get(at(c.1))
    assert_true(
      wb.setup_writer().undo(r.unwrap(), refuse) is Err(UnreadableFormula(_, _)),
      msg="\{i}",
    )
    assert_eq(wb.history(), history, msg="\{i}")
    assert_eq(a.get(at(c.1)), cell, msg="\{i}")
  }
}
