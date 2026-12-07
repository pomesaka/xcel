///|
/// REDUCE と SCAN のように、省ける名前が省けない名前より前に来る関数もある（Microsoft の Syntax のとおり）。
test "文書と照らした引数の名前の形: ... は 2 番目より後ろの最後だけ" {
  let bad = []
  for name in @formula.implemented_function_names() {
    guard @formula.function_args(name) is Some(ps) else { continue }
    for i, p in ps {
      if p == "..." && (i != ps.length() - 1 || i == 0) {
        bad.push(name)
      }
    }
  }
  assert_eq(bad, [])
}
