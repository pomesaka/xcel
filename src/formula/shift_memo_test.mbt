///|
/// 式を作るための、決まった種から続く乱数（xorshift）。
priv struct Dice {
  mut x : UInt32
}

///|
fn Dice::roll(self : Dice, n : Int32) -> Int32 {
  self.x = self.x ^ (self.x << 13)
  self.x = self.x ^ (self.x >> 17)
  self.x = self.x ^ (self.x << 5)
  (self.x % n.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn Dice::pick(self : Dice, xs : Array[String]) -> String {
  xs[self.roll(xs.length())]
}

///|
/// 相対と絶対を混ぜた、A1:E6 の中の参照。
fn Dice::cell(self : Dice) -> String {
  let col = self.pick(["A", "B", "C", "D", "E"])
  let row = (self.roll(6) + 1).to_string()
  (if self.roll(2) == 0 { "$" } else { "" }) +
  col +
  (if self.roll(2) == 0 { "$" } else { "" }) +
  row
}

///|
/// 深さ depth までの式。評価するセルの位置を読むもの（ROW、COLUMN、CELL、INDIRECT、範囲の暗黙の交差、1 つのセルから
/// 範囲を作る OFFSET と `:`）を混ぜる。
/// 評価のたびに値の変わる乱数の関数は、控えが無くても 2 回の評価が食い違うので入れない。
fn Dice::formula(self : Dice, depth : Int32) -> String {
  if depth == 0 {
    return match self.roll(4) {
      0 => self.roll(9).to_string()
      1 => "\"a\""
      _ => self.cell()
    }
  }
  let sub = () => self.formula(depth - 1)
  match self.roll(17) {
    0 => sub() + self.pick(["+", "-", "*", "&"]) + sub()
    1 => sub() + self.pick([">", "<", "=", "<>", ">="]) + sub()
    2 => "IF(" + sub() + "," + sub() + "," + sub() + ")"
    3 => "AND(" + sub() + "," + sub() + ")"
    4 => "SUM(" + sub() + "," + sub() + ")"
    5 => "ROW()+" + sub()
    6 => "COLUMN()*" + sub()
    7 => "CELL(\"row\")+" + sub()
    8 => "INDIRECT(\"B\"&ROW())&" + sub()
    9 => "(" + self.cell() + ":" + self.cell() + ")+" + sub()
    10 => "LEN(" + sub() + ")"
    11 => "COUNTIF($A$1:$E$6," + sub() + ")"
    12 => "LET(x," + sub() + ",x+" + sub() + ")"
    13 => "OFFSET(" + self.cell() + ",0,0,4,1)+" + sub()
    14 => "INDIRECT(\"B1:B6\")*" + sub()
    15 => "($B$1:IF(TRUE,$B$" + (self.roll(5) + 2).to_string() + "))&" + sub()
    _ => "-" + sub()
  }
}

///|
test "控えあり、控えなしで、ずらした評価の答えが同じ" {
  let cells : Array[(String, @core.Value)] = []
  for r in 1..<=12 {
    for c in ["A", "B", "C", "D", "E", "F", "G", "H"] {
      cells.push(
        (c + r.to_string(), Number((r * 7 + c.length() * 3).to_double())),
      )
    }
  }
  cells.push(("C3", Text("a")))
  let env = env_of(cells, at="A1")
  let dice : Dice = { x: 88172645, }
  let mut memoized = 0
  for _ in 0..<400 {
    let text = "=" + dice.formula(3)
    let e = @formula.parse(text) catch { _ => continue }
    let memo = @formula.ShiftMemo::new(e)
    if memo.size() > 0 || memo.operand_size() > 0 {
      memoized += 1
    }
    // 同じ控えと評価の状態で、行と列の両方をずらして何度も評価する（行だけの控えに、違う列の値が残っていれば
    // 食い違う）。式は A1 に書かれたものとして読むので、ずらしは評価するセルの位置と同じ
    let shifted = @formula.ShiftedEval::new(e, env, { row: 0, col: 0, })
    for i in 0..<20 {
      let shift = (dice.roll(5), dice.roll(4))
      let at : @core.CellRef = { row: shift.0, col: shift.1, }
      let want = @formula.eval_value(e, { ..env, cell: at, }, shift~)
      let got = shifted.eval_at(at)
      assert_eq(got, want, msg="\{text} を \{at.to_a1()} で（\{i} 回目）")
    }
  }
  // 控える部分木のある式が十分に混ざっている
  assert_true(memoized > 100, msg="\{memoized}")
}

///|
test "ShiftMemo は行だけ、列だけ、ずらしに依らない部分木と演算子の項のセルを控え、位置を読むものは控えない" {
  // (式, 控える部分木の数, 値を控える演算子の項の数)
  let cases : Array[(String, Int32, Int32)] = [
    ("AND($O5<>\"\",CF$3>=$O5)", 1, 2),
    ("AND($O5<>\"\",$P5<>\"\",V$3+7>$O5,V$3<=$P5)", 3, 3),
    ("CF$557=\"S\"", 1, 0),
    ("A1+1", 0, 0),
    ("ROW()+$A1", 0, 1),
    ("SUM($A$1:$A$9)+$B1", 0, 1),
    // `:` の項は参照として読むので、値を控えない
    ("$A1:B$1", 0, 0),
    ("LET(x,$A$1*2,x+1)", 0, 0),
    ("LET(x,$A$1,x+ROW()+$B1)", 0, 0),
    ("LEN(TRIM(A1))>0", 0, 0),
  ]
  for c in cases {
    let memo = @formula.ShiftMemo::new(@formula.parse(c.0))
    assert_eq((memo.size(), memo.operand_size()), (c.1, c.2), msg=c.0)
  }
}
