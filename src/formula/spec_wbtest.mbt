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
test "Params::arity は、省けない名前の数から、... があれば 255、無ければ名前の数まで。Undocumented は持つ数" {
  let cases : Array[(Params, (Int32, Int32))] = [
    (Documented([]), (0, 0)),
    (Documented(["a", "..."]), (1, 255)),
    (Documented(["a", "[b]", "..."]), (1, 255)),
    (Documented(["[a]", "b", "c"]), (2, 3)),
    (Documented(["a", "b", "[c]"]), (2, 3)),
    (Undocumented(2, 3), (2, 3)),
  ]
  for c in cases {
    assert_eq(c.0.arity(), c.1)
  }
}

///|
/// 値の無い 1 枚のシート（Sheet1）の Env。arity_probe が式を評価するのに使う。
fn empty_env() -> Env {
  {
    sheet: "Sheet1",
    cell: { row: 99, col: 25, },
    today: 46000,
    now: 46000.75,
    date_system: Date1900,
    get_cell: (_, _) => Empty,
    sheet_extent: s => {
      if s == "Sheet1" {
        Some({ rows: 100, cols: 30, })
      } else {
        None
      }
    },
    number_format: (_, _) => @core.NumFmt::parse("General"),
    external: _ => None,
    defined_name: (_, _) => None,
    dynamic_ref: (_, _) => (),
    spill_range: (_, _) => None,
    row_visibility: (_, _) => Shown,
    cell_formula: (_, _) => None,
    cell_phonetic: (_, _) => None,
    sheet_names: () => ["Sheet1"],
    table: (_, _) => None,
    column_index: None,
  }
}

///|
/// 仕様の数（Params::arity）の外の数を渡して、#VALUE! で断らない関数の名前と数。
/// 外の数の引数は 1/0 にして、引数を読む前に断る（#VALUE!）か、読んでから失敗する（#DIV/0!）かを見分ける。
/// 下限と上限の数では 1 を渡して呼び、本体が配列の外を読んで落ちないことを見る（値は見ない。引数のエラーを
/// #VALUE! にする関数と見分けられないため）。上限が max_arguments（繰り返す引数）なら、上限の代わりに下限 + 3 で呼ぶ。
fn arity_probe() -> Array[String] {
  let env = empty_env()
  let out = []
  let specs = registry().to_array()
  specs.sort_by((a, b) => a.0.lexical_compare(b.0))
  for entry in specs {
    let (name, { params, .. }) = entry
    let (min, max) = params.arity()
    let call = (k : Int32, arg : String) => {
      let args = Array::make(k, arg).join(",")
      evaluate(parse("\{name}(\{args})"), env) catch {
        _ => Scalar(Error(Name))
      }
    }
    if min > 0 && !(call(min - 1, "1/0") is Scalar(Error(Value))) {
      out.push("\{name} \{min - 1} 個を断らない")
    }
    if max < max_arguments && !(call(max + 1, "1/0") is Scalar(Error(Value))) {
      out.push("\{name} \{max + 1} 個を断らない")
    }
    for k in [min, if max < max_arguments { max } else { min + 3 }] {
      ignore(call(k, "1"))
    }
  }
  out
}

///|
test "仕様の数の外の数の引数は #VALUE! で断る" {
  assert_eq(arity_probe(), [])
}

///|
test "aggregates_from: 集計の関数だけが、まとめる値の引数の始まりを持つ" {
  let cases : Array[(String, Int32?)] = [
    ("SUM", Some(0)),
    ("AVERAGE", Some(0)),
    ("COUNT", Some(0)),
    ("COUNTA", Some(0)),
    ("MIN", Some(0)),
    ("MAX", Some(0)),
    ("PRODUCT", Some(0)),
    ("SUBTOTAL", Some(1)),
    ("AGGREGATE", Some(2)),
    ("SUMIF", None),
    ("SUMIFS", None),
    ("COUNTIF", None),
    ("SUMPRODUCT", None),
    ("NOPE", None),
  ]
  for c in cases {
    assert_eq((c.0, aggregates_from(c.0)), (c.0, c.1))
  }
}
