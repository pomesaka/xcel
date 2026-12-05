///|
test "式が読む範囲、名前、揮発性" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  // (式, 読む範囲, 名前, 揮発性)
  let cases : Array[(String, Array[@formula.RefUse], Array[String], Bool)] = [
    (
      "A1+B2",
      [{ sheet: None, range: r("A1"), }, { sheet: None, range: r("B2"), }],
      [],
      false,
    ),
    (
      "SUM(Sheet2!B3:A1)",
      [{ sheet: Some("Sheet2"), range: r("A1:B3"), }],
      [],
      false,
    ),
    ("COUNTA($A:$B)", [{ sheet: None, range: r("A1:B1048576"), }], [], false),
    ("SUM(2:3)", [{ sheet: None, range: r("A2:XFD3"), }], [], false),
    ("OFFSET(A1,1,1)", [{ sheet: None, range: r("A1"), }], [], true),
    ("IF(x,today(),Rate+x)", [], ["x", "Rate"], true),
    ("{1,2}*\"A1\"", [], [], false),
    (
      "SUM(B1:A1:A3)",
      [
        // 親の `:` を先に訪ねる
        { sheet: None, range: r("A1:B3"), },
        { sheet: None, range: r("A1:B1"), },
        { sheet: None, range: r("A3"), },
      ],
      [],
      false,
    ),
    (
      "SUM(A1:INDEX(B:B,3))",
      [
        { sheet: None, range: r("A1"), },
        { sheet: None, range: r("B1:B1048576"), },
      ],
      [],
      true,
    ),
    ("SUM(start_at:end_at)", [], ["start_at", "end_at"], true),
  ]
  for c in cases {
    let e = @formula.parse(c.0)
    assert_eq(e.references(), c.1, msg=c.0)
    assert_eq(e.defined_names(), c.2, msg=c.0)
    assert_eq(e.is_volatile(), c.3, msg=c.0)
  }
}

///|
test "式が呼ぶ関数の名前" {
  // (式, 期待)
  let cases : Array[(String, Array[String])] = [
    ("A1+1", []),
    ("sum(A1,if(B1,Sum(C1),now()))", ["SUM", "IF", "NOW"]),
    ("-ROUND(A1,0)%", ["ROUND"]),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0).function_names(), c.1, msg=c.0)
  }
}
