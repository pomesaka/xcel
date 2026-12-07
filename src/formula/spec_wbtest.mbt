///|
test "関数の引数名" {
  let cases : Array[(String, Array[String]?)] = [
    ("SUM", Some(["number1", "[number2]", "..."])),
    (
      "VLOOKUP",
      Some(["lookup_value", "table_array", "col_index_num", "[range_lookup]"]),
    ),
    ("TODAY", Some([])),
    ("IF", Some(["logical_test", "value_if_true", "[value_if_false]"])),
    ("sum", None),
    ("NOSUCH", None),
  ]
  for c in cases {
    assert_eq(function_args(c.0), c.1, msg=c.0)
  }
}

///|
test "Params::arity は、省けない名前の数から、... があれば 255、無ければ名前の数まで" {
  let cases : Array[(Params, (Int32, Int32)?)] = [
    (Documented([]), Some((0, 0))),
    (Documented(["a", "..."]), Some((1, 255))),
    (Documented(["a", "[b]", "..."]), Some((1, 255))),
    (Documented(["[a]", "b", "c"]), Some((2, 3))),
    (Documented(["a", "b", "[c]"]), Some((2, 3))),
    (Unchecked, None),
  ]
  for c in cases {
    assert_eq(c.0.arity(), c.1)
  }
}
