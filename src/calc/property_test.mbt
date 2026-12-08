///|
/// 決まった種から乱数を出す（線形合同法）。
struct Rng {
  mut state : UInt64
}

///|
fn Rng::next(self : Rng, n : Int32) -> Int32 {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  ((self.state >> 33).to_int() & 0x7fffffff) % n
}

///|
/// 2 シートの 6×6 のセルの i 番目（0〜71）の番地。
fn addr(i : Int32) -> String {
  let sheet = if i >= 36 { "Sheet2!" } else { "" }
  let j = i % 36
  sheet + @core.col_to_letters(j % 6) + (j / 6 + 1).to_string()
}

///|
/// 式に書く番地。式が Sheet2 にあっても Sheet1 を指すよう、シート名をいつも付ける。
fn ref_of(i : Int32) -> String {
  if i >= 36 {
    addr(i)
  } else {
    "Sheet1!" + addr(i)
  }
}

///|
/// i 番目のセルの中身。式は i より前のセルだけを読むので、循環はできない。
fn random_spec(rng : Rng, i : Int32) -> Spec {
  if i == 0 || rng.next(3) == 0 {
    return V(n(rng.next(10).to_double()))
  }
  let a = ref_of(rng.next(i))
  let b = ref_of(rng.next(i))
  // 同じ行で t から右へ、i より前に収まるセルの数（1 以上）
  let t = rng.next(i)
  let room = @cmp.minimum(6 - t % 6, i - t)
  // 前のセルの値で決まる 1〜room の数
  let width = "1+MOD(ABS(" + a + ")," + room.to_string() + ")"
  let f = match rng.next(8) {
    0 => a + "+" + b
    1 => {
      // 同じシートの中で、前のセルを左上にした小さな範囲
      let j = rng.next(i)
      if (j >= 36) != (i >= 36) {
        a + "*2"
      } else {
        "SUM(" + ref_of(j) + ":" + ref_of(j) + ")+" + b
      }
    }
    2 => "IF(" + a + ">4," + b + ",1)"
    3 => {
      // OFFSET で、式に書かない前のセルを読む
      let base = if t >= 36 { "Sheet2!A1" } else { "Sheet1!A1" }
      let j = t % 36
      "OFFSET(" +
      base +
      "," +
      (j / 6).to_string() +
      "," +
      (j % 6).to_string() +
      ")+1"
    }
    // 前のセルの値で幅が変わる OFFSET
    4 => "SUM(OFFSET(" + ref_of(t) + ",0,0,1," + width + "))"
    // 片方の枝だけの OFFSET
    5 => "IF(" + b + ">4,SUM(OFFSET(" + ref_of(t) + ",0,0,1," + width + ")),0)"
    // 右の端を INDEX で決める `:`
    6 =>
      "SUM(" +
      ref_of(t) +
      ":INDEX(" +
      ref_of(t) +
      ":" +
      ref_of(t + room - 1) +
      ",1," +
      width +
      "))"
    // OFFSET の名前（Sheet1 の A1 から、A1 の値で決まる幅）。A1:C1 より後のセルだけが読める
    _ => if i >= 3 { "SUM(動的)+" + b } else { b + "+1" }
  }
  F(f, Empty)
}

///|
/// 乱数のテストの定義された名前。読むのは Sheet1 の A1:C1 だけ。
let property_names : Array[(String, Int32?, String)] = [
  ("動的", None, "OFFSET(Sheet1!$A$1,0,0,1,1+MOD(ABS(Sheet1!$A$1),3))"),
]

///|
/// 配列数式の置き場。どれも 6×6 の外にあり、6×6 のセルを読む。
let array_slots : Array[String] = ["H1:H3", "I1:K1", "H5:I6"]

///|
/// 配列数式の置き場 slot に入れる式。
fn random_array(rng : Rng, slot : Int32) -> String {
  let r = @core.Range::parse(array_slots[slot]).unwrap()
  let h = r.end.row - r.start.row + 1
  let w = r.end.col - r.start.col + 1
  let t = rng.next(36 - 6 * h)
  let src = "Sheet1!" + addr(t)
  match rng.next(3) {
    0 => "OFFSET(" + src + ",0,0," + h.to_string() + "," + w.to_string() + ")*2"
    // 6×6 の値で高さが変わる。足りない所は #N/A
    1 =>
      "OFFSET(" +
      src +
      ",0,0,1+MOD(ABS(Sheet1!" +
      addr(rng.next(36)) +
      ")," +
      h.to_string() +
      ")," +
      w.to_string() +
      ")+1"
    _ => "SUM(" + src + ":" + addr(t + 6) + ")"
  }
}

///|
/// 配列数式の置き場と、それを読む式のセル。
let array_cells : Array[String] = [
  "H1", "H2", "H3", "I1", "J1", "K1", "H5", "H6", "I5", "I6", "L1",
]

///|
fn put_array(book : @core.Workbook, slot : Int32, f : String) -> Unit {
  let r = @core.Range::parse(array_slots[slot]).unwrap()
  book
  .setup_writer()
  .set(
    book.sheet("Sheet1").unwrap(),
    r.start,
    array_formula(f, array_slots[slot]),
  )
  .unwrap()
}

///|
/// こぼれる式の持ち主と、こぼせる最も大きい高さと幅。範囲は N1:O3 と N5:P6 で重ならない
/// （2 つの式が同じ空のセルへこぼすときの決め方は、計算の順で変わるため）。
let spill_slots : Array[(String, Int32, Int32)] = [("N1", 3, 2), ("N5", 2, 3)]

///|
/// こぼれる範囲を塞いだり空けたりするセル
let spill_blockers : Array[String] = ["O2", "P6"]

///|
/// こぼれる式の置き場 slot に入れる式。6×6 の値で大きさが変わる式、決まった大きさの範囲、1 つの値。
fn random_spill(rng : Rng, slot : Int32) -> String {
  let (_, h, w) = spill_slots[slot]
  match rng.next(3) {
    0 =>
      "SEQUENCE(1+MOD(ABS(Sheet1!" +
      addr(rng.next(36)) +
      ")," +
      h.to_string() +
      "),1+MOD(ABS(Sheet1!" +
      addr(rng.next(36)) +
      ")," +
      w.to_string() +
      "))"
    1 => {
      let t = rng.next(7 - h) * 6 + rng.next(7 - w)
      "Sheet1!" + addr(t) + ":" + addr(t + (h - 1) * 6 + w - 1) + "*2"
    }
    _ => "Sheet1!" + addr(rng.next(36)) + "+1"
  }
}

///|
fn spill_cell(at : @core.CellRef, f : String) -> @core.Cell {
  @core.Cell::new(Empty, formula={
    text: f,
    kind: Spill({ start: at, end: at, }),
  })
}

///|
/// こぼれる式と塞ぐセルを、計算する前のブックに置く。
fn put_spills(
  book : @core.Workbook,
  spills : Array[String],
  blockers : Array[@core.Value],
) -> Unit {
  let sheet = book.sheet("Sheet1").unwrap()
  for s, f in spills {
    let at = @core.CellRef::parse(spill_slots[s].0).unwrap()
    book.setup_writer().set(sheet, at, spill_cell(at, f)).unwrap()
  }
  for b, v in blockers {
    book
    .setup_writer()
    .set(
      sheet,
      @core.CellRef::parse(spill_blockers[b]).unwrap(),
      @core.Cell::new(v),
    )
    .unwrap()
  }
}

///|
/// 比べるセルの値の写し。こぼれる範囲は、こぼれたセルと塞ぐセルを含む N1:P6 の全部。
fn snapshot(book : @core.Workbook) -> Array[(String, @core.Value)] {
  let out = (0).until(72).map(i => (addr(i), value(book, addr(i)))).collect()
  for c in array_cells {
    out.push((c, value(book, c)))
  }
  for col in ["N", "O", "P"] {
    for row in 1..<=6 {
      let c = col + row.to_string()
      out.push((c, value(book, c)))
    }
  }
  out.push(("L2", value(book, "L2")))
  out
}

///|
test "書き換えを重ねても、下流だけの計算は全部の計算し直しと同じ値になり、changed は値の変わったセルと一致する" {
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64(), }
    let specs = (0).until(72).map(i => (addr(i), random_spec(rng, i))).collect()
    specs.push(("L1", F("SUM(H1:K6)", Empty)))
    specs.push(("L2", F("SUM(N1:P6)", Empty)))
    let arrays = (0).until(3).map(s => random_array(rng, s)).collect()
    let spills = (0).until(2).map(s => random_spill(rng, s)).collect()
    let blockers : Array[@core.Value] = spill_blockers.map(_ => {
      if rng.next(2) == 0 {
        Empty
      } else {
        n(rng.next(10).to_double())
      }
    })
    let book = book_of(specs, names=property_names)
    for s in 0..<3 {
      put_array(book, s, arrays[s])
    }
    put_spills(book, spills, blockers)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let final_specs = specs.copy()
    for step in 0..<10 {
      let before = snapshot(book)
      let (written, r) = if rng.next(4) == 0 {
        // こぼれる式を書き換えるか、塞ぐセルに書く（空にもする）
        if rng.next(2) == 0 {
          let s = rng.next(2)
          spills[s] = random_spill(rng, s)
          let at = @core.CellRef::parse(spill_slots[s].0).unwrap()
          (
            at.to_a1(),
            calc.set_cell("Sheet1", at, spill_cell(at, spills[s])).unwrap(),
          )
        } else {
          let b = rng.next(2)
          blockers[b] = if rng.next(2) == 0 {
            Empty
          } else {
            n(rng.next(10).to_double())
          }
          (spill_blockers[b], set_value(calc, spill_blockers[b], blockers[b]))
        }
      } else if rng.next(4) == 0 {
        let s = rng.next(3)
        arrays[s] = random_array(rng, s)
        let at = @core.Range::parse(array_slots[s]).unwrap().start
        let r = calc
          .set_cell("Sheet1", at, array_formula(arrays[s], array_slots[s]))
          .unwrap()
        (at.to_a1(), r)
      } else {
        let i = rng.next(72)
        let spec = random_spec(rng, i)
        final_specs[i] = (addr(i), spec)
        match spec {
          V(v) => (addr(i), set_value(calc, addr(i), v))
          F(f, _) => (addr(i), set_formula(calc, addr(i), f))
        }
      }
      // 書いたセルの外で、値の変わったセル。書いたセルは、値でも式でも書いたときに値が変わる
      // （式は保存された値を持たずに書く）ので、changed に入るかは比べない
      let want = []
      for e in before {
        if value(book, e.0) != e.1 && e.0 != written {
          want.push(key(e.0))
        }
      }
      let got = r.changed.filter(k => k != key(written))
      want.sort()
      got.sort()
      assert_eq(
        got,
        want,
        msg="seed=\{seed} step=\{step} \{written} got=\{got.map(k => k.sheet + "!" + k.at.to_a1()).join(",")} want=\{want.map(k => k.sheet + "!" + k.at.to_a1()).join(",")}",
      )
    }
    let fresh = book_of(final_specs, names=property_names)
    for s in 0..<3 {
      put_array(fresh, s, arrays[s])
    }
    put_spills(fresh, spills, blockers)
    let r = @calc.Calc::new(fresh, today=0).recalc_all()
    assert_eq(r.circular, [])
    for e in snapshot(fresh) {
      assert_eq(value(book, e.0), e.1, msg="seed=\{seed} \{e.0}")
    }
  }
}
