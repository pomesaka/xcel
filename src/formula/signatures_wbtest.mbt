///|
test "引数名の表の名前が全部実装した関数の一覧にある" {
  let extra = function_signatures
    .keys()
    .filter(n => !implemented_functions.contains(n))
    .collect()
  assert_true(
    extra.is_empty(),
    msg="実装した関数の一覧に無い名前が引数名の表にある: \{extra.join(", ")}",
  )
}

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
