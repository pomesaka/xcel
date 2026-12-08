///|
/// 乱数の行の編集のテストのセル（2 シートの 6×6 の i 番目）。式は i より前のセルだけを読む。
/// 行の編集は、参照を、読む側と読まれる側を同じだけずらすので、この順は編集の後も崩れない。
/// Sheet2 のセルだけが、Sheet1 の列全体（綴りの変わらない参照）を読む。
fn row_spec(rng : Rng, i : Int32) -> Spec {
  if i == 0 || rng.next(3) == 0 {
    return V(n(rng.next(10).to_double()))
  }
  let a = ref_of(rng.next(i))
  let b = ref_of(rng.next(i))
  let t = rng.next(i)
  let room = @cmp.minimum(6 - t % 6, i - t)
  // 前のセルの値で決まる 1〜room の数
  let width = "1+MOD(ABS(" + a + ")," + room.to_string() + ")"
  let f = match rng.next(if i >= 36 { 7 } else { 5 }) {
    0 => a + "+" + b
    // 評価で決まる参照。同じ行で右へ伸びるだけなので、行の編集でも読む順は崩れない
    6 | 4 if i < 36 || rng.next(2) == 0 =>
      "SUM(OFFSET(" + ref_of(t) + ",0,0,1," + width + "))"
    // 区切りは普通の範囲か端を切る参照（乱数を新しく引かず、t で選ぶ）
    // 端を切る参照は、シート名を前の端にだけ書く（xcel は `Sheet1!A1:.Sheet1!B1` を読まない）
    1 => {
      let last = ref_of(t + room - 1).split("!").collect().last().unwrap()
      "SUM(" +
      ref_of(t) +
      [":", ":.", ".:", ".:."][t % 4] +
      last.to_owned() +
      ")+" +
      b
    }
    2 => "ROW()*10+" + a
    3 => "IF(" + a + ">4," + b + ",1)"
    4 => "SUM(Sheet1!A:A)+" + b
    _ => "INDEX(Sheet1!A:A,3)+" + b
  }
  F(f, Empty)
}

///|
/// ブックの全部のセルの値。
fn all_values(book : @core.Workbook) -> Array[(String, String, @core.Value)] {
  let out = []
  for s in book.sheets() {
    for p in s.cells() {
      out.push((s.name(), p.0.to_a1(), p.1.value))
    }
  }
  out
}

///|
/// 今の式と値と定義された名前で作り直したブックを全部計算した値。
fn fresh_values(book : @core.Workbook) -> Array[(String, String, @core.Value)] {
  let copy = @core.Workbook::new()
  for s in book.sheets() {
    let t = @core.SheetDraft::new(s.name())
    for p in s.cells() {
      let cell = if p.1.formula is Some(_) {
        p.1.with_value(Empty)
      } else {
        p.1
      }
      t.set(p.0, cell).unwrap()
    }
    copy.add_sheet(t).unwrap() |> ignore
  }
  for d in book.defined_names() {
    copy.add_defined_name(d).unwrap()
  }
  @calc.Calc::new(copy, today=0).recalc_all() |> ignore
  all_values(copy)
}

///|
/// 乱数の直交する幅。半分は Whole、半分は 0..5 の中の帯（セルの挿入と削除）。
fn random_across(rng : Rng) -> @core.Across {
  if rng.next(2) == 0 {
    Whole
  } else {
    let first = rng.next(5)
    Band(first~, last=first + rng.next(3))
  }
}

///|
fn across_label(a : @core.Across) -> String {
  match a {
    Whole => "whole"
    Band(first~, last~) => "band \{first}..\{last}"
  }
}

///|
test "行の編集と書き込みを重ねても、要る式だけの計算は全部の計算し直しと同じ値になる" {
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64() + 1000UL, }
    let specs = (0).until(72).map(i => (addr(i), row_spec(rng, i))).collect()
    let book = book_of(specs)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    for step in 0..<10 {
      let what = if rng.next(2) == 0 {
        let sheet = if rng.next(3) == 0 { "Sheet2" } else { "Sheet1" }
        let at = rng.next(8)
        let count = 1 + rng.next(2)
        let insert = rng.next(2) == 0
        let across = random_across(rng)
        let edit : @core.LineEdit = if insert {
          Insert(axis=Rows, at~, count~, across~)
        } else {
          Delete(axis=Rows, at~, count~, across~)
        }
        // 帯の編集は、帯を一部だけ含む参照を変えないので、式が自分か下流を読む循環を作ることがある。循環の式は前の値を残し
        // （Excel の「前回の計算値」）、全部の計算し直しと値が違うので、そこで比べるのをやめる
        if calc.edit_lines(sheet, edit).unwrap().0.circular.length() > 0 {
          break
        }
        "\{sheet} \{if insert { "insert" } else { "delete" }} \{at} \{count} \{across_label(across)}"
      } else {
        let i = rng.next(72)
        match row_spec(rng, i) {
          V(v) => set_value(calc, addr(i), v) |> ignore
          F(f, _) => set_formula(calc, addr(i), f) |> ignore
        }
        "set \{addr(i)}"
      }
      assert_eq(
        all_values(book),
        fresh_values(book),
        msg="seed=\{seed} step=\{step} \{what}",
      )
    }
  }
}

///|
test "edit_lines は綴りの変わった式、動いた ROW()、動いたか消えたセルを読む式とその下流を計算し直し、ほかは残す" {
  // 保存された値（999 など）をわざと違えておき、計算し直さなかったセルは値が残ることで見る
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", V(n(2.0))),
    ("A3", V(n(3.0))),
    ("A4", V(n(4.0))),
    ("A5", V(n(5.0))),
    ("B1", F("SUM(A1:A5)", n(999.0))),
    ("C1", F("B1+1", n(999.0))),
    ("D3", F("ROW()", n(999.0))),
    ("D4", F("$A$1*2", n(777.0))),
    // 動かず綴りも変わらないが、評価で決まる参照が動いたセルを読む
    ("E1", F("OFFSET($A$1,3,0)", n(999.0))),
    ("Sheet2!A1", F("SUM(Sheet1!A:A)", n(999.0))),
    ("Sheet2!B1", F("Sheet1!A1+0", n(555.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc
  .edit_lines("Sheet1", Delete(axis=Rows, at=1, count=1, across=Whole))
  .unwrap()
  |> ignore
  // (セル, 値)
  let cases : Array[(String, @core.Value)] = [
    ("B1", n(13.0)),
    ("C1", n(14.0)),
    ("D2", n(2.0)),
    ("D3", n(777.0)),
    ("E1", n(5.0)),
    ("Sheet2!A1", n(13.0)),
    ("Sheet2!B1", n(555.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
}

///|
test "edit_lines の後の書き込みは、新しい依存でつながる" {
  let book = book_of([("A5", V(n(1.0))), ("C1", F("A5*2", n(2.0)))])
  let calc = @calc.Calc::new(book, today=0)
  calc
  .edit_lines("Sheet1", Insert(axis=Rows, at=0, count=1, across=Whole))
  .unwrap()
  |> ignore
  let f = book.sheet("Sheet1").unwrap().get(key("C2").at).bind(c => c.formula)
  assert_eq(f.map(f => f.text), Some("A6*2"))
  // (書くセル, 値, C2 が changed に入るか)
  let cases : Array[(String, Double, Bool)] = [
    ("A6", 10.0, true),
    ("A5", 7.0, false),
  ]
  for c in cases {
    let r = set_value(calc, c.0, n(c.1))
    assert_eq(r.changed.contains(key("C2")), c.2, msg=c.0)
  }
  assert_eq(value(book, "C2"), n(20.0))
}

///|
test "edit_lines が断るときは、値も式も記録も変えない" {
  // (シート, 編集, 断る理由の印)
  let cases : Array[(String, @core.LineEdit, String)] = [
    ("Nope", Insert(axis=Rows, at=0, count=1, across=Whole), "NoSheet"),
    ("Sheet1", Insert(axis=Rows, at=3, count=1, across=Whole), "SplitsArray"),
  ]
  for c in cases {
    let book = book_of([("A1", V(n(1.0))), ("C9", F("A1+1", n(2.0)))])
    book
    .setup_writer()
    .set(
      book.sheet("Sheet1").unwrap(),
      key("B3").at,
      array_formula("A1:A3", "B3:B5"),
    )
    .unwrap()
    let calc = @calc.Calc::new(book, today=0)
    let kind = match calc.edit_lines(c.0, c.1) {
      Err(NoSheet(_)) => "NoSheet"
      Err(Model(SplitsArray(_))) => "SplitsArray"
      _ => "other"
    }
    assert_eq(kind, c.2)
    let s = book.sheet("Sheet1").unwrap()
    assert_eq(
      s.get(key("C9").at).bind(c => c.formula).map(f => f.text),
      Some("A1+1"),
    )
    assert_eq(book.line_edits(), [])
  }
}

///|
test "列の edit_lines は綴りの変わった式、動いた COLUMN()、動いたか消えたセルを読む式とその下流を計算し直し、ほかは残す" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B1", V(n(2.0))),
    ("C1", V(n(3.0))),
    ("D1", V(n(4.0))),
    ("E1", V(n(5.0))),
    ("A2", F("SUM(A1:E1)", n(999.0))),
    ("A3", F("A2+1", n(999.0))),
    ("D3", F("COLUMN()", n(999.0))),
    ("A4", F("$A$1*2", n(777.0))),
    ("A5", F("OFFSET($A$1,0,3)", n(999.0))),
    ("Sheet2!A1", F("SUM(Sheet1!1:1)", n(999.0))),
    ("Sheet2!B1", F("Sheet1!A1+0", n(555.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc
  .edit_lines("Sheet1", Delete(axis=Cols, at=1, count=1, across=Whole))
  .unwrap()
  |> ignore
  let cases : Array[(String, @core.Value)] = [
    ("A2", n(13.0)),
    ("A3", n(14.0)),
    ("C3", n(3.0)),
    ("A4", n(777.0)),
    ("A5", n(5.0)),
    ("Sheet2!A1", n(13.0)),
    ("Sheet2!B1", n(555.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
}

///|
/// ブックの全部のセル（式と値と書式）。
fn all_cells(book : @core.Workbook) -> Array[(String, String, @core.Cell)] {
  let out = []
  for s in book.sheets() {
    for p in s.cells() {
      out.push((s.name(), p.0.to_a1(), p.1))
    }
  }
  out
}

///|
test "乱数の行か列の削除を元に戻すと、式も値も削除の前と同じで、続く書き込みも全部の計算し直しと同じ値になる" {
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64() + 7000UL, }
    let specs = (0).until(72).map(i => (addr(i), row_spec(rng, i))).collect()
    let book = book_of(specs, names=[("top", None, "Sheet1!$A$3:$B$4")])
    book
    .setup_writer()
    .set(
      book.sheet("Sheet2").unwrap(),
      key("F6").at,
      @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(top)")),
    )
    .unwrap()
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let before = all_cells(book)
    let sheet = if rng.next(3) == 0 { "Sheet2" } else { "Sheet1" }
    let at = rng.next(6)
    let count = 1 + rng.next(3)
    let across = random_across(rng)
    let edit : @core.LineEdit = if rng.next(2) == 0 {
      Delete(axis=Rows, at~, count~, across~)
    } else {
      Delete(axis=Cols, at~, count~, across~)
    }
    let what = "seed=\{seed} \{sheet} \{edit.axis() is Rows} \{at} \{count} \{across_label(across)}"
    let (report, deleted) = calc.edit_lines(sheet, edit).unwrap()
    let (_, skipped) = calc.undo_delete(deleted.unwrap()).unwrap()
    assert_eq(skipped, [], msg=what)
    assert_eq(all_cells(book), before, msg=what)
    // 循環のときは上の break と同じ理由で、続く書き込みの値を比べない
    if report.circular.length() > 0 {
      continue
    }
    // 戻した式と、戻した行か列を読む式が、依存でつながっている
    for _ in 0..<3 {
      let i = rng.next(72)
      match row_spec(rng, i) {
        V(v) => set_value(calc, addr(i), v) |> ignore
        F(f, _) => set_formula(calc, addr(i), f) |> ignore
      }
      assert_eq(
        all_values(book),
        fresh_values(book),
        msg="\{what} set \{addr(i)}",
      )
    }
  }
}

///|
test "undo_delete は、削除で #REF! になった式と名前を戻して計算し直し、削除の後に書き換えた式は戻さない" {
  let book = book_of(
    [
      ("A1", V(n(1.0))),
      ("A2", V(n(2.0))),
      ("A3", V(n(3.0))),
      ("B1", F("A2*10", n(20.0))),
      ("B3", F("SUM(mid)", n(2.0))),
      ("C1", F("A3+1", n(4.0))),
      ("Sheet2!A1", F("Sheet1!A2+100", n(102.0))),
    ],
    names=[("mid", None, "Sheet1!$A$2")],
  )
  let calc = @calc.Calc::new(book, today=0)
  let (_, deleted) = calc
    .edit_lines("Sheet1", Delete(axis=Rows, at=1, count=1, across=Whole))
    .unwrap()
  assert_eq(value(book, "B1"), Error(Ref))
  assert_eq(value(book, "Sheet2!A1"), Error(Ref))
  // 削除の後に C1（削除の後は A2+1、元の C1）を書き換える。戻すと C1 のまま、元の綴りに戻さない
  set_formula(calc, "C1", "A1+5") |> ignore
  let (_, skipped) = calc.undo_delete(deleted.unwrap()).unwrap()
  assert_eq(skipped, [Formula("Sheet1", key("C1").at)])
  // (セル, 式, 値)
  let cases : Array[(String, String?, @core.Value)] = [
    ("A2", None, n(2.0)),
    ("B1", Some("A2*10"), n(20.0)),
    ("B3", Some("SUM(mid)"), n(2.0)),
    ("C1", Some("A1+5"), n(6.0)),
    ("Sheet2!A1", Some("Sheet1!A2+100"), n(102.0)),
  ]
  for c in cases {
    let k = key(c.0)
    let cell = book.sheet(k.sheet).unwrap().get(k.at)
    assert_eq(cell.bind(x => x.formula).map(f => f.text), c.1, msg=c.0)
    assert_eq(value(book, c.0), c.2, msg=c.0)
  }
  assert_eq(book.defined_names().map(d => d.formula), ["Sheet1!$A$2"])
  // 戻した A2 を書き換えると、読む式に届く
  set_value(calc, "A2", n(7.0)) |> ignore
  assert_eq(value(book, "B1"), n(70.0))
  assert_eq(value(book, "B3"), n(7.0))
  assert_eq(value(book, "Sheet2!A1"), n(107.0))
}
