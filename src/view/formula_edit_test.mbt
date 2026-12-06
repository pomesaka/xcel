///|
test "ref_insert_point: =、演算子、(、, の後ろだけ" {
  let cases : Array[(String, Int32, Bool)] = [
    ("=", 1, true),
    ("=A1+", 4, true),
    ("=SUM(", 5, true),
    ("=SUM(A1, ", 9, true),
    ("=A1*(B1)-", 9, true),
    ("=1>", 3, true),
    ("=A1", 3, false),
    ("=SUM", 4, false),
    ("=\"a\"", 4, false),
    ("=A1+", 2, false),
    ("A1+", 3, false),
    // 閉じていない文字列の中
    ("=\"a+", 4, false),
    ("=\"a\"&", 5, true),
    ("=A1+", 0, false),
    ("=A1+", 9, false),
  ]
  for c in cases {
    assert_eq(@view.ref_insert_point(c.0, c.1), c.2, msg="\{c.0} \{c.1}")
  }
}

///|
test "cycle_absolute: caret の参照の $ を A1、$A$1、A$1、$A1 の順に回す" {
  let cases : Array[(String, Int32, (String, Int32)?)] = [
    ("=A1+B2", 3, Some(("=$A$1+B2", 5))),
    ("=$A$1+B2", 2, Some(("=A$1+B2", 4))),
    ("=A$1+B2", 4, Some(("=$A1+B2", 4))),
    ("=$A1+B2", 1, Some(("=A1+B2", 3))),
    // 範囲は両方の角を、1 つめの角の形から決めた次の形にする
    ("=SUM(a1:$B$3)", 8, Some(("=SUM($A$1:$B$3)", 14))),
    ("=Sheet2!C4*2", 10, Some(("=Sheet2!$C$4*2", 12))),
    ("=A1+B2", 4, Some(("=A1+$B$2", 8))),
    ("='a b'!A1", 9, Some(("='a b'!$A$1", 11))),
    // 式でない文字、参照の外、列だけの参照
    ("A1", 2, None),
    ("=SUM(A1)+1", 9, None),
    ("=SUM(A:C)", 7, None),
  ]
  for c in cases {
    assert_eq(@view.cycle_absolute(c.0, c.1), c.2, msg="\{c.0} \{c.1}")
  }
}
