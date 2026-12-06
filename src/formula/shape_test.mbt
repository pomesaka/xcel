///|
test "形にしてから同じ位置に戻すと元の式になる" {
  let cases : Array[(String, Int32, Int32)] = [
    ("A1+B2", 5, 3),
    // 上と左を指す相対の参照（ずれが負になる）
    ("A1*2", 100, 20),
    ("$A$1+A$1+$A1", 7, 7),
    ("SUM(A:A,1:3,$C:$C)", 10, 4),
    ("Sheet2!B2:C3&\"x\"", 0, 0),
    ("'S 1:S 3'!A1", 2, 2),
    ("IF(A1>0,{1,2;3,4},Name1)", 9, 1),
    ("(A1:B2,C3)", 4, 4),
    ("LAMBDA(x,[y],x+A1)(B1)", 3, 5),
    // 外部の参照とシートで絞った名前は書かれたまま持つ
    ("[1]Sheet1!A1+B1", 3, 2),
    ("Sheet1!Rate*A1", 4, 1),
  ]
  for c in cases {
    let (text, row, col) = c
    let at : @core.CellRef = { row, col, }
    let e = @formula.parse(text)
    assert_eq(@formula.FormulaShape::of(e, at).at(at), e)
  }
}

///|
test "置き場は、ずらして同じになる式を 1 つの形にまとめ、違う式は分ける" {
  let cases : Array[(String, Int32, Int32, String, Int32, Int32, Bool)] = [
    // 下へ写した式
    ("A1+B1", 0, 2, "A2+B2", 1, 2, true),
    // 絶対の参照は動かない
    ("$A$1+B1", 0, 2, "$A$1+B2", 1, 2, true),
    ("$A$1+B1", 0, 2, "$A$2+B2", 1, 2, false),
    // 上を指す式
    ("C9-C8", 8, 3, "C20-C19", 19, 3, true),
    // 同じ綴りでも位置が違えば別の形
    ("A1", 0, 1, "A1", 1, 1, false),
    ("SUM(A:A)", 0, 1, "SUM(B:B)", 0, 2, true),
    ("SUM($A:$A)", 0, 1, "SUM($A:$A)", 0, 2, true),
    ("SUM(A1)", 0, 1, "COUNT(A1)", 0, 1, false),
    // 外部の参照は綴りまで同じときだけ同じ形
    ("[1]S!A1+B1", 0, 2, "[1]S!A1+B2", 1, 2, true),
    ("[1]S!A1", 0, 1, "[1]S!A2", 1, 1, false),
    ("Sheet1!Rate*A1", 0, 1, "Sheet1!Rate*A2", 1, 1, true),
  ]
  for c in cases {
    let (t1, r1, c1, t2, r2, c2, same) = c
    let table = @formula.ShapeTable::new()
    let f1 = table.intern(@formula.parse(t1), { row: r1, col: c1, })
    let f2 = table.intern(@formula.parse(t2), { row: r2, col: c2, })
    assert_eq(physical_equal(f1, f2), same, msg="\{t1} と \{t2}")
    assert_eq(table.length(), if same { 1 } else { 2 }, msg="\{t1} と \{t2}")
  }
}

///|
/// 乱数で式の綴りを作る。相対と絶対の参照、範囲、列全体、数、文字列、関数、演算子を混ぜる。
fn gen_formula(rng : @random.Rand, depth : Int32) -> String {
  let cell = () => {
    let c = @core.col_to_letters(rng.int(limit=6))
    let r = (rng.int(limit=40) + 1).to_string()
    let d1 = if rng.int(limit=3) == 0 { "$" } else { "" }
    let d2 = if rng.int(limit=3) == 0 { "$" } else { "" }
    d1 + c + d2 + r
  }
  let leaf = () => {
    match rng.int(limit=6) {
      0 => (rng.int(limit=100) + 1).to_string()
      1 => "\"t\{rng.int(limit=9)}\""
      2 => cell() + ":" + cell()
      3 => "Sheet2!" + cell()
      4 => "$B:$B"
      _ => cell()
    }
  }
  if depth <= 0 {
    return leaf()
  }
  match rng.int(limit=5) {
    0 => "SUM(\{gen_formula(rng, depth - 1)},\{gen_formula(rng, depth - 1)})"
    1 =>
      "IF(\{gen_formula(rng, depth - 1)}>0,\{gen_formula(rng, depth - 1)},\{leaf()})"
    2 => "\{gen_formula(rng, depth - 1)}+\{gen_formula(rng, depth - 1)}"
    3 => "(\{gen_formula(rng, depth - 1)})*2"
    _ => leaf()
  }
}

///|
test "下へ写した式は、当てた道でも読んだ道でも同じ木になる" {
  let rng = @random.Rand::chacha8(seed=b"xcel-formula-shape-guess-seed-32")
  let mut guessed = 0
  for _ in 0..<200 {
    let base = @formula.parse(gen_formula(rng, 3))
    let col = rng.int(limit=4)
    let top = rng.int(limit=50)
    let table = @formula.ShapeTable::new()
    // 下へ写した式（xlsx の共有の式の展開と同じく、基準の式をずらして綴りに直す）
    for k in 0..<8 {
      let at : @core.CellRef = { row: top + k, col, }
      let text = base.shift(k, 0).to_formula()
      let read = @formula.parse(text)
      match table.guess(text, at) {
        Some((e, f)) => {
          guessed += 1
          assert_eq(e, read, msg=text)
          assert_true(physical_equal(table.intern(read, at), f), msg=text)
        }
        None => table.intern(read, at) |> ignore
      }
    }
  }
  // 当てる道を通ったことを確かめる（通らなければ、上の比べは何も確かめていない）
  assert_true(guessed > 500)
}
