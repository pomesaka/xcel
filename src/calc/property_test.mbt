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
  .sheet("Sheet1")
  .unwrap()
  .set(r.start, array_formula(f, array_slots[slot]))
  .unwrap()
}

///|
/// 比べるセルの値の写し。
fn snapshot(book : @core.Workbook) -> Array[(String, @core.Value)] {
  let out = (0).until(72).map(i => (addr(i), value(book, addr(i)))).collect()
  for c in array_cells {
    out.push((c, value(book, c)))
  }
  out
}

///|
test "書き換えを重ねても、下流だけの計算は全部の計算し直しと同じ値になり、changed は値の変わったセルと一致する" {
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64(), }
    let specs = (0).until(72).map(i => (addr(i), random_spec(rng, i))).collect()
    specs.push(("L1", F("SUM(H1:K6)", Empty)))
    let arrays = (0).until(3).map(s => random_array(rng, s)).collect()
    let book = book_of(specs, names=property_names)
    for s in 0..<3 {
      put_array(book, s, arrays[s])
    }
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let final_specs = specs.copy()
    for step in 0..<10 {
      let before = snapshot(book)
      let (written, r) = if rng.next(4) == 0 {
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
    let r = @calc.Calc::new(fresh, today=0).recalc_all()
    assert_eq(r.circular, [])
    for e in snapshot(fresh) {
      assert_eq(value(book, e.0), e.1, msg="seed=\{seed} \{e.0}")
    }
  }
}
