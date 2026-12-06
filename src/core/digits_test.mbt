///|
test "decimal_digits は倍精度の値を正確に 15 桁へ丸める" {
  let digits = fn(x : Double) -> String {
    let (ds, point) = @core.decimal_digits(x)
    let b = StringBuilder::new()
    for d in ds {
      b.write_string(d.to_string())
    }
    b.to_string() + "e" + point.to_string()
  }
  let cases : Array[(String, Double, String)] = [
    // 1e15 を倍精度で掛けると 999266927805901.5 になり、…901 に丸めていた値
    (
      "掛け算の丸めでずれる値", -0.9992669278059015, "999266927805902e0",
    ),
    ("0.1+0.2", 0.1 + 0.2, "3e0"),
    ("15 桁に収まる整数", 123456789012345.0, "123456789012345e15"),
    (
      "16 桁目がちょうど 5 の整数は 0 から遠い方へ", 1234567890123455.0,
      "123456789012346e16",
    ),
    ("繰り上がって桁が増える", 999999999999999.5, "1e16"),
    ("非正規化数", 5.0e-324, "494065645841247e-323"),
    ("倍精度の最大", 1.7976931348623157e308, "179769313486232e309"),
    ("0", 0.0, "e0"),
  ]
  for c in cases {
    let (name, x, want) = c
    assert_eq(digits(x), want, msg=name)
  }
}

///|
test "round15 は decimal_digits と同じ桁に丸める" {
  let cases : Array[(String, Double, Double)] = [
    (
      "掛け算の丸めでずれる値", -0.9992669278059015, -0.999266927805902,
    ),
    ("0.1+0.2", 0.1 + 0.2, 0.3),
    ("15 桁に収まる整数", 123456789012345.0, 123456789012345.0),
    (
      "16 桁目がちょうど 5 の整数", 1234567890123455.0, 1234567890123460.0,
    ),
    ("非正規化数", 5.0e-324, 4.94065645841247e-324),
    ("0", 0.0, 0.0),
  ]
  for c in cases {
    let (name, x, want) = c
    assert_eq(@core.round15(x), want, msg=name)
  }
}
