///|
/// Src の A1:B2 を D5 へ（先は D5:E6）。
let same : @core.RangeMove = {
  from_sheet: "Src",
  from: { start: { row: 0, col: 0, }, end: { row: 1, col: 1, }, },
  to_sheet: "Src",
  to: { row: 4, col: 3, },
}

///|
/// Src の A1:B2 を Dst の D5 へ。
let other : @core.RangeMove = { ..same, to_sheet: "Dst", }

///|
/// Src の A10 を A15 へ（範囲の端だけを動かす）。
let edge : @core.RangeMove = {
  from_sheet: "Src",
  from: { start: { row: 9, col: 0, }, end: { row: 9, col: 0, }, },
  to_sheet: "Src",
  to: { row: 14, col: 0, },
}

///|
test "move_rewrite の stay: 動かない式の参照を、動いた先と上書きに合わせて書き換える" {
  // (移動, 式, 式のあるシート, 結果)
  let cases : Array[(@core.RangeMove, String, String, String?)] = [
    (same, "A1", "Src", Some("D5")),
    // 構造化参照は綴りのまま通す
    (same, "SUM(Sales[a])+A1", "Src", Some("SUM(Sales[a])+D5")),
    (same, "$B$2", "Src", Some("$E$6")),
    (same, "$A1+B$2", "Src", Some("$D5+E$6")),
    (same, "C1", "Src", Some("C1")),
    (same, "SUM(A1:B2 B:B)", "Src", Some("SUM(D5:E6 B:B)")),
    // 3D 参照は、並びの 1 枚の範囲を動かしても動かさない（FIXME の決め）
    (same, "SUM(Src:Dst!A1)+A1", "Src", Some("SUM(Src:Dst!A1)+D5")),
    // 括弧の無い和（定義された名前の式）は、和の中の範囲をそれぞれ書き換え、括弧の無い綴りのまま
    (same, "Src!$A$1:$B$2,Src!$C$1", "", Some("Src!$D$5:$E$6,Src!$C$1")),
    // 範囲の和の中の参照も書き換える
    (same, "SUM((A1:B2,C1))", "Src", Some("SUM((D5:E6,C1))")),
    // 端を切る参照は TRIMRANGE の呼び出しとして中の範囲が書き換わる
    (same, "SUM(A1.:.B2)", "Src", Some("SUM(_xlfn.TRIMRANGE(D5:E6,3,3))")),
    (same, "SUM(D5:.E6)", "Src", Some("SUM(_xlfn.TRIMRANGE(#REF!,2,2))")),
    (other, "SUM(A1.:B2)", "Src", Some("SUM(_xlfn.TRIMRANGE(Dst!D5:E6,1,1))")),
    (edge, "SUM(A1:.A10)", "Src", Some("SUM(_xlfn.TRIMRANGE(A1:A15,2,2))")),
    // 呼び出しの式（LAMBDA を引数に当てる）の中の参照も書き換える
    (
      same,
      "_xlfn.LAMBDA(_xlpm.x,_xlpm.x+1)(A1)",
      "Src",
      Some("_xlfn.LAMBDA(_xlpm.x,_xlpm.x+1)(D5)"),
    ),
    (same, "A1", "Dst", Some("A1")),
    (same, "Src!A1", "Dst", Some("Src!D5")),
    (same, "src!A1", "Dst", Some("src!D5")),
    // 範囲: 全部が中なら動く、端でないセルだけなら変えない
    (same, "SUM(A1:B2)", "Src", Some("SUM(D5:E6)")),
    (same, "SUM(A1:A2)", "Src", Some("SUM(D5:D6)")),
    (same, "SUM(A3:A9)", "Src", Some("SUM(A3:A9)")),
    (same, "A:A", "Src", Some("A:A")),
    (same, "1:1", "Src", Some("1:1")),
    // 上書きされたセルは #REF!。範囲は全部が上書きされたときだけ
    (same, "D5", "Src", Some("#REF!")),
    (same, "SUM(D5:E6)", "Src", Some("SUM(#REF!)")),
    (same, "SUM(D5:F6)", "Src", Some("SUM(D5:F6)")),
    (same, "Src!E6", "Dst", Some("#REF!")),
    // 別のシートへ: 動いた先にシート名を付け、上書きは先のシート
    (other, "A1", "Src", Some("Dst!D5")),
    (other, "SUM(A1:B2)", "Src", Some("SUM(Dst!D5:E6)")),
    (other, "A1", "Dst", Some("A1")),
    // 書いてあったシート名は、指す先のシートの名前にして残す
    (other, "Src!A1", "Dst", Some("Dst!D5")),
    (other, "D5", "Src", Some("D5")),
    (other, "D5", "Dst", Some("#REF!")),
    (other, "'Dst'!D5", "Src", Some("#REF!")),
    // 範囲の端: 片方の端だけを動かすと伸び縮みする
    (edge, "SUM(A1:A10)", "Src", Some("SUM(A1:A15)")),
    (edge, "SUM($A$1:$A$10)", "Src", Some("SUM($A$1:$A$15)")),
    (edge, "SUM(A10:A12)", "Src", Some("SUM(A12:A15)")),
    (edge, "SUM(A1:A9)", "Src", Some("SUM(A1:A9)")),
    // 変わらない式は、空白や小文字も元のまま
    (same, "sum( c1 ,  d9 )", "Src", Some("sum( c1 ,  d9 )")),
    // 読めない式
    (same, "SUM(", "Src", None),
  ]
  for c in cases {
    let (mv, text, home, want) = c
    let got = (@formula.move_rewrite(mv).stay)(text, home, 0, 0)
    assert_eq(got, want, msg="\{text} at \{home}")
  }
}

///|
test "move_rewrite の moving: 動く式自身の参照はずらさず、指す先が動いたものだけ書き換える" {
  // (移動, 式, 動く前のシート, 結果)
  let cases : Array[(@core.RangeMove, String, String, String?)] = [
    (same, "C1", "Src", Some("C1")),
    (same, "A1", "Src", Some("D5")),
    (same, "B1+C9", "Src", Some("E5+C9")),
    (same, "D5", "Src", Some("#REF!")),
    // 別のシートへ: 動かない参照に元のシート名を付け、動いた先はシート名を付けない
    (other, "C1", "Src", Some("Src!C1")),
    (other, "A1", "Src", Some("D5")),
    (other, "Src!B2", "Src", Some("Dst!E6")),
    (other, "Dst!A1", "Src", Some("Dst!A1")),
    (other, "Dst!D5", "Src", Some("#REF!")),
    (other, "SUM(C1:C9)", "Src", Some("SUM(Src!C1:C9)")),
    (other, "SUM(C1.:.C9)", "Src", Some("SUM(_xlfn.TRIMRANGE(Src!C1:C9,3,3))")),
    (other, "SUM(A:A)", "Src", Some("SUM(Src!A:A)")),
  ]
  for c in cases {
    let (mv, text, home, want) = c
    let got = (@formula.move_rewrite(mv).moving)(text, home, 0, 0)
    assert_eq(got, want, msg="\{text} at \{home}")
  }
}

///|
test "move_rewrite: drow と dcol は、先に相対の参照をずらしてから書き換える" {
  let rewrite = @formula.move_rewrite(same)
  // 条件付き書式の始まりが A1 から A2 へ: B1 は B2 として読み、B2 は動いて E6
  assert_eq((rewrite.stay)("B1", "Src", 1, 0), Some("E6"))
  assert_eq((rewrite.stay)("$C$1", "Src", 1, 0), Some("$C$1"))
}
