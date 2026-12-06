///|
test "式は相対の位置に直して比べる" {
  // (説明, 前の式, 前のセル, 後の式, 後のセル, 同じと見るか)
  // 比べるシートは "S"。挿入は S だけに入れる
  let cases : Array[(String, String, String, String, String, Bool)] = [
    ("行がずれただけ", "B3*2", "C3", "B4*2", "C4", true),
    // 端を切る参照の点は、参照の端に付けたまま比べる
    (
      "端を切る参照もずれる", "SUM(A1:.A10)", "B1", "SUM(A2:.A11)", "B2",
      true,
    ),
    ("両端の点", "ROWS(A1.:.E6)", "B1", "ROWS(A2.:.E7)", "B2", true),
    // 行の編集で書き直った端を切る参照は TRIMRANGE の綴りになる
    (
      "書き直った端を切る参照", "SUM(A1:.A10)", "B1", "SUM(_xlfn.TRIMRANGE(A2:A11,2,2))",
      "B2", true,
    ),
    (
      "書き直った端を切る参照の点の種類が違えば違う", "SUM(A1:.A10)",
      "B1", "SUM(_xlfn.TRIMRANGE(A2:A11,1,1))", "B2", false,
    ),
    // 書き換えで作り直した綴りの、空白と大文字小文字の違いは同じと見る
    ("綴りだけの違い", "sum( b3 ,1)", "C3", "SUM(B4,1)", "C4", true),
    (
      "点の種類が違えば違う", "SUM(A1:.A10)", "B1", "SUM(A2.:A11)", "B2",
      false,
    ),
    (
      "範囲も同じくずれる", "SUM(A1:B3)+C3", "D3", "SUM(A2:B4)+C4", "D4",
      true,
    ),
    ("列がずれただけ", "B3*2", "C3", "C3*2", "D3", true),
    ("絶対の行は動かない", "$B$1*B3", "C3", "$B$1*B4", "C4", true),
    (
      "行だけ絶対、列だけ絶対", "B$1*$B3", "C3", "B$1*$B4", "C4", true,
    ),
    (
      "絶対の行が変われば違う", "$B$1*B3", "C3", "$B$2*B4", "C4", false,
    ),
    ("参照先が変われば違う", "B3*2", "C3", "B3*2", "C4", false),
    (
      "文字列の中は参照と見ない", "\"B3\"&B3", "C3", "\"B4\"&B4", "C4",
      false,
    ),
    (
      "関数の名前の数字は参照と見ない", "LOG10(B3)", "C3", "LOG10(B4)",
      "C4", true,
    ),
    (
      "ほかのシートの参照はずれない", "Other!B3*2", "C3", "Other!B3*2",
      "C4", true,
    ),
    (
      "ほかのシートの参照が変われば違う", "Other!B3*2", "C3", "Other!B4*2",
      "C4", false,
    ),
    (
      "ほかのシートの範囲の後ろ半分もずれない", "SUM('O x'!A1:B3)",
      "C3", "SUM('O x'!A1:B3)", "C4", true,
    ),
    (
      "比べるシートの名前付きの参照はずれる", "S!B3+'S'!B3", "C3",
      "S!B4+'S'!B4", "C4", true,
    ),
    ("行だけの参照", "SUM(3:3)", "C3", "SUM(4:4)", "C4", true),
    ("列だけの参照", "SUM(B:B)", "C3", "SUM(C:C)", "D3", true),
    (
      "構造化参照の中の逃がしの印", "T[a'[b]+B3", "C3", "T[a'[b]+B4",
      "C4", true,
    ),
    (
      "前にサロゲートの文字があっても位置を取り違えない",
      "\"😀\"&B3", "C3", "\"😀\"&B4", "C4", true,
    ),
  ]
  let cell = (f : String, a1 : String) => {
    let fc : FieldCell = {
      view: {
        value: Number(1.0),
        text: "1",
        format_error: None,
        formula: Some(@core.Formula::normal(f)),
        date: None,
      },
      level: 0,
      at: @core.CellRef::parse(a1).unwrap(),
    }
    Some(fc)
  }
  for c in cases {
    assert_eq(field_changed(cell(c.1, c.2), cell(c.3, c.4), "S"), !c.5, msg=c.0)
  }
}
