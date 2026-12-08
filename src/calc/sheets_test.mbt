///|
/// 再計算が SHEET と SHEETS に、ブックのシートの並びを渡す（Env の sheet_names）。
test "SHEET と SHEETS は、ブックのシートの並びと数を読む" {
  let book = book_of([
    ("A1", F("SHEETS()", Empty)),
    ("A2", F("SHEET(\"sheet2\")", Empty)),
    ("Sheet2!A1", F("SHEET()", Empty)),
    ("Sheet2!A2", F("SHEET(Sheet1!B1)", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "A1"), n(2.0))
  assert_eq(value(book, "A2"), n(2.0))
  assert_eq(value(book, "Sheet2!A1"), n(2.0))
  assert_eq(value(book, "Sheet2!A2"), n(1.0))
}

///|
/// 3D 参照の式と、3D 参照を指す名前を通す式のブック。Sheet1〜Sheet4 の A1 は 1、2、3、4。
fn cube_book() -> @core.Workbook {
  book_of(
    [
      ("A1", V(n(1.0))),
      ("Sheet2!A1", V(n(2.0))),
      ("Sheet3!A1", V(n(3.0))),
      ("Sheet4!A1", V(n(4.0))),
      ("B1", F("SUM(Sheet2:Sheet4!A1)", Empty)),
      ("B2", F("SUM(Sheet4:Sheet2!A1)", Empty)),
      ("B3", F("SUM(My3D)", Empty)),
      ("B4", F("SUM(Sheet1!A1)", Empty)),
      ("B5", F("SUM(Sheet4:Sheet4!A1)", Empty)),
    ],
    names=[("My3D", None, "Sheet2:Sheet4!A1")],
    sheets=["Sheet1", "Sheet2", "Sheet3", "Sheet4"],
  )
}

///|
test "3D 参照の式は、間か端のシートのセルを書けば計算し直し、並びの外のシートでは計算し直さない" {
  let book = cube_book()
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  for k in ["B1", "B2", "B3"] {
    assert_eq(value(book, k), n(9.0), msg=k)
  }
  // (書くセル, 計算し直す式)
  let cases = [
    ("Sheet3!A1", ["B1", "B2", "B3"]),
    ("Sheet4!A1", ["B1", "B2", "B3", "B5"]),
    ("A1", ["B4"]),
  ]
  for c in cases {
    let r = set_value(calc, c.0, n(100.0))
    assert_eq(r.changed, keys(c.1), msg=c.0)
  }
  assert_eq(value(book, "B1"), n(202.0))
}

///|
test "sheet_readers は、シートを間か端に含む 3D 参照の式（名前を通すものも）を返し、含まない式を返さない" {
  let book = cube_book()
  let calc = @calc.Calc::new(book, today=46000)
  assert_eq(calc.sheet_readers("sheet3"), keys(["B1", "B2", "B3"]))
  assert_eq(calc.sheet_readers("Sheet4"), keys(["B1", "B2", "B3", "B5"]))
  assert_eq(calc.sheet_readers("Nope"), [])
}

///|
/// 今のサーバー（cmd/xcel-serve/sheets.mbt）がシートの編集を当てる手順。Calc::apply の Sheet と同じ値になることを
/// 確かめるのに使う。比べるのは式、値、計算した値の印だけで、循環の印と Report.changed は比べない（Calc::apply は
/// 循環の印を名前の変更に合わせて残し、シートの削除を 1 回の計算でするので、サーバーと違う）。計算した値の印にも
/// 1 つ違いがある（テストの中に書いた）。この 3 つは、サーバーを Calc::apply に移すときに振る舞いの変更として分ける。
/// FIXME: cmd/xcel-serve/sheets.mbt が Calc::apply を通すようになったら消す
fn serve_sheet_edit(
  book : @core.Workbook,
  calc : @calc.Calc,
  edit : @core.SheetEdit,
) -> @calc.Calc {
  // サーバーは、名前の変更と削除のシートをブックの綴りに直してから当てる
  let canonical = (name : String) => book.sheet(name).unwrap().name()
  let edit : @core.SheetEdit = match edit {
    Rename(from~, to~) => Rename(from=canonical(from), to~)
    Delete(name~) => Delete(name=canonical(name))
    Add(..) => edit
  }
  let names_before = book.defined_names()
  let computed_before = calc.computed_cells()
  let sheet_readers = match edit {
    Delete(name~) => calc.sheet_readers(name)
    Add(..) | Rename(..) => []
  }
  let report = book
    .apply_sheet_edit(
      edit,
      @formula.sheet_edit_rewrite(edit, sheets=book.sheets().map(s => s.name())),
    )
    .unwrap()
  let calc = @calc.Calc::new(book, today=0)
  calc.keep_computed(
    computed_before.map(k => {
      match edit {
        Rename(from~, to~) if k.sheet == from => { sheet: to, at: k.at, }
        _ => k
      }
    }),
  )
  if edit is Delete(..) {
    let readers = report.rewritten.copy()
    for k in sheet_readers {
      if !readers.contains((k.sheet, k.at)) {
        readers.push((k.sheet, k.at))
      }
    }
    for k in calc.name_readers(names_before) {
      if !readers.contains((k.sheet, k.at)) {
        readers.push((k.sheet, k.at))
      }
    }
    for p in readers {
      guard book.sheet(p.0).bind(s => s.get(p.1)) is Some(cell) else {
        continue
      }
      calc.set_cell(p.0, p.1, cell).unwrap() |> ignore
    }
  }
  calc
}

///|
/// ブックの全部のセルの（シート, 番地, 式の綴り, 値）。
fn book_cells(
  book : @core.Workbook,
) -> Array[(String, String, String?, @core.Value)] {
  let out = []
  for s in book.sheets() {
    for p in s.cells() {
      out.push((s.name(), p.0.to_a1(), p.1.formula.map(f => f.text), p.1.value))
    }
  }
  out
}

///|
test "Calc::apply のシートの編集は、今のサーバーの手順と同じ式、値、計算した値の印になる" {
  let cells : Array[(String, Spec)] = [
    ("Zeta!A1", V(n(1.0))),
    ("Alpha!A1", F("Zeta!A1*10", Empty)),
    ("B!A1", V(n(5.0))),
    ("C!A1", V(n(7.0))),
    ("Zeta!D1", F("SUM(Alpha:C!A1)", Empty)),
    ("Alpha!B1", F("top+1", Empty)),
    ("Alpha!B2", F("twice", Empty)),
    ("Alpha!B3", F("SUM(B!A1:A3)", Empty)),
    ("Alpha!A2", F("A1+Zeta!A1", Empty)),
    ("Alpha!C1", F("SUM(OFFSET(B!A1,0,0,2,1))", Empty)),
    // Delete(Zeta) の後も、サーバーの手順と Calc::apply の両方が前の値のまま残す（#REF! にならない）。誤った値どうしの
    // 一致を固めている。src/calc/edits.mbt の Recalc の FIXME
    ("Alpha!C2", F("INDIRECT(\"Zeta!A1\")+1", Empty)),
    ("Alpha!C3", F("NOW()*0+C!A1", Empty)),
    ("C!B1", F("SEQUENCE(2)+Zeta!A1", Empty)),
  ]
  let names = [("top", None, "Zeta!$A$1"), ("twice", None, "top*2")]
  let sheets = ["Zeta", "Alpha", "B", "C"]
  // (シートの編集, Calc::apply だけが計算した値の印を付けるセル)
  let cases : Array[(Array[@core.SheetEdit], Array[String])] = [
    ([Rename(from="zeta", to="Zed")], []),
    ([Rename(from="Zeta", to="zeta")], []),
    // 3 つめの違い: シートの削除で #REF! になった式のうち、同じシートのセルも読む式（Alpha!A2 の A1+Zeta!A1）には、
    // Calc::apply だけが計算した値の印を付ける。値は同じ（下で比べる）
    ([Delete(name="Zeta")], ["Alpha!A2"]),
    ([Delete(name="B")], []),
    ([Add(name="New")], []),
    ([Rename(from="B", to="Bee"), Delete(name="Bee"), Add(name="B")], []),
  ]
  for i, c in cases {
    let (edits, marked_only_new) = c
    let book = book_of(cells, names~, sheets~)
    let twin = book_of(cells, names~, sheets~)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let mut old = @calc.Calc::new(twin, today=0)
    old.recalc_all() |> ignore
    for e in edits {
      calc.apply(Sheet(e)).unwrap() |> ignore
      old = serve_sheet_edit(twin, old, e)
    }
    assert_eq(book_cells(book), book_cells(twin), msg="\{i}")
    assert_eq(book.defined_names(), twin.defined_names(), msg="\{i}")
    let only_new = calc
      .computed_cells()
      .filter(k => !old.computed_cells().contains(k))
      .map(k => "\{k.sheet}!\{k.at.to_a1()}")
    let only_old = old
      .computed_cells()
      .filter(k => !calc.computed_cells().contains(k))
      .map(k => "\{k.sheet}!\{k.at.to_a1()}")
    assert_eq(only_new, marked_only_new, msg="\{i}")
    assert_eq(only_old, [], msg="\{i}")
  }
}
