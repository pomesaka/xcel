///|
/// Sheet1〜Sheet4 のブック。A1 は 1、2、3、4。A2 は Sheet2 だけ文字、Sheet3 だけ真偽値で、COUNT と COUNTA、AVERAGE と
/// AVERAGEA の違いが出る。B1 は Sheet4 だけ #DIV/0!。
fn cube_env() -> @formula.Env {
  env_of(
    [
      ("Sheet1!A1", n(1.0)),
      ("Sheet2!A1", n(2.0)),
      ("Sheet3!A1", n(3.0)),
      ("Sheet4!A1", n(4.0)),
      ("Sheet1!A2", n(10.0)),
      ("Sheet2!A2", t("x")),
      ("Sheet3!A2", b(true)),
      ("Sheet1!B2", n(5.0)),
      ("Sheet4!B1", err(Div0)),
    ],
    names=[("My3DRef", "Sheet2:Sheet3!A1")],
    sheet_names=["Sheet1", "Sheet2", "Sheet3", "Sheet4"],
  )
}

///|
/// 根拠: 3D 参照の文書の関数の表と、SHEETS の文書の例「Sheet2 と Sheet3 を含む My3DRef で 2」
/// （https://support.microsoft.com/en-us/office/create-a-3-d-reference-to-the-same-cell-range-on-multiple-worksheets-40ca91ff-9dcb-4ad1-99d2-787d0bc888b6 、
/// https://support.microsoft.com/en-us/office/sheets-function-770515eb-e1e8-45ce-8066-b557e5e4b80b）。
test "3D 参照は、受ける関数に両端の間の全部のシートの範囲を渡す" {
  check_table(
    [
      // 表の 20 個を 1 つずつ。A1:A2 は数 1,10,2,3、文字 1 つ、真偽値 1 つ
      ("SUM(Sheet1:Sheet3!A1:A2)", n(16.0)),
      ("AVERAGE(Sheet1:Sheet3!A1:A2)", n(4.0)),
      ("AVERAGEA(Sheet1:Sheet3!A1:A2)", n(17.0 / 6.0)),
      ("COUNT(Sheet1:Sheet3!A1:A2)", n(4.0)),
      ("COUNTA(Sheet1:Sheet3!A1:A2)", n(6.0)),
      ("MAX(Sheet1:Sheet3!A1)", n(3.0)),
      ("MAXA(Sheet2:Sheet3!A2)", n(1.0)),
      ("MIN(Sheet1:Sheet3!A1)", n(1.0)),
      ("MINA(Sheet2:Sheet3!A2)", n(0.0)),
      ("PRODUCT(Sheet1:Sheet4!A1)", n(24.0)),
      ("STDEV(Sheet1:Sheet3!A1)", n(1.0)),
      ("STDEVA(Sheet1:Sheet3!A1)", n(1.0)),
      ("STDEVP(Sheet1:Sheet2!A1)", n(0.5)),
      ("STDEVPA(Sheet1:Sheet2!A1)", n(0.5)),
      ("VAR(Sheet1:Sheet3!A1)", n(1.0)),
      ("VARA(Sheet1:Sheet3!A1)", n(1.0)),
      ("VARP(Sheet1:Sheet2!A1)", n(0.25)),
      ("VARPA(Sheet1:Sheet2!A1)", n(0.25)),
      ("SHEETS(Sheet1:Sheet3!A1)", n(3.0)),
      ("SHEETS(Sheet2:Sheet2!A1)", n(1.0)),
      ("ISREF(Sheet1:Sheet3!A1)", b(true)),
      // 列と行の参照、両端が逆、ほかの引数と混ぜる、引用した並び
      ("SUM(Sheet1:Sheet2!A:A)", n(13.0)),
      ("SUM(Sheet1:Sheet2!2:2)", n(15.0)),
      ("SUM(Sheet3:Sheet1!A1)", n(6.0)),
      ("SUM(Sheet1:Sheet3!A1,10)", n(16.0)),
      ("SUM('Sheet2:Sheet4'!A1)", n(9.0)),
      ("SUM((Sheet1:Sheet3!A1))", n(6.0)),
      // 間のシートのエラー値は伝わる
      ("SUM(Sheet1:Sheet4!B1)", err(Div0)),
      // 端のシートが無ければ #REF!
      ("SUM(Nope:Sheet3!A1)", err(Ref)),
      ("SUM(Sheet1:Nope!A1)", err(Ref)),
      ("SHEETS(Nope:Sheet3!A1)", err(Ref)),
      // 受けない関数、演算子、セルにそのまま、別の関数を通すと #VALUE!
      ("VAR.S(Sheet1:Sheet3!A1)", err(Value)),
      ("STDEV.S(Sheet1:Sheet3!A1)", err(Value)),
      ("SUMIF(Sheet1:Sheet3!A1,\">0\")", err(Value)),
      ("SUBTOTAL(9,Sheet1:Sheet3!A1)", err(Value)),
      ("CONCAT(Sheet1:Sheet3!A1)", err(Value)),
      ("ABS(Sheet1:Sheet3!A1)", err(Value)),
      ("Sheet1:Sheet2!A1+1", err(Value)),
      ("Sheet1:Sheet2!A1", err(Value)),
      ("Sheet2:Sheet2!A1", err(Value)),
      ("SUM(ABS(Sheet1:Sheet2!A1))", err(Value)),
      // 名前を通しても同じ
      ("SHEETS(My3DRef)", n(2.0)),
      ("SUM(My3DRef)", n(5.0)),
      ("My3DRef", err(Value)),
    ],
    cube_env(),
  )
}

///|
test "VSTACK はシートの順に縦に、HSTACK は横に積む" {
  let env = cube_env()
  assert_eq(ev_rows("VSTACK(Sheet1:Sheet3!A1:B1)", env), [
    [n(1.0), Empty],
    [n(2.0), Empty],
    [n(3.0), Empty],
  ])
  assert_eq(ev_rows("HSTACK(Sheet1:Sheet3!A1:A2)", env), [
    [n(1.0), n(2.0), n(3.0)],
    [n(10.0), t("x"), b(true)],
  ])
}

///|
test "sheet_edit_rewrite: 3D 参照の端の名前を変え、消した端を内側へ寄せ、間の編集では綴りを変えない" {
  let sheets = [
    "Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet5", "Sheet6", "Sheet7", "My S",
  ]
  // (式, シート, 新しい名前（None は削除）, 結果)
  let cases : Array[(String, String, String?, String)] = [
    ("SUM(Sheet2:Sheet6!A1)", "Sheet2", Some("X"), "SUM(X:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet6", Some("My T"), "SUM('Sheet2:My T'!A1)"),
    ("SUM(sheet2:Sheet6!A1)", "Sheet2", Some("X"), "SUM(X:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet4", Some("X"), "SUM(Sheet2:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet4", None, "SUM(Sheet2:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet1", None, "SUM(Sheet2:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet2", None, "SUM(Sheet3:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet6", None, "SUM(Sheet2:Sheet5!A1)"),
    // 両端が逆なら書いた向きを残し、消した端だけを内側の隣に替える
    ("SUM(Sheet6:Sheet2!A1)", "Sheet6", None, "SUM(Sheet5:Sheet2!A1)"),
    // 寄せて 1 枚になれば、ふつうの参照
    ("SUM(Sheet2:Sheet3!$A:$A)", "Sheet2", None, "SUM(Sheet3!$A:$A)"),
    ("SUM('Sheet7:My S'!A1)", "Sheet7", None, "SUM('My S'!A1)"),
    ("SUM(Sheet2:Sheet3!A1:B2)", "Sheet3", None, "SUM(Sheet2!A1:B2)"),
    // 1 枚だけの並びのシートを消すと #REF!
    ("SUM(Sheet2:Sheet2!A1)", "Sheet2", None, "SUM(#REF!)"),
  ]
  for c in cases {
    assert_eq(
      @formula.sheet_edit_rewrite(
        match c.2 {
          Some(t) => Rename(from=c.1, to=t)
          None => Delete(name=c.1)
        },
        sheets~,
      )(c.0, "Sheet1", 0, 0),
      Some(c.3),
      msg=c.0 + " / " + c.1,
    )
  }
}

///|
test "sheet_edit_rewrite: 並べ替えは、3D 参照の端をもう一方の端の向こうへ動かしたときだけ端を隣のシートに替える" {
  let sheets = ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet5", "Sheet6"]
  // (式, 移すシート, 移した後の位置, 結果)。例は Microsoft の 3-D 参照の文書の Move an endpoint の節
  let cases : Array[(String, String, Int32, String)] = [
    // 端の順を入れ替えない並べ替えは、綴りを変えない（間の範囲は今の並びで決まる）
    ("SUM(Sheet2:Sheet6!A1)", "Sheet4", 0, "SUM(Sheet2:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet1", 3, "SUM(Sheet2:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet2", 0, "SUM(Sheet2:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet2", 4, "SUM(Sheet2:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet6", 2, "SUM(Sheet2:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet6", 1, "SUM(Sheet2:Sheet5!A1)"),
    // 文書の例: Sheet2 を Sheet6 の後へ動かすと Sheet3:Sheet6、Sheet6 を Sheet2 の前へ動かすと Sheet2:Sheet5
    ("SUM(Sheet2:Sheet6!A1)", "Sheet2", 5, "SUM(Sheet3:Sheet6!A1)"),
    ("SUM(Sheet2:Sheet6!A1)", "Sheet6", 0, "SUM(Sheet2:Sheet5!A1)"),
    ("SUM(sheet2:Sheet6!A1)", "SHEET2", 5, "SUM(Sheet3:Sheet6!A1)"),
    // 隣り合う 2 枚の端を入れ替えると 1 枚のふつうの参照（文書に無い。未確認）
    ("SUM(Sheet2:Sheet3!A1)", "Sheet2", 2, "SUM(Sheet3!A1)"),
    // 3D 参照の無い式は変えない
    ("Sheet2!A1+1", "Sheet2", 5, "Sheet2!A1+1"),
  ]
  for c in cases {
    let (text, name, to, want) = c
    let from = sheets.search_by(s => s.to_lower() == name.to_lower()).unwrap()
    assert_eq(
      @formula.sheet_edit_rewrite(Move(name~, from~, to~), sheets~)(
        text, "Sheet1", 0, 0,
      ),
      Some(want),
      msg="\{text} \{name}->\{to}",
    )
  }
}
