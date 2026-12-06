///|
test "循環参照を見つけ、値を変えずに circular に載せる" {
  // (セル, 循環に入る期待のセル)
  let cases : Array[(Array[(String, Spec)], Array[String])] = [
    ([("A1", F("A1+1", n(7.0)))], ["A1"]),
    ([("A1", F("B1", n(7.0))), ("B1", F("A1", n(7.0)))], ["A1", "B1"]),
    ([("A2", F("SUM(A1:A3)", n(7.0)))], ["A2"]),
    ([("A1", F("自分", n(7.0)))], ["A1"]),
    ([("A3", F("SUM(OFFSET(A1,0,0,3,1))", n(7.0)))], ["A3"]),
    (
      [("A1", F("Sheet2!A1", n(7.0))), ("Sheet2!A1", F("Sheet1!A1", n(7.0)))],
      ["A1", "Sheet2!A1"],
    ),
  ]
  for c in cases {
    let cells = c.0.copy()
    // 循環と関係の無い式も計算されることを見る
    cells.push(("Z1", F("1+1", Empty)))
    let book = book_of(cells, names=[("自分", None, "Sheet1!$A$1")])
    let r = @calc.Calc::new(book, today=0).recalc_all()
    assert_eq(r.circular, keys(c.1), msg=c.1.join(","))
    for k in c.1 {
      assert_eq(value(book, k), n(7.0), msg=k)
    }
    assert_eq(value(book, "Z1"), n(2.0))
  }
}

///|
test "書いて循環ができる、消える" {
  let book = book_of([("A1", V(n(1.0))), ("B1", F("A1+1", Empty))])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let r = set_formula(calc, "A1", "B1+1")
  assert_eq(r.circular, keys(["A1", "B1"]))
  let r = set_value(calc, "A1", n(5.0))
  assert_eq(r.circular, [])
  assert_eq(value(book, "B1"), n(6.0))
}

///|
test "評価で決まった範囲が自分を含むと循環になり、外れると計算する" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B1", V(n(2.0))),
    ("A3", F("SUM(OFFSET(A1,0,0,B1,1))", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "A3"), n(1.0))
  let r = set_value(calc, "B1", n(3.0))
  assert_eq(r.circular, keys(["A3"]))
  assert_eq(value(book, "A3"), n(1.0))
  let r = set_value(calc, "B1", n(1.0))
  assert_eq(r.circular, [])
  set_value(calc, "A1", n(4.0)) |> ignore
  assert_eq(value(book, "A3"), n(4.0))
}

///|
test "Calc::circular はブックで今の循環を持ち、計算していないセルの循環も残す" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B1", F("A1+1", Empty)),
    ("Sheet2!A1", F("Sheet2!B1", n(3.0))),
    ("Sheet2!B1", F("Sheet2!A1", n(4.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  assert_eq(calc.circular(), [])
  calc.recalc_all() |> ignore
  assert_eq(calc.circular(), keys(["Sheet2!A1", "Sheet2!B1"]))
  // 循環と関係の無いセルを書いても、ほかのシートの循環は残る（Report.circular は空）
  let r = set_value(calc, "A1", n(2.0))
  assert_eq(r.circular, [])
  assert_eq(calc.circular(), keys(["Sheet2!A1", "Sheet2!B1"]))
  // 循環の式を値に替えると、残りの式も計算し直して外れる
  set_value(calc, "Sheet2!A1", n(9.0)) |> ignore
  assert_eq(calc.circular(), [])
  assert_eq(value(book, "Sheet2!B1"), n(9.0))
}

///|
test "循環のセルは、前の値があれば残し、無ければ 0 にする" {
  // (書く式, 前の値, 循環のあとの A1 の値)
  let cases : Array[(String, @core.Value, @core.Value)] = [
    ("A1+1", n(7.0), n(7.0)),
    ("A1+1", Empty, n(0.0)),
    ("B1*2", n(5.0), n(5.0)),
  ]
  for c in cases {
    let book = book_of([("A1", F(c.0, c.1)), ("B1", F("A1", Empty))])
    @calc.Calc::new(book, today=0).recalc_all() |> ignore
    assert_eq(value(book, "A1"), c.2, msg=c.0)
  }
  // 打ったばかりの式は値が無いので 0。循環の相手の前の値は残す
  let book = book_of([("A1", V(n(1.0))), ("B1", F("A1+1", n(2.0)))])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let r = set_formula(calc, "A1", "B1+1")
  assert_eq(r.circular, keys(["A1", "B1"]))
  assert_eq(value(book, "A1"), n(0.0))
  assert_eq(value(book, "B1"), n(2.0))
}

///|
test "recalc_missing は保存された値のある循環を見つけ、値を変えない" {
  let book = book_of([
    ("A1", F("B1+1", n(7.0))),
    ("B1", F("A1+1", n(8.0))),
    ("C1", F("C1", n(3.0))),
    // 通らない枝で自分を読む式も、Excel と同じく循環にする。保存された値は変えない
    ("D1", F("IF(FALSE,D1,5)", n(99.0))),
    // 循環を読むだけの式は循環でない。保存された値を信じる
    ("F1", F("A1+1", n(99.0))),
    // 循環と関係の無い式の保存された値は信じる
    ("E1", F("1+1", n(42.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  let r = calc.recalc_missing()
  assert_eq(r.circular, keys(["A1", "B1", "C1", "D1"]))
  assert_eq(calc.circular(), keys(["A1", "B1", "C1", "D1"]))
  for
    c in [
      ("A1", 7.0),
      ("B1", 8.0),
      ("C1", 3.0),
      ("D1", 99.0),
      ("E1", 42.0),
      ("F1", 99.0),
    ] {
    assert_eq(value(book, c.0), n(c.1), msg=c.0)
  }
}

///|
test "行の編集で循環のセルの番地がずれ、消えた行の循環は外れる" {
  let book = book_of([
    ("A2", F("B2", n(1.0))),
    ("B2", F("A2", n(1.0))),
    ("A5", F("A5+1", n(1.0))),
    ("Sheet2!A2", F("Sheet2!A2", n(1.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  calc
  .edit_lines("Sheet1", Insert(axis=Rows, at=0, count=1, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(calc.circular(), keys(["A3", "B3", "A6", "Sheet2!A2"]))
  calc
  .edit_lines("Sheet1", Delete(axis=Rows, at=5, count=1, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(calc.circular(), keys(["A3", "B3", "Sheet2!A2"]))
  // 循環の片方の列を消すと、残った式は #REF! を読み、循環でなくなる
  calc
  .edit_lines("Sheet1", Delete(axis=Cols, at=1, count=1, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(calc.circular(), keys(["Sheet2!A2"]))
}

///|
/// 2 シートの 4×4 のセルの i 番目（0〜31）の番地。
fn cyc_addr(i : Int32) -> String {
  let sheet = if i >= 16 { "Sheet2!" } else { "Sheet1!" }
  let j = i % 16
  sheet + @core.col_to_letters(j % 4) + (j / 4 + 1).to_string()
}

///|
/// どのセルも読める式。読む先が値で変わる式（IF、OFFSET）は入れない（循環の値は書いた順で変わるため）。
fn cyc_spec(rng : Rng) -> Spec {
  match rng.next(4) {
    0 => V(n(rng.next(10).to_double()))
    1 => F("SUM(" + cyc_addr(rng.next(32)) + ")+1", Empty)
    2 =>
      F(
        "SUM(" + cyc_addr(rng.next(32)) + "," + cyc_addr(rng.next(32)) + ")",
        Empty,
      )
    _ => {
      let i = rng.next(32)
      let j = i - i % 16 + rng.next(16)
      let (a, b) = if i % 16 <= j % 16 { (i, j) } else { (j, i) }
      // 同じシートの範囲。右下が左上より左なら 1 つのセル
      let end = if a % 4 <= b % 4 {
        cyc_addr(b).split("!").last().unwrap().to_owned()
      } else {
        cyc_addr(a).split("!").last().unwrap().to_owned()
      }
      F("SUM(" + cyc_addr(a) + ":" + end + ")", Empty)
    }
  }
}

///|
/// 今のブックの式と値を、保存された値ごと写した新しいブック。
fn copy_book(book : @core.Workbook) -> @core.Workbook {
  let cells = []
  for s in book.sheets() {
    for e in s.cells() {
      let (at, c) = e
      let k = s.name() + "!" + at.to_a1()
      match c.formula {
        Some(f) => cells.push((k, F(f.text, c.value)))
        None => cells.push((k, V(c.value)))
      }
    }
  }
  book_of(cells)
}

///|
test "書き込みと行の編集を重ねても、circular は作り直したブックの全部の計算の循環と同じ" {
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64(), }
    let specs = (0).until(32).map(i => (cyc_addr(i), cyc_spec(rng))).collect()
    let book = book_of(specs)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    for step in 0..<12 {
      match rng.next(6) {
        0 => {
          let sheet = if rng.next(2) == 0 { "Sheet1" } else { "Sheet2" }
          let axis : @core.Axis = if rng.next(2) == 0 { Rows } else { Cols }
          let at = rng.next(4)
          let edit : @core.LineEdit = if rng.next(2) == 0 {
            Insert(axis~, at~, count=1, across=Whole)
          } else {
            Delete(axis~, at~, count=1, across=Whole)
          }
          calc.edit_lines(sheet, edit).unwrap() |> ignore
        }
        _ =>
          match cyc_spec(rng) {
            V(v) => set_value(calc, cyc_addr(rng.next(32)), v) |> ignore
            F(f, _) => set_formula(calc, cyc_addr(rng.next(32)), f) |> ignore
          }
      }
      let fresh = @calc.Calc::new(copy_book(book), today=0)
      let want = fresh.recalc_all().circular
      assert_eq(calc.circular(), want, msg="seed=\{seed} step=\{step}")
      // 保存された値のまま開いても、同じ循環を見つける
      let opened = @calc.Calc::new(copy_book(book), today=0)
      opened.recalc_missing() |> ignore
      assert_eq(
        opened.circular(),
        want,
        msg="開いた seed=\{seed} step=\{step} got=\{opened.circular().map(k => k.sheet + "!" + k.at.to_a1()).join(",")} want=\{want.map(k => k.sheet + "!" + k.at.to_a1()).join(",")}",
      )
    }
  }
}

///|
test "評価で決まる参照の循環が入力で外れると値を計算し直し、入力でできると循環に入る" {
  let book = book_of([
    ("C1", V(n(1.0))),
    ("D1", V(n(5.0))),
    ("A1", F("SUM(OFFSET(A2,-1,C1))", Empty)),
    ("B1", F("A1", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(calc.circular(), keys(["A1", "B1"]))
  // OFFSET の指す先が D1 に移り、循環でなくなる。A1 と、それを読む B1 を計算し直す
  let r = set_value(calc, "C1", n(3.0))
  assert_eq(r.circular, [])
  assert_eq(calc.circular(), [])
  assert_eq(value(book, "A1"), n(5.0))
  assert_eq(value(book, "B1"), n(5.0))
  // 指す先が B1 に戻ると、また循環になる
  let r = set_value(calc, "C1", n(1.0))
  assert_eq(r.circular, keys(["A1", "B1"]))
  assert_eq(calc.circular(), keys(["A1", "B1"]))
}

///|
test "位置だけを使う引数で自分を指す式は循環にせず、値を読む引数なら循環にする" {
  // (A2 の式, 循環か, 循環でなければ A2 の値)。A1 は 10、A3 は 30
  let cases : Array[(String, Bool, Double)] = [
    // 上のセルを読む OFFSET の基準に自分を渡す（実際のブックで多い形）
    ("OFFSET(A2,-1,0)+1", false, 11.0),
    ("SUM(OFFSET(A2,1,0))", false, 30.0),
    ("ROW(A2)", false, 2.0),
    ("COLUMN(A2)+ROWS(A1:A3)+COLUMNS(A2:B2)", false, 6.0),
    ("LEN(CELL(\"address\",A2))", false, 4.0),
    ("INDEX(A1:A3,1)+1", false, 11.0),
    // 値を読む
    ("CELL(\"contents\",A2)", true, 0.0),
    ("INDEX(A1:A3,2)+1", true, 0.0),
    ("SUM(OFFSET(A1,0,0,3,1))", true, 0.0),
    ("ROW(A2)+A2", true, 0.0),
    // 範囲の和
    ("AREAS((A2,A3))", false, 2.0),
    ("SUM((A1,A2))", true, 0.0),
    // 交差は重なりだけを読む。両側の範囲に自分があっても、重なりの外なら循環にしない
    ("SUM(A1:B3 B:B)", false, 0.0),
    ("SUM(A1:B3 A:A)", true, 0.0),
  ]
  for c in cases {
    let book = book_of([
      ("A1", V(n(10.0))),
      ("A2", F(c.0, Empty)),
      ("A3", V(n(30.0))),
    ])
    let calc = @calc.Calc::new(book, today=0)
    let r = calc.recalc_all()
    let want = if c.1 { keys(["A2"]) } else { [] }
    assert_eq(r.circular, want, msg=c.0)
    assert_eq(calc.circular(), want, msg=c.0)
    if !c.1 {
      assert_eq(value(book, "A2"), n(c.2), msg=c.0)
    }
  }
}

///|
test "開いたとき、自分を基準にする OFFSET の式は、保存された値があっても循環にしない" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", F("OFFSET(A2,-1,0)+1", n(2.0))),
    ("A3", F("OFFSET(A3,-1,0)+1", n(3.0))),
    ("B1", F("SUM(OFFSET(B1,0,0,1,1))", n(9.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  let r = calc.recalc_missing()
  assert_eq(r.circular, keys(["B1"]))
  assert_eq(calc.circular(), keys(["B1"]))
  // 書いても循環にしない
  set_value(calc, "A1", n(5.0)) |> ignore
  assert_eq(calc.circular(), keys(["B1"]))
  assert_eq(value(book, "A3"), n(7.0))
}
