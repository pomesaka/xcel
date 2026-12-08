///|
/// 比べるためのシートの写し（セル、行の情報、結合、規則、オートフィルター、固定、表）。
fn sheet_view(s : @core.Sheet) -> String {
  @debug.to_string(
    (
      s.cells().collect(),
      s.rows_with_info(),
      s.merges(),
      s.conditional_formats(),
      s.validations(),
      s.auto_filter(),
      s.freeze(),
      s.tables(),
    ),
  )
}

///|
test "乱数の行か列の削除を元に戻すと、シートが削除の前と同じで、戻さなかった部分が無い" {
  let mut state = 2026UL
  let next = (n : Int32) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    ((state >> 33).to_int() & 0x7fffffff) % n
  }
  for i in 0..<300 {
    let wb = @core.Workbook::new()
    wb.add_sheet(edit_sheet()) |> ignore
    let before = sheet_view(wb.sheet("S").unwrap())
    let at = next(12)
    let count = 1 + next(4)
    // 半分はセルの削除（帯の編集）
    let across : @core.Across = if next(2) == 0 {
      Whole
    } else {
      let first = next(6)
      Band(first~, last=first + next(4))
    }
    let edit : @core.LineEdit = if next(2) == 0 {
      Delete(axis=Rows, at~, count~, across~)
    } else {
      Delete(axis=Cols, at~, count~, across~)
    }
    // 結合とオートフィルターを一部だけ動かす帯の編集は断り、シートを変えない
    let (_, d) = match
      wb.setup_writer().delete_lines("S", edit, keep_formulas) {
      Ok(r) => r
      Err(_) => {
        assert_true(across is Band(..), msg="\{i} \{label(edit)}")
        assert_eq(sheet_view(wb.sheet("S").unwrap()), before, msg="\{i}")
        continue
      }
    }
    let (_, skipped) = wb
      .setup_writer()
      .undo_delete(d.unwrap(), keep_formulas)
      .unwrap()
    assert_eq(skipped, [], msg="\{i} \{label(edit)}")
    assert_eq(
      sheet_view(wb.sheet("S").unwrap()),
      before,
      msg="\{i} \{label(edit)}",
    )
  }
}

///|
test "乱数のセルの挿入の後に同じ帯を消すと、シートが元と同じで、編集の直後も帯の外は変わらない" {
  let mut state = 77UL
  let next = (n : Int32) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    ((state >> 33).to_int() & 0x7fffffff) % n
  }
  let mut applied = 0
  for i in 0..<300 {
    let s = edit_sheet()
    let before = sheet_view(s.sheet())
    let top = next(12)
    let left = next(6)
    let range : @core.Range = {
      start: { row: top, col: left, },
      end: { row: top + next(4), col: left + next(4), },
    }
    let (ins, del) = if next(2) == 0 {
      (@core.LineEdit::cells(range, Down), @core.LineEdit::cells(range, Up))
    } else {
      (@core.LineEdit::cells(range, Right), @core.LineEdit::cells(range, Left))
    }
    let msg = "\{i} \{range.to_a1()} \{label(ins)}"
    // 帯の外のセルは、編集の直後も同じ所に同じ中身である
    let outside = s.sheet().cells().filter(p => !ins.in_band(p.0)).collect()
    if s.apply_line_edit("S", ins, keep_formulas) is Err(_) {
      assert_eq(sheet_view(s.sheet()), before, msg~)
      continue
    }
    applied += 1
    for p in outside {
      assert_eq(s.sheet().get(p.0), Some(p.1), msg="\{msg} \{p.0.to_a1()}")
    }
    s.apply_line_edit("S", del, keep_formulas).unwrap()
    assert_eq(sheet_view(s.sheet()), before, msg~)
  }
  // 断ってばかりで何も確かめていない、にならない
  assert_true(applied > 100, msg="applied=\{applied}")
}

///|
test "全部の列（列の編集なら全部の行）を覆う帯の編集は、行の情報、固定、オートフィルターの無いシートで Whole と同じに動かす" {
  let mut state = 5UL
  let next = (n : Int32) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    ((state >> 33).to_int() & 0x7fffffff) % n
  }
  let sheet = () => {
    let s = edit_sheet()
    s.set_row_info(3, None).unwrap()
    s.sheet().set_freeze(None).unwrap()
    // 帯の編集はオートフィルターを動かすなら断る（隠れた行が動かないため）。行全体の編集は動かすので、比べから外す
    s.set_auto_filter(None).unwrap()
    s
  }
  for i in 0..<200 {
    let at = next(12)
    let count = 1 + next(3)
    let axis : @core.Axis = if next(2) == 0 { Rows } else { Cols }
    let full : @core.Across = match axis {
      Rows => Band(first=0, last=@core.MAX_COLS - 1)
      Cols => Band(first=0, last=@core.MAX_ROWS - 1)
    }
    let insert = next(2) == 0
    fn make(across : @core.Across) -> @core.LineEdit {
      if insert {
        Insert(axis~, at~, count~, across~)
      } else {
        Delete(axis~, at~, count~, across~)
      }
    }
    let a = sheet()
    let b = sheet()
    let ra = a.apply_line_edit("S", make(Whole), keep_formulas)
    let rb = b.apply_line_edit("S", make(full), keep_formulas)
    let msg = "\{i} \{label(make(Whole))} \{axis is Rows}"
    assert_eq(ra is Ok(_), rb is Ok(_), msg~)
    assert_eq(sheet_view(a.sheet()), sheet_view(b.sheet()), msg~)
  }
}

///|
test "削除の後に変えた単位は戻さず、NotRestored で返し、ほかの単位は戻す" {
  let wb = @core.Workbook::new()
  wb.add_sheet(edit_sheet()) |> ignore
  let s = wb.sheet("S").unwrap()
  // 3 行目から 5 行目を消すと、結合 A3:B5 と D3:D4 が消え、入力規則 C5:C8 が縮む
  let (_, d) = wb
    .setup_writer()
    .delete_lines("S", del(2, 3), keep_formulas)
    .unwrap()
  wb.setup_writer().add_merge(s, rng("F1:F2")).unwrap()
  let (_, skipped) = wb
    .setup_writer()
    .undo_delete(d.unwrap(), keep_formulas)
    .unwrap()
  assert_eq(skipped, [Layout("S", Merges)])
  assert_eq(s.merges().map(r => r.to_a1()), ["F1:F2"])
  assert_eq(s.validations().map(v => v.ranges.map(r => r.to_a1())), [["C5:C8"]])
}

///|
test "delete_lines は削除だけ控えを返し、restoring_edit は同じ所への挿入" {
  let wb = @core.Workbook::new()
  wb.add_sheet(edit_sheet()) |> ignore
  let (_, none) = wb
    .setup_writer()
    .delete_lines("S", ins(2, 1), keep_formulas)
    .unwrap()
  assert_true(none is None)
  let (_, d) = wb
    .setup_writer()
    .delete_lines(
      "s",
      Delete(axis=Cols, at=1, count=2, across=Whole),
      keep_formulas,
    )
    .unwrap()
  let d = d.unwrap()
  assert_eq(d.sheet(), "S")
  assert_eq(d.restoring_edit(), Insert(axis=Cols, at=1, count=2, across=Whole))
}

///|
test "セルの削除を元に戻しても、削除の後に帯の外へ書いた値と行の高さは残る" {
  // (消す範囲, 向き, 後で書く帯の外のセル)
  let cases : Array[(String, @core.CellShift, String)] = [
    ("B5:C5", Up, "A5"),
    ("B5:C5", Up, "D7"),
    ("B1:B2", Left, "B9"),
    ("B1:B2", Left, "A3"),
  ]
  for c in cases {
    let wb = @core.Workbook::new()
    let s = @core.SheetDraft::new("S")
    for a in ["A1", "B1", "C1", "A5", "B5", "C5", "D7", "B9", "A3"] {
      s.set(at(a), @core.Cell::new(Number(1.0))).unwrap()
    }
    wb.add_sheet(s) |> ignore
    let s = wb.sheet("S").unwrap()
    let edit = @core.LineEdit::cells(rng(c.0), c.1)
    let (_, d) = wb
      .setup_writer()
      .delete_lines("S", edit, keep_formulas)
      .unwrap()
    wb.setup_writer().set(s, at(c.2), @core.Cell::new(Number(99.0))).unwrap()
    wb
    .setup_writer()
    .set_row_info(
      s,
      4,
      Some({
        height: Some(Custom(40.0)),
        hidden: false,
        style: None,
        outline_level: 0,
        collapsed: false,
      }),
    )
    .unwrap()
    let (_, skipped) = wb
      .setup_writer()
      .undo_delete(d.unwrap(), keep_formulas)
      .unwrap()
    assert_eq(skipped, [], msg=c.0)
    assert_eq(s.get(at(c.2)).map(x => x.value), Some(Number(99.0)), msg=c.0)
    assert_eq(s.row_info(4).bind(i => i.height), Some(Custom(40.0)), msg=c.0)
    // 消えたセルは戻る
    let first = rng(c.0).start
    assert_eq(s.get(first).map(x => x.value), Some(Number(1.0)), msg=c.0)
  }
}

///|
test "削除の控えの line_index は、その削除が line_edits の何番目か" {
  let wb = @core.Workbook::new()
  wb.add_sheet(edit_sheet()) |> ignore
  let w = wb.setup_writer()
  w.apply(Lines("S", ins(0, 1)), keep_all).unwrap() |> ignore
  w.apply(Sheet(Add(name="T")), keep_all).unwrap() |> ignore
  let d = w.delete_lines("S", del(2, 1), keep_formulas).unwrap().1.unwrap()
  assert_eq(d.line_index(), 1)
  assert_eq(wb.line_edits()[d.line_index()], ("S", del(2, 1)))
}
