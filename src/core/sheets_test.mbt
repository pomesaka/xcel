///|
/// テスト用の書き換え。式の中の `Old!` を to の名前か `#REF!` にする（@formula に依らないため、文字で置き換える）。
fn fake_rewrite(from : String, to : String?) -> @core.FormulaRewrite {
  fn(text, _, _, _) {
    if text == "BAD" {
      return None
    }
    Some(
      text.replace_all(
        old=from + "!",
        new=match to {
          Some(t) => t + "!"
          None => "#REF!"
        },
      ),
    )
  }
}

///|
fn sheets_book() -> @core.Workbook {
  let wb = @core.Workbook::new()
  let a = @core.SheetDraft::new("A")
  let old = @core.SheetDraft::new("Old")
  a.set(
    @core.CellRef::parse("A1").unwrap(),
    @core.Cell::new(Number(1.0), formula=@core.Formula::normal("Old!A1")),
  )
  |> ignore
  wb.add_sheet(a) |> ignore
  wb.add_sheet(old) |> ignore
  wb.add_sheet(@core.SheetDraft::new("C")) |> ignore
  wb
  .add_defined_name({
    name: "top",
    local_sheet: None,
    formula: "Old!$A$1",
    hidden: false,
  })
  .unwrap()
  wb
  .add_defined_name({
    name: "mine",
    local_sheet: Some(1),
    formula: "Old!$B$1",
    hidden: false,
  })
  .unwrap()
  wb
  .add_defined_name({
    name: "last",
    local_sheet: Some(2),
    formula: "C!$A$1",
    hidden: false,
  })
  .unwrap()
  wb
}

///|
fn formula_at(wb : @core.Workbook, sheet : String, a1 : String) -> String? {
  wb
  .sheet(sheet)
  .unwrap()
  .get(@core.CellRef::parse(a1).unwrap())
  .bind(c => c.formula)
  .map(f => f.text)
}

///|
test "CellWriter::apply_sheet_edit: 足す、名前を変える、消す。式と名前の定義を書き換え、編集を記録する" {
  let wb = sheets_book()
  let r = wb
    .setup_writer()
    .apply_sheet_edit(
      Rename(from="old", to="New"),
      fake_rewrite("Old", Some("New")),
    )
    .unwrap()
  assert_eq(r.rewritten, [("A", @core.CellRef::parse("A1").unwrap())])
  assert_eq(wb.sheets().map(s => s.name()), ["A", "New", "C"])
  assert_eq(formula_at(wb, "A", "A1"), Some("New!A1"))
  assert_eq(wb.defined_names().map(d => (d.name, d.local_sheet, d.formula)), [
    ("top", None, "New!$A$1"),
    ("mine", Some(1), "New!$B$1"),
    ("last", Some(2), "C!$A$1"),
  ])
  let r = wb
    .setup_writer()
    .apply_sheet_edit(Delete(name="New"), fake_rewrite("New", None))
    .unwrap()
  assert_eq(r.rewritten, [("A", @core.CellRef::parse("A1").unwrap())])
  assert_eq(wb.sheets().map(s => s.name()), ["A", "C"])
  assert_eq(formula_at(wb, "A", "A1"), Some("#REF!A1"))
  // このシートだけの名前は消え、後ろのシートの位置は詰まる
  assert_eq(wb.defined_names().map(d => (d.name, d.local_sheet, d.formula)), [
    ("top", None, "#REF!$A$1"),
    ("last", Some(1), "C!$A$1"),
  ])
  wb
  .setup_writer()
  .apply_sheet_edit(Add(name="D"), fake_rewrite("", None))
  .unwrap()
  |> ignore
  assert_eq(wb.sheets().map(s => s.name()), ["A", "C", "D"])
  assert_eq(wb.sheet_edits(), [
    (0, Rename(from="old", to="New")),
    (0, Delete(name="New")),
    (0, Add(name="D")),
  ])
}

///|
test "CellWriter::apply_sheet_edit: 断るときはブックを変えない" {
  // (名前, 編集, 断る理由)
  let cases : Array[(String, @core.SheetEdit, @core.ModelError)] = [
    ("足す名前が重なる", Add(name="a"), DuplicateSheetName("a")),
    (
      "足す名前が決まりに合わない",
      Add(name="x/y"),
      InvalidSheetName("x/y"),
    ),
    (
      "無いシートの名前を変える",
      Rename(from="Z", to="Y"),
      NoSheet("Z"),
    ),
    (
      "ほかのシートと重なる",
      Rename(from="Old", to="c"),
      DuplicateSheetName("c"),
    ),
    (
      "長すぎる",
      Rename(from="Old", to="1234567890123456789012345678901234"),
      InvalidSheetName("1234567890123456789012345678901234"),
    ),
    ("無いシートを消す", Delete(name="Z"), NoSheet("Z")),
    ("無いシートを移す", Move(name="Z", from=0, to=1), NoSheet("Z")),
    (
      "見た位置と今の位置が違う",
      Move(name="Old", from=0, to=2),
      StaleSheetPosition("Old", 0),
    ),
    (
      "移す先が先頭より前",
      Move(name="Old", from=1, to=-1),
      SheetPositionOutOfRange(-1),
    ),
    (
      "移す先がシートの数",
      Move(name="Old", from=1, to=3),
      SheetPositionOutOfRange(3),
    ),
  ]
  for c in cases {
    let wb = sheets_book()
    assert_eq(
      wb.setup_writer().apply_sheet_edit(c.1, fake_rewrite("Old", Some("X"))),
      Err(c.2),
      msg=c.0,
    )
    assert_eq(wb.sheets().map(s => s.name()), ["A", "Old", "C"], msg=c.0)
    assert_eq(wb.sheet_edits(), [], msg=c.0)
  }
  // 読めない式があれば、どのシートも名前の定義も変えない
  let wb = sheets_book()
  wb
  .setup_writer()
  .set(
    wb.sheet("C").unwrap(),
    @core.CellRef::parse("B2").unwrap(),
    @core.Cell::new(Empty, formula=@core.Formula::normal("BAD")),
  )
  |> ignore
  assert_true(
    wb
    .setup_writer()
    .apply_sheet_edit(Delete(name="Old"), fake_rewrite("Old", None))
    is Err(UnreadableFormula(_, _)),
  )
  assert_eq(wb.sheets().map(s => s.name()), ["A", "Old", "C"])
  assert_eq(formula_at(wb, "A", "A1"), Some("Old!A1"))
  assert_eq(wb.defined_names().length(), 3)
  // 見えるシートが無くなる削除は断る
  let wb = @core.Workbook::new()
  wb.add_sheet(@core.SheetDraft::new("Only")) |> ignore
  let hidden = @core.SheetDraft::new("Hidden")
  hidden.sheet().set_visibility(Hidden)
  wb.add_sheet(hidden) |> ignore
  assert_eq(
    wb
    .setup_writer()
    .apply_sheet_edit(Delete(name="Only"), fake_rewrite("Only", None)),
    Err(LastVisibleSheet("Only")),
  )
  assert_true(
    wb
    .setup_writer()
    .apply_sheet_edit(Delete(name="Hidden"), fake_rewrite("Hidden", None))
    is Ok(_),
  )
}

///|
test "apply_sheet_edit: History は足せず、その名前にも変えられない。同じ綴りへの変更は記録しない" {
  let wb = @core.Workbook::new()
  wb.add_sheet(@core.SheetDraft::new("S")) |> ignore
  let keep : @core.FormulaRewrite = (_, _, _, _) => None
  assert_eq(
    wb.setup_writer().apply_sheet_edit(Add(name="history"), keep).map(_ => ()),
    Err(InvalidSheetName("history")),
  )
  assert_eq(
    wb
    .setup_writer()
    .apply_sheet_edit(Rename(from="S", to="History"), keep)
    .map(_ => ()),
    Err(InvalidSheetName("History")),
  )
  assert_true(
    wb.setup_writer().apply_sheet_edit(Rename(from="s", to="S"), keep) is Ok(_),
  )
  assert_eq(wb.sheet_edits().length(), 0)
}

///|
test "CellWriter::apply_sheet_edit: 名前の変更で、ほかのシートの表の計算列と集計の式も書き換える" {
  let wb = sheets_book()
  wb
  .add_table("A", {
    name: "Sales",
    range: @core.Range::parse("C1:C3").unwrap(),
    header_rows: 1,
    totals_rows: 1,
    columns: [
      {
        name: "a",
        calculated: Some("Old!A1*2"),
        totals_formula: Some("Old!B1"),
      },
    ],
    auto_filter: None,
  })
  .unwrap()
  wb
  .setup_writer()
  .apply_sheet_edit(
    Rename(from="Old", to="New"),
    fake_rewrite("Old", Some("New")),
  )
  .unwrap()
  |> ignore
  let c = wb.sheet("A").unwrap().tables()[0].columns[0]
  assert_eq(
    (c.calculated, c.totals_formula),
    (Some("New!A1*2"), Some("New!B1")),
  )
}

///|
test "シートの名前の変更は、式のセルの無いシートの、規則か表だけにある式も書き換える" {
  let r = @core.Range::parse("A1:A2").unwrap()
  // (何か, シート C に足す, シート C の式を読む, 変更の後の式)。C には式のセルが無い
  let cases : Array[
    (
      String,
      (@core.Workbook) -> Unit,
      (@core.Sheet) -> Array[String],
      Array[String],
    ),
  ] = [
    (
      "条件付き書式だけ",
      wb => {
        wb
        .sheet("C")
        .unwrap()
        .add_conditional_format({
          ranges: [r],
          rules: [
            {
              kind: Expression("Old!A1>0"),
              priority: 1,
              stop_if_true: false,
              dxf: None,
            },
          ],
        })
        .unwrap()
      },
      s => s.conditional_formats().map(cf => cf.rules[0].kind.formulas()[0]),
      ["New!A1>0"],
    ),
    (
      "入力規則だけ",
      wb => {
        wb
        .sheet("C")
        .unwrap()
        .add_validation({
          ranges: [r],
          kind: Custom("Old!B1>0"),
          allow_blank: true,
          show_dropdown: false,
          error_style: Stop,
          show_prompt: false,
          show_error: false,
          prompt: None,
          error: None,
        })
        .unwrap()
      },
      s => s.validations().map(dv => dv.kind.formulas()[0]),
      ["New!B1>0"],
    ),
    (
      "表の計算列だけ",
      wb => {
        wb
        .add_table("C", {
          name: "T",
          range: @core.Range::parse("C1:C3").unwrap(),
          header_rows: 1,
          totals_rows: 0,
          columns: [
            { name: "a", calculated: Some("Old!A1*2"), totals_formula: None, },
          ],
          auto_filter: None,
        })
        .unwrap()
      },
      s => s.tables().filter_map(t => t.columns[0].calculated),
      ["New!A1*2"],
    ),
  ]
  for c in cases {
    let wb = sheets_book()
    (c.1)(wb)
    wb
    .setup_writer()
    .apply_sheet_edit(
      Rename(from="Old", to="New"),
      fake_rewrite("Old", Some("New")),
    )
    .unwrap()
    |> ignore
    assert_eq((c.2)(wb.sheet("C").unwrap()), c.3, msg=c.0)
  }
}

///|
test "CellWriter::apply_sheet_edit: 並べ替えは並びを変え、localSheetId を同じシートに付け替え、式を変えない" {
  // (名前, 編集, 後の並び, 後の名前ごとの localSheetId)
  let cases : Array[(String, @core.SheetEdit, Array[String], Array[Int32?])] = [
    (
      "先頭を最後へ",
      Move(name="A", from=0, to=2),
      ["Old", "C", "A"],
      [None, Some(0), Some(1)],
    ),
    (
      "最後を先頭へ",
      Move(name="c", from=2, to=0),
      ["C", "A", "Old"],
      [None, Some(2), Some(0)],
    ),
    (
      "間を後ろへ",
      Move(name="Old", from=1, to=2),
      ["A", "C", "Old"],
      [None, Some(2), Some(1)],
    ),
  ]
  for c in cases {
    let (what, edit, order, locals) = c
    let wb = sheets_book()
    // 書き換えない関数を渡す（3D 参照の端の書き換えは @formula の sheet_edit_rewrite が決める）
    let r = wb.setup_writer().apply_sheet_edit(edit, fake_rewrite("Nope", None))
    assert_true(r is Ok({ rewritten: [], }), msg=what)
    assert_eq(wb.sheets().map(s => s.name()), order, msg=what)
    assert_eq(wb.defined_names().map(d => d.local_sheet), locals, msg=what)
    assert_eq(formula_at(wb, "A", "A1"), Some("Old!A1"), msg=what)
    assert_eq(wb.sheet_edits(), [(0, edit)], msg=what)
  }
}

///|
test "CellWriter::apply_sheet_edit: 同じ位置への並べ替えは何もせず、記録しない" {
  let wb = sheets_book()
  let r = wb
    .setup_writer()
    .apply_sheet_edit(Move(name="Old", from=1, to=1), fake_rewrite("", None))
  assert_true(r is Ok(_))
  assert_eq(wb.sheets().map(s => s.name()), ["A", "Old", "C"])
  assert_eq(wb.sheet_edits(), [])
}

///|
test "sheet_index_after_move と names_after_sheet_move: 動かしたシートは to へ、間のシートは 1 つずれる" {
  // (from, to, 元の位置ごとの後の位置)
  let cases : Array[(Int32, Int32, Array[Int32])] = [
    (0, 3, [3, 0, 1, 2, 4]),
    (3, 0, [1, 2, 3, 0, 4]),
    (1, 2, [0, 2, 1, 3, 4]),
    (4, 4, [0, 1, 2, 3, 4]),
  ]
  for c in cases {
    let (from, to, want) = c
    let got = [0, 1, 2, 3, 4].map(k => @core.sheet_index_after_move(k, from, to))
    assert_eq(got, want, msg="\{from}->\{to}")
    let names : Array[@core.DefinedName] = [0, 1, 2, 3, 4].map(k => {
      name: "n\{k}",
      local_sheet: Some(k),
      formula: "1",
      hidden: false,
    })
    names.push({ name: "all", local_sheet: None, formula: "1", hidden: false, })
    let after = @core.names_after_sheet_move(names, from, to)
    assert_eq(after.map(d => d.local_sheet), want.map(k => Some(k)) + [None])
  }
}

///|
test "sheet_index_after_move: 移して逆に移すと元の位置に戻る（乱数）" {
  let rand = @random.Rand()
  for _ in 0..<200 {
    let n = rand.int(limit=8) + 1
    let from = rand.int(limit=n)
    let to = rand.int(limit=n)
    let all : Array[Int32] = (0).until(n).collect()
    let after = all.map(k => @core.sheet_index_after_move(k, from, to))
    // 位置は並びの入れ替え（重ならず、0..n-1 の全部）
    let sorted = after.copy()
    sorted.sort()
    assert_eq(sorted, all)
    let back = after.map(k => @core.sheet_index_after_move(k, to, from))
    assert_eq(back, all)
  }
}

///|
test "BookEdit::inverse と locate: 並べ替えの逆は元の位置への並べ替えで、セルは動かない" {
  let e : @core.BookEdit = Sheet(Move(name="S", from=1, to=3))
  assert_eq(e.inverse(), Some(Sheet(Move(name="S", from=3, to=1))))
  assert_eq(e.locate("S", @core.CellRef::parse("B2").unwrap()), Stays)
}
