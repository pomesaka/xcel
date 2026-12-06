///|
test "式が読む範囲、名前、揮発性、評価で決まる参照" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  // (式, 読む範囲, 名前, 揮発性, 評価で決まる参照)
  let cases : Array[(String, Array[@formula.RefUse], Array[String], Bool, Bool)] = [
    (
      "A1+B2",
      [{ sheet: Here, range: r("A1"), }, { sheet: Here, range: r("B2"), }],
      [],
      false,
      false,
    ),
    (
      "SUM(Sheet2!B3:A1)",
      [{ sheet: Named("Sheet2"), range: r("A1:B3"), }],
      [],
      false,
      false,
    ),
    (
      "COUNTA($A:$B)",
      [{ sheet: Here, range: r("A1:B1048576"), }],
      [],
      false,
      false,
    ),
    ("SUM(2:3)", [{ sheet: Here, range: r("A2:XFD3"), }], [], false, false),
    // 3D 参照は並びのまま返す。間のシートは使う側がブックの並びから導く
    (
      "SUM(Sheet1:Sheet3!B3:A1)",
      [
        {
          sheet: Span({ first: "Sheet1", last: "Sheet3", }),
          range: r("A1:B3"),
        },
      ],
      [],
      false,
      false,
    ),
    (
      "SUM(Sheet3:Sheet1!A:A)",
      [
        {
          sheet: Span({ first: "Sheet3", last: "Sheet1", }),
          range: r("A1:A1048576"),
        },
      ],
      [],
      false,
      false,
    ),
    // 端を切る参照は、切る前の範囲全体を読む
    ("SUM(A1.:.E6)", [{ sheet: Here, range: r("A1:E6"), }], [], false, false),
    (
      "COUNTA($A:.$B)",
      [{ sheet: Here, range: r("A1:B1048576"), }],
      [],
      false,
      false,
    ),
    (
      "SUM(Sheet2!B3:.A1)",
      [{ sheet: Named("Sheet2"), range: r("A1:B3"), }],
      [],
      false,
      false,
    ),
    ("OFFSET(A1,1,1)", [{ sheet: Here, range: r("A1"), }], [], false, true),
    ("IF(x,today(),Rate+x)", [], ["x", "Rate"], true, false),
    ("OFFSET(INDIRECT(\"A1\"),1,0)", [], [], true, true),
    ("{1,2}*\"A1\"", [], [], false, false),
    (
      "SUM(B1:A1:A3)",
      [
        // 親の `:` を先に訪ねる
        { sheet: Here, range: r("A1:B3"), },
        { sheet: Here, range: r("A1:B1"), },
        { sheet: Here, range: r("A3"), },
      ],
      [],
      false,
      false,
    ),
    (
      "SUM(A1:INDEX(B:B,3))",
      [
        { sheet: Here, range: r("A1"), },
        { sheet: Here, range: r("B1:B1048576"), },
      ],
      [],
      false,
      true,
    ),
    ("SUM(start_at:end_at)", [], ["start_at", "end_at"], false, true),
    // 書かれたとおりに決まる交差は重なりだけを読み、重ならなければ何も読まない
    ("SUM(A1:C3 B:B)", [{ sheet: Here, range: r("B1:B3"), }], [], false, false),
    ("A1:B2 C1:C2", [], [], false, false),
    (
      "SUM((A1:B2,C3:D4) B:C)",
      [
        { sheet: Here, range: r("A1:B2"), },
        { sheet: Here, range: r("C3:D4"), },
        { sheet: Here, range: r("B1:C1048576"), },
      ],
      [],
      false,
      false,
    ),
    ("SUM(A1:C3 B:B 2:2)", [{ sheet: Here, range: r("B2"), }], [], false, false),
    // 片側が評価で決まるか名前なら、両側を読む
    (
      "SUM(OFFSET(A1,0,0,3,3) B:B)",
      [
        { sheet: Here, range: r("A1"), },
        { sheet: Here, range: r("B1:B1048576"), },
      ],
      [],
      false,
      true,
    ),
    (
      "SUM(Rng B:B)",
      [{ sheet: Here, range: r("B1:B1048576"), }],
      ["Rng"],
      false,
      false,
    ),
  ]
  // 揮発性の関数は、どれも評価で決まる参照を作らない
  for
    f in [
      "TODAY()", "NOW()", "RAND()", "RANDBETWEEN(1,2)", "CELL(\"row\")", "INFO(\"osversion\")",
      "INDIRECT(\"A1\")",
    ] {
    cases.push((f, [], [], true, false))
  }
  for c in cases {
    let e = @formula.parse(c.0)
    assert_eq(e.references(), c.1, msg=c.0)
    assert_eq(e.defined_names(), c.2, msg=c.0)
    assert_eq(e.is_volatile(), c.3, msg=c.0)
    assert_eq(e.has_dynamic_refs(), c.4, msg=c.0)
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

///|
test "評価で作った参照の範囲を dynamic_ref に知らせる" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  // (式, 知らせる範囲（シート, 範囲）のうち必ず含むもの)。知らせた範囲は、どれも期待の範囲の中に収まる
  let cases : Array[(String, Array[(String, @core.Range)])] = [
    ("OFFSET(A1,1,1,2,2)", [("Sheet1", r("B2:C3"))]),
    ("OFFSET(Sheet2!A1,0,0)", [("Sheet2", r("A1"))]),
    ("SUM(A1:INDEX(B:B,3))", [("Sheet1", r("A1:B3"))]),
    ("SUM(A1:OFFSET(A1,2,2))", [("Sheet1", r("A1:C3"))]),
    ("SUM(動的)", [("Sheet1", r("A1:A2"))]),
    ("IF(TRUE,OFFSET(A1,1,0),0)", [("Sheet1", r("A2"))]),
    // 選ばれなかった枝、エラーになった OFFSET、書かれたとおりの範囲は知らせない
    ("IF(FALSE,OFFSET(A1,1,0),0)", []),
    ("OFFSET(A1,-1,0)", []),
    ("SUM(A1:B2)", []),
  ]
  for c in cases {
    let got : Array[(String, @core.Range)] = []
    let env = {
      ..env_of([], names=[("動的", "OFFSET(Sheet1!$A$1,0,0,2,1)")]),
      dynamic_ref: (s, x) => got.push((s, x)),
    }
    @formula.eval_value(@formula.parse(c.0), env) |> ignore
    for want in c.1 {
      assert_true(got.contains(want), msg=c.0)
    }
    for g in got {
      assert_true(
        c.1
        .iter()
        .any(w => w.0 == g.0 && w.1.contains(g.1.start) && w.1.contains(g.1.end)),
        msg=c.0,
      )
    }
  }
}

///|
test "value_references は、位置だけを使う引数に直に書かれた参照を除く" {
  // (式, 値を読む参照の範囲)
  let cases : Array[(String, Array[String])] = [
    ("OFFSET(A2,-1,0)+B1", ["B1"]),
    ("ROWS(A1:C3 B:B)", []),
    ("SUM(A1:C3 B:B)", ["B1:B3"]),
    ("INDEX(A1:A9,C1)", ["C1"]),
    ("ROW(A2)+COLUMN(B2)+ROWS(A1:A3)+COLUMNS(A1:C1)+AREAS(D1)", []),
    ("ISREF(A1)", []),
    ("CELL(\"address\",A1)", []),
    ("CELL(\"Contents\",A1)", ["A1"]),
    // 引数が関数の呼び出しなら、中の参照は値を読むものとして残す
    ("ROW(IF(B1,A1,A2))", ["B1", "A1", "A2"]),
    ("SUM(OFFSET(A1:A3,1,0))", []),
    ("OFFSET((A1),D1,0)", ["D1"]),
    ("A1:A3", ["A1:A3"]),
    // 範囲の和も、位置だけを使う引数に書けば読まない。集計の関数に渡せば全部を読む
    ("AREAS((A1,B1:B2))+INDEX((A1,C1),1,1,2)", []),
    ("SUM((A1,B1:B2))", ["A1", "B1:B2"]),
    ("AREAS((A1,OFFSET(A1,1,0)))", ["A1"]),
    ("AREAS(((A1,B1),C1))+ISREF((A1,B1))", []),
    // 端を切るには中のセルが空かを読むので、位置だけを使う引数でも読む
    ("ROWS(A1:.A20)", ["A1:A20"]),
    // 3D 参照も、集計の関数に渡せば読み、SHEETS に渡せば読まない
    ("SUM(Sheet1:Sheet2!A1)", ["A1"]),
    ("SHEETS(Sheet1:Sheet3!A1)", []),
  ]
  for c in cases {
    let got = @formula.parse(c.0).value_references().map(u => u.range.to_a1())
    assert_eq(got, c.1, msg=c.0 + " got=" + got.join(","))
  }
}

///|
test "A1# は持ち主のセルを読み、評価で決まる参照として範囲を知らせる" {
  let e = @formula.parse("SUM(A1#)")
  assert_eq(e.references(), [
    { sheet: Here, range: @core.Range::parse("A1").unwrap(), },
  ])
  assert_true(e.has_dynamic_refs())
  let got : Array[(String, @core.Range)] = []
  let env = {
    ..env_of([], spills=[("A1", "A1:B3")]),
    dynamic_ref: (s, x) => got.push((s, x)),
  }
  @formula.eval_value(e, env) |> ignore
  assert_eq(got, [("Sheet1", @core.Range::parse("A1:B3").unwrap())])
}

///|
test "defined_names は LET が束縛した名前を除く" {
  let cases : Array[(String, Array[String])] = [
    ("LET(x,1,x+Rate)", ["Rate"]),
    ("LET(x,x,x)", ["x"]),
    ("LET(x,1,x)+x", ["x"]),
    ("LET(x,1,y,X,y)", []),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0).defined_names(), c.1, msg=c.0)
  }
}
