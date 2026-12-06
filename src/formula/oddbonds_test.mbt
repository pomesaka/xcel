///|
/// 文書の例。期待の値は DAX の文書の値（Excel の文書は 2 桁か % で丸めた値: $113.60、7.72%、$99.88、4.52%）。
test "ODDFPRICE、ODDFYIELD、ODDLPRICE、ODDLYIELD: 文書の例" {
  let cases : Array[(String, Double)] = [
    (
      "ODDFPRICE(DATE(2008,11,11),DATE(2021,3,1),DATE(2008,10,15),DATE(2009,3,1),0.0785,0.0625,100,2,1)",
      113.597717474079,
    ),
    (
      "ODDFYIELD(DATE(2008,11,11),DATE(2021,3,1),DATE(2008,10,15),DATE(2009,3,1),0.0575,84.5,100,2,0)",
      0.0772455415972989,
    ),
    (
      "ODDLPRICE(DATE(2008,2,7),DATE(2008,6,15),DATE(2007,10,15),0.0375,0.0405,100,2,0)",
      99.8782860147213,
    ),
    (
      "ODDLYIELD(DATE(2008,4,20),DATE(2008,6,15),DATE(2007,12,24),0.0375,99.875,100,2,0)",
      0.0451922356291692,
    ),
  ]
  for c in cases {
    let (f, want) = c
    // ODDFYIELD の DAX の値は、その利回りで出した価格が 84.5 から 3.6e-10 離れる（反復の打ち切りの差）ので、1e-10 まで許す
    let tolerance = if f.has_prefix("ODDFYIELD") { 1.0e-10 } else { 1.0e-12 }
    match ev(f, env_of([])) {
      Number(got) =>
        if (got - want).abs() > tolerance * want.abs() {
          fail("\{f}: got \{got}, want \{want}")
        }
      v => fail("\{f}: got \{debug_string(v)}")
    }
  }
}

///|
/// 半端な期間がちょうど 1 期のときは、ふつうの債券と同じ価格になる。
/// 最初の期間は、短い期間の式と長い期間の式の境目（準期間がちょうど 1 つ）でもある。
test "ODDFPRICE と ODDLPRICE: ちょうど 1 期なら PRICE と同じ" {
  let pairs : Array[(String, String)] = [
    (
      "ODDFPRICE(DATE(2008,11,11),DATE(2021,3,1),DATE(2008,9,1),DATE(2009,3,1),0.0785,0.0625,100,2,0)",
      "PRICE(DATE(2008,11,11),DATE(2021,3,1),0.0785,0.0625,100,2,0)",
    ),
    (
      "ODDFPRICE(DATE(2008,11,11),DATE(2021,3,1),DATE(2008,9,1),DATE(2009,3,1),0.0785,0.0625,100,2,1)",
      "PRICE(DATE(2008,11,11),DATE(2021,3,1),0.0785,0.0625,100,2,1)",
    ),
    (
      "ODDLPRICE(DATE(2008,2,7),DATE(2008,6,15),DATE(2007,12,15),0.0375,0.0405,100,2,1)",
      "PRICE(DATE(2008,2,7),DATE(2008,6,15),0.0375,0.0405,100,2,1)",
    ),
  ]
  for p in pairs {
    let (odd, regular) = p
    match (ev(odd, env_of([])), ev(regular, env_of([]))) {
      (Number(a), Number(b)) =>
        if (a - b).abs() > 1.0e-12 * b.abs() {
          fail("\{odd}: \{a}、\{regular}: \{b}")
        }
      (a, b) => fail("\{debug_string(a)}、\{debug_string(b)}")
    }
  }
}

///|
test "ODDFPRICE、ODDFYIELD、ODDLPRICE、ODDLYIELD: エラー" {
  let s = "DATE(2008,11,11)"
  let m = "DATE(2021,3,1)"
  let i = "DATE(2008,10,15)"
  let fc = "DATE(2009,3,1)"
  check_table(
    [
      // 日付の順が maturity > first_coupon > settlement > issue でない
      ("ODDFPRICE(\{s},\{m},\{s},\{fc},0.05,0.06,100,2)", err(Num)),
      ("ODDFPRICE(\{fc},\{m},\{i},\{fc},0.05,0.06,100,2)", err(Num)),
      ("ODDFPRICE(\{s},\{fc},\{i},\{fc},0.05,0.06,100,2)", err(Num)),
      // rate < 0、yld < 0、pr <= 0、redemption <= 0
      ("ODDFPRICE(\{s},\{m},\{i},\{fc},-0.01,0.06,100,2)", err(Num)),
      ("ODDFPRICE(\{s},\{m},\{i},\{fc},0.05,-0.06,100,2)", err(Num)),
      ("ODDFYIELD(\{s},\{m},\{i},\{fc},0.05,0,100,2)", err(Num)),
      ("ODDFPRICE(\{s},\{m},\{i},\{fc},0.05,0.06,0,2)", err(Num)),
      // frequency と basis
      ("ODDFPRICE(\{s},\{m},\{i},\{fc},0.05,0.06,100,3)", err(Num)),
      ("ODDFPRICE(\{s},\{m},\{i},\{fc},0.05,0.06,100,2,5)", err(Num)),
      ("ODDFPRICE(\"x\",\{m},\{i},\{fc},0.05,0.06,100,2)", err(Value)),
      // maturity > settlement > last_interest でない
      (
        "ODDLPRICE(DATE(2008,2,7),DATE(2008,6,15),DATE(2008,2,7),0.0375,0.0405,100,2)",
        err(Num),
      ),
      (
        "ODDLYIELD(DATE(2008,6,15),DATE(2008,6,15),DATE(2007,12,24),0.0375,99,100,2)",
        err(Num),
      ),
      (
        "ODDLYIELD(DATE(2008,4,20),DATE(2008,6,15),DATE(2007,12,24),0.0375,0,100,2)",
        err(Num),
      ),
    ],
    env_of([]),
  )
}
