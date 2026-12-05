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
  let f = match rng.next(4) {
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
    _ => {
      // OFFSET で、式に書かない前のセルを読む
      let t = rng.next(i)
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
  }
  F(f, Empty)
}

///|
test "書き換えを重ねても、下流だけの計算は全部の計算し直しと同じ値になる" {
  for seed in 1..<=30 {
    let rng = { state: seed.to_uint64(), }
    let specs = (0).until(72).map(i => (addr(i), random_spec(rng, i))).collect()
    let book = book_of(specs)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let final_specs = specs.copy()
    for _ in 0..<5 {
      let i = rng.next(72)
      let spec = random_spec(rng, i)
      final_specs[i] = (addr(i), spec)
      match spec {
        V(v) => set_value(calc, addr(i), v) |> ignore
        F(f, _) => set_formula(calc, addr(i), f) |> ignore
      }
    }
    let fresh = book_of(final_specs)
    let r = @calc.Calc::new(fresh, today=0).recalc_all()
    assert_eq(r.circular, [])
    for i in 0..<72 {
      assert_eq(
        value(book, addr(i)),
        value(fresh, addr(i)),
        msg="seed=\{seed} \{addr(i)}",
      )
    }
  }
}
