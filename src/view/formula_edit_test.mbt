///|
test "ref_insert_point: =、演算子、(、, の後ろだけ" {
  let cases : Array[(String, Int32, Bool)] = [
    ("=", 1, true),
    ("=A1+", 4, true),
    ("=SUM(", 5, true),
    ("=SUM(A1, ", 9, true),
    ("=A1*(B1)-", 9, true),
    ("=1>", 3, true),
    ("=A1*", 4, true),
    ("=A1/", 4, true),
    ("=A1^", 4, true),
    ("=A1<", 4, true),
    ("=A1&", 4, true),
    // 配列の定数の行の区切り（;）の後ろは参照を書けない
    ("={1;", 4, false),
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
    // ⌥Enter で入れた改行とタブは、空白と同じく読み飛ばす
    ("=1+\n", 4, true),
    ("=SUM(A1,\r\n\t", 11, true),
    ("=A1\n", 4, false),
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

///|
test "function_candidates: 差し込める位置で打っている語で始まる関数を辞書順に、ほかは None" {
  let cases : Array[(String, Int32, (Int32, Array[String])?)] = [
    ("=VLOO", 5, Some((1, ["VLOOKUP"]))),
    ("=1+xlo", 6, Some((3, ["XLOOKUP"]))),
    ("=SUM(A1,vlo", 11, Some((8, ["VLOOKUP"]))),
    ("=A1+bita", 8, Some((4, ["BITAND"]))),
    // ⌥Enter で入れた改行の後ろ
    ("=1+\nbita", 8, Some((4, ["BITAND"]))),
    // 辞書順（MoonBit の compare は長さを先に比べるので、取り違えると ROW が先に来る）
    (
      "=ro",
      3,
      Some((1, ["ROMAN", "ROUND", "ROUNDDOWN", "ROUNDUP", "ROW", "ROWS"])),
    ),
    // 参照の後ろ、文字列の中、式でない文字、知らない語、差し込めない位置（$、!、: の後ろ）
    ("=A1", 3, None),
    ("=\"vlo", 5, None),
    ("vlo", 3, None),
    ("=QQQ", 4, None),
    ("=$ro", 4, None),
    ("=S!ro", 5, None),
    ("=A1:ro", 6, None),
    ("=1", 2, None),
    // 名前の数字と .、caret の後ろの文字
    ("=log1", 5, Some((1, ["LOG10"]))),
    ("=ceiling.m", 10, Some((1, ["CEILING.MATH"]))),
    ("=vlo+A1", 4, Some((1, ["VLOOKUP"]))),
  ]
  for c in cases {
    assert_eq(@view.function_candidates(c.0, c.1), c.2, msg=c.0)
  }
}

///|
test "call_at: caret を囲む呼び出しの名前と引数の番号" {
  // (式, caret。-1 は末尾, 期待)
  let cases : Array[(String, Int32, (String, Int32)?)] = [
    ("=SUM(", -1, Some(("SUM", 0))),
    ("=sum(A1,", -1, Some(("SUM", 1))),
    ("=IF(A1>0,VLOOKUP(B1,C:D,", -1, Some(("VLOOKUP", 2))),
    ("=IF(A1>0,VLOOKUP(B1,C:D,2),", -1, Some(("IF", 2))),
    ("=SUM((1+2", -1, Some(("SUM", 0))),
    ("=TEXT(A1,\"#,##0\"", -1, Some(("TEXT", 1))),
    ("=SUM('a,b'!A1,", -1, Some(("SUM", 1))),
    ("=SUM({1,2,3},", -1, Some(("SUM", 1))),
    ("=LOG10(", -1, Some(("LOG10", 0))),
    // 閉じていない配列の定数の中は、外の呼び出しの引数
    ("=SUM(A1,{1,2", -1, Some(("SUM", 1))),
    // caret を前の引数へ戻す（後ろの文字は見ない）
    ("=IF(A1>0,VLOOKUP(B1,C:D,2),3)", 9, Some(("IF", 1))),
    ("=IF(A1>0,VLOOKUP(B1,C:D,2),3)", 21, Some(("VLOOKUP", 1))),
    ("=SUM(A1)", -1, None),
    ("=A1+", -1, None),
    ("SUM(", -1, None),
  ]
  for c in cases {
    let caret = if c.1 < 0 { c.0.length() } else { c.1 }
    assert_eq(@view.call_at(c.0, caret), c.2, msg="\{c.0} \{caret}")
  }
}
