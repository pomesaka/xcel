///|
test "formula_refs: 式の中の参照の位置、シート名、範囲" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  let all_rows = (c0 : Int32, c1 : Int32) => @core.Range::{
    start: { row: 0, col: c0, },
    end: { row: @core.MAX_ROWS - 1, col: c1, },
  }
  let cases : Array[(String, Array[(String, String?, @core.Range)])] = [
    ("=A1+B2", [("A1", None, r("A1")), ("B2", None, r("B2"))]),
    ("=SUM($A$1:b3)*2", [("$A$1:b3", None, r("A1:B3"))]),
    ("=C4:A1", [("C4:A1", None, r("A1:C4"))]),
    ("=Sheet2!B3", [("Sheet2!B3", Some("Sheet2"), r("B3"))]),
    ("='a ''b'!A1:A2", [("'a ''b'!A1:A2", Some("a 'b"), r("A1:A2"))]),
    ("=SUM(A:C)", [("A:C", None, all_rows(0, 2))]),
    (
      "=SUM(3:5)",
      [
        (
          "3:5",
          None,
          {
            start: { row: 2, col: 0, },
            end: { row: 4, col: @core.MAX_COLS - 1, },
          },
        ),
      ],
    ),
    ("=SUM($A:$C)", [("$A:$C", None, all_rows(0, 2))]),
    ("=A1:B2:C3", [("A1:B2", None, r("A1:B2")), ("C3", None, r("C3"))]),
    // 列と行の混ざった範囲、ほかのブックの参照は読まない
    ("=A:5", []),
    ("=[1]Sheet1!A1+B1", [("B1", None, r("B1"))]),
    // 関数の名前、文字列の中、名前、数は参照でない
    ("=LOG10(\"A1\")+Total+1.5", []),
    // 打ちかけの式も、読めたところまで
    ("=A1+", [("A1", None, r("A1"))]),
    ("=「あ」&D4", [("D4", None, r("D4"))]),
  ]
  for c in cases {
    let (text, want) = c
    let got = @view.formula_refs(text).map(f => {
      (
        text.view(start_offset=f.start, end_offset=f.end).to_string(),
        f.sheet,
        f.range,
      )
    })
    assert_eq(got, want, msg=text)
  }
}
