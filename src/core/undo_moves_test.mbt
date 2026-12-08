///|
/// 移動の元に戻すの土台。Src に値、配列数式 E1:E2、結合 A3:B4、条件付き書式 A1:C3、入力規則 B5:C6 を置き、
/// Dst に配列数式 B2:B3、結合 D1:E1、入力規則 A1:A4、名前 N（Src を指す）を置く。
fn undo_move_book() -> @core.Workbook {
  let book = two_sheets()
  let src = book.sheet("Src").unwrap()
  let dst = book.sheet("Dst").unwrap()
  book.setup_writer().set(src, at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  book
  .setup_writer()
  .set(src, at("C2"), @core.Cell::new(Number(2.0), style=3))
  .unwrap()
  book
  .setup_writer()
  .set(
    src,
    at("E1"),
    @core.Cell::new(Number(7.0), formula={
      text: "{7;8}",
      kind: Array(rng("E1:E2")),
    }),
  )
  .unwrap()
  book.setup_writer().set(src, at("E2"), @core.Cell::new(Number(8.0))).unwrap()
  book.setup_writer().add_merge(src, rng("A3:B4")).unwrap()
  src
  .add_conditional_format({
    ranges: [rng("A1:C3")],
    rules: [
      { kind: Expression("A1>0"), priority: 1, stop_if_true: false, dxf: None, },
    ],
  })
  .unwrap()
  src.add_validation(list_rule("B5:C6")).unwrap()
  book.setup_writer().set(dst, at("A1"), @core.Cell::new(Number(5.0))).unwrap()
  book
  .setup_writer()
  .set(
    dst,
    at("B2"),
    @core.Cell::new(Number(1.0), formula={
      text: "{1;2}",
      kind: Array(rng("B2:B3")),
    }),
  )
  .unwrap()
  book.setup_writer().set(dst, at("B3"), @core.Cell::new(Number(2.0))).unwrap()
  book.setup_writer().add_merge(dst, rng("D1:E1")).unwrap()
  dst.add_validation(list_rule("A1:A4")).unwrap()
  book
  .add_defined_name({
    name: "N",
    local_sheet: None,
    formula: "Src!$A$1",
    hidden: false,
  })
  .unwrap()
  book
}

///|
/// ブックの写し（シートごとの sheet_view と名前）。
fn book_view(book : @core.Workbook) -> String {
  book.sheets().map(sheet_view).join("\n") +
  @debug.to_string(book.defined_names())
}

///|
test "乱数の移動を元に戻し、上書きしたセルを書き戻すと、ブックが移動の前と同じで、戻さなかった部分が無い" {
  let mut state = 2026UL
  let next = (n : Int32) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    ((state >> 33).to_int() & 0x7fffffff) % n
  }
  let mut applied = 0
  for i in 0..<300 {
    let book = undo_move_book()
    let before = book_view(book)
    let r0 = next(7)
    let c0 = next(6)
    let from : @core.Range = {
      start: { row: r0, col: c0, },
      end: { row: r0 + next(3), col: c0 + next(3), },
    }
    let m : @core.RangeMove = {
      from_sheet: "Src",
      from,
      to_sheet: if next(2) == 0 {
        "Src"
      } else {
        "dst"
      },
      to: { row: next(7), col: next(6), },
    }
    // 上書きされるセル（サーバーが restore で書き戻す分）
    let dst = book.sheet(m.to_sheet).unwrap()
    let overwritten = dst
      .cells()
      .filter(p => m.overwritten(dst.name(), p.0))
      .collect()
    match book.setup_writer().move_with_undo(m, keep_moves) {
      Err(_) => {
        assert_eq(book_view(book), before, msg="\{i} 断った移動")
        continue
      }
      Ok((_, moved)) => {
        let (_, skipped) = book
          .setup_writer()
          .undo_move(moved, keep_moves)
          .unwrap()
        assert_eq(skipped, [], msg="\{i}")
        for p in overwritten {
          if dst.get(p.0) is None {
            book.setup_writer().set(dst, p.0, p.1).unwrap()
          }
        }
        assert_eq(book_view(book), before, msg="\{i} \{@debug.to_string(m)}")
        applied += 1
      }
    }
  }
  assert_true(applied > 100, msg="当たった移動 \{applied}")
}

///|
test "restoring_move は先の範囲を元の左上へ戻す移動" {
  // (移動, 逆向きの移動)
  let cases : Array[(@core.RangeMove, @core.RangeMove)] = [
    (mv("Src!A1:B2", "Src", "D5"), mv("Src!D5:E6", "Src", "A1")),
    (mv("Src!A1", "Dst", "C3"), mv("Dst!C3", "Src", "A1")),
    (mv("Src!A1:B2", "Src", "B2"), mv("Src!B2:C3", "Src", "A1")),
  ]
  for c in cases {
    let book = two_sheets()
    let (_, moved) = book
      .setup_writer()
      .move_with_undo(c.0, keep_moves)
      .unwrap()
    assert_eq(moved.restoring_move(), c.1)
  }
}

///|
test "移動の後に変えた単位は戻さず Layout で返し、ほかの単位は戻す" {
  // Src!A3:B6 を Dst!A1 へ: 結合 A3:B4 と入力規則 B5:C6 の一部が動き、Dst の入力規則 A1:A4 が消える
  // (名前, 移動の後にする変更, 戻さなかった部分)
  let cases : Array[
    (String, (@core.Workbook) -> Unit, Array[@core.NotRestored]),
  ] = [
    (
      "結合",
      b => {
        b
        .setup_writer()
        .add_merge(b.sheet("Dst").unwrap(), rng("F1:F2"))
        .unwrap()
      },
      [Layout("Dst", Merges)],
    ),
    (
      "条件付き書式",
      b => {
        b
        .sheet("Src")
        .unwrap()
        .add_conditional_format({
          ranges: [rng("H1")],
          rules: [
            {
              kind: Expression("TRUE"),
              priority: 9,
              stop_if_true: false,
              dxf: None,
            },
          ],
        })
        .unwrap()
      },
      [Layout("Src", ConditionalFormats)],
    ),
    (
      "入力規則",
      b => b.sheet("Dst").unwrap().add_validation(list_rule("H1")).unwrap(),
      [Layout("Dst", Validations)],
    ),
    (
      "関わらないシート",
      b => {
        let o = @core.SheetDraft::new("Other")
        let other = b.add_sheet(o).unwrap()
        b.setup_writer().add_merge(other, rng("A1:B1")).unwrap()
      },
      [],
    ),
  ]
  for c in cases {
    let book = undo_move_book()
    let (_, moved) = book
      .setup_writer()
      .move_with_undo(mv("Src!A3:B6", "Dst", "A1"), keep_moves)
      .unwrap()
    (c.1)(book)
    let (_, skipped) = book.setup_writer().undo_move(moved, keep_moves).unwrap()
    assert_eq(skipped, c.2, msg=c.0)
    // 変えなかった単位は戻る
    if c.0 != "結合" {
      assert_eq(
        book.sheet("Dst").unwrap().merges().map(r => r.to_a1()),
        ["D1:E1"],
        msg=c.0,
      )
      assert_eq(
        book.sheet("Src").unwrap().merges().map(r => r.to_a1()),
        ["A3:B4"],
        msg=c.0,
      )
    }
  }
}

///|
test "上書きで消えた配列数式を戻し、移動の後に変えた配列数式は移動の前の番地の Formula で返す" {
  let array_at = (book : @core.Workbook, sheet : String, a1 : String) => {
    book.sheet(sheet).unwrap().get(at(a1)).bind(c => c.formula)
  }
  // 戻る: Dst の B2:B3 を Src!A1:A2 で上書きして戻す
  let book = undo_move_book()
  let (_, moved) = book
    .setup_writer()
    .move_with_undo(mv("Src!A1:A2", "Dst", "B2"), keep_moves)
    .unwrap()
  assert_eq(array_at(book, "Dst", "B2"), None)
  let (_, skipped) = book.setup_writer().undo_move(moved, keep_moves).unwrap()
  assert_eq(skipped, [])
  assert_eq(
    array_at(book, "Dst", "B2"),
    Some({ text: "{1;2}", kind: Array(rng("B2:B3")), }),
  )
  assert_eq(
    book.sheet("Dst").unwrap().get(at("B3")).map(c => c.value),
    Some(Number(2.0)),
  )
  // 綴りの変わった配列数式（動いた E1:E2 の式）を移動の後に変えると、戻さず移動の前の番地で返す
  let rewrite : @core.MoveRewrite = {
    stay: keep_formulas,
    moving: (t, _, _, _) => Some(if t == "{7;8}" { "{70;80}" } else { t }),
  }
  let book = undo_move_book()
  let (_, moved) = book
    .setup_writer()
    .move_with_undo(mv("Src!E1:E2", "Src", "G1"), rewrite)
    .unwrap()
  let s = book.sheet("Src").unwrap()
  let g1 = s.get(at("G1")).unwrap()
  book
  .setup_writer()
  .set(
    s,
    at("G1"),
    g1.with_formula(Some({ text: "{0;0}", kind: Array(rng("G1:G2")), })),
  )
  .unwrap()
  let (_, skipped) = book.setup_writer().undo_move(moved, keep_moves).unwrap()
  assert_eq(skipped, [Formula("Src", at("E1"))])
  // 変えていなければ、移動の前の綴りに戻す
  let book = undo_move_book()
  let (_, moved) = book
    .setup_writer()
    .move_with_undo(mv("Src!E1:E2", "Src", "G1"), rewrite)
    .unwrap()
  assert_eq(array_at(book, "Src", "G1").map(f => f.text), Some("{70;80}"))
  let (_, skipped) = book.setup_writer().undo_move(moved, keep_moves).unwrap()
  assert_eq(skipped, [])
  assert_eq(array_at(book, "Src", "E1").map(f => f.text), Some("{7;8}"))
}

///|
test "名前は全体が移動の直後のままなら戻し、変わっていれば Names で返す" {
  let rewrite : @core.MoveRewrite = {
    stay: (t, _, _, _) => Some(if t == "Src!$A$1" { "#REF!" } else { t }),
    moving: keep_formulas,
  }
  for changed in [false, true] {
    let book = undo_move_book()
    let (_, moved) = book
      .setup_writer()
      .move_with_undo(mv("Dst!A1", "Src", "A1"), rewrite)
      .unwrap()
    assert_eq(book.defined_names().map(d => d.formula), ["#REF!"])
    if changed {
      book
      .add_defined_name({
        name: "M",
        local_sheet: None,
        formula: "1",
        hidden: false,
      })
      .unwrap()
    }
    let (_, skipped) = book.setup_writer().undo_move(moved, keep_moves).unwrap()
    if changed {
      assert_eq(skipped, [Names])
      assert_eq(book.defined_names().map(d => d.formula), ["#REF!", "1"])
    } else {
      assert_eq(skipped, [])
      assert_eq(book.defined_names().map(d => d.formula), ["Src!$A$1"])
    }
  }
}

///|
test "逆向きの移動を断るときと、move_with_undo が断るときは、ブックを変えない" {
  let book = undo_move_book()
  let (_, moved) = book
    .setup_writer()
    .move_with_undo(mv("Src!A1:B2", "Src", "G5"), keep_moves)
    .unwrap()
  // 逆向きの移動の先 A1:B2 に一部だけ掛かる結合
  book
  .setup_writer()
  .add_merge(book.sheet("Src").unwrap(), rng("B1:C1"))
  .unwrap()
  let after = book_view(book)
  assert_true(
    book.setup_writer().undo_move(moved, keep_moves) is Err(SplitsMerge(_, _)),
  )
  assert_eq(book_view(book), after)
  // 配列数式 E1:E2 の一部だけを動かす
  let book = undo_move_book()
  let before = book_view(book)
  assert_true(
    book.setup_writer().move_with_undo(mv("Src!E1", "Src", "G1"), keep_moves)
    is Err(SplitsArray(_, _)),
  )
  assert_eq(book_view(book), before)
}
