///|
/// 配列を返す関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 文書は結果を画像でしか見せないので、説明の文が写したデータと合わせて結果を 1 通りに決める行だけを入れ、
/// その行に「結果は文書の説明の文から決めた」と書く。
/// 次の関数は、例のデータか結果が画像だけで、説明の文も結果を決めないので入れていない:
/// FILTER、SORT、SORTBY、TRANSPOSE、UNIQUE、VLOOKUP、XLOOKUP。TRIMRANGE の文書には Examples が無い。
test "文書の例: 配列を返す関数" {
  check_doc_examples([
    // CHOOSECOLS: https://support.microsoft.com/en-us/excel/functions/choosecols-function
    // 結果は文書の説明の文から決めた
    doc(
      "CHOOSECOLS",
      "=CHOOSECOLS(A2:E7,1,3,5,1)",
      Spill([
        [n(1), n(3), n(5), n(1)],
        [n(6), n(8), n(10), n(6)],
        [n(11), n(13), n(15), n(11)],
        [n(16), n(18), n(20), n(16)],
        [n(21), n(23), n(25), n(21)],
        [n(26), n(28), n(30), n(26)],
      ]),
      cells=array_put(0, array_count_rows(6, 5)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "CHOOSECOLS",
      "=CHOOSECOLS(A2:D7,3,4)",
      Spill([
        [n(13), n(14)],
        [n(15), n(16)],
        [n(17), n(18)],
        [n(19), n(20)],
        [n(21), n(22)],
        [n(23), n(24)],
      ]),
      cells=array_choosecols(),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "CHOOSECOLS",
      "=CHOOSECOLS(A2:D7,-1,-2)",
      Spill([
        [n(14), n(13)],
        [n(16), n(15)],
        [n(18), n(17)],
        [n(20), n(19)],
        [n(22), n(21)],
        [n(24), n(23)],
      ]),
      cells=array_choosecols(),
    ),
    // CHOOSEROWS: https://support.microsoft.com/en-us/excel/functions/chooserows-function
    // 3 つ目の例（=CHOOSEROWS(A2:B7,-1,-2)）は、説明の文が「4 行目と 3 行目」と書き、6 行の範囲の式と合わないので入れていない
    // 結果は文書の説明の文から決めた
    doc(
      "CHOOSEROWS",
      "=CHOOSEROWS(A2:B7,1,3,5,1)",
      Spill([[n(1), n(2)], [n(5), n(6)], [n(9), n(10)], [n(1), n(2)]]),
      cells=array_put(0, array_count_rows(6, 2)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "CHOOSEROWS",
      "=CHOOSEROWS(A2:B7,{1,3},5,1)",
      Spill([[n(1), n(2)], [n(5), n(6)], [n(9), n(10)], [n(1), n(2)]]),
      cells=array_put(0, array_count_rows(6, 2)),
    ),
    // COLUMN: https://support.microsoft.com/en-us/excel/functions/column-function
    // Examples は画像だけなので、Description の文にある例を入れた
    doc("COLUMN", "=COLUMN(D10)", Exact(n(4))),
    // DROP: https://support.microsoft.com/en-us/excel/functions/drop-function
    // 結果は文書の説明の文から決めた
    doc(
      "DROP",
      "=DROP(A2:C4,2)",
      Spill([[n(7), n(8), n(9)]]),
      cells=array_put(0, array_count_rows(3, 3)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "DROP",
      "=DROP(A2:C4,,2)",
      Spill([[n(3)], [n(6)], [n(9)]]),
      cells=array_put(0, array_count_rows(3, 3)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "DROP",
      "=DROP(A2:C4,-2)",
      Spill([[n(1), n(2), n(3)]]),
      cells=array_put(0, array_count_rows(3, 3)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "DROP",
      "=DROP(A2:C4,2,2)",
      Spill([[n(9)]]),
      cells=array_put(0, array_count_rows(3, 3)),
    ),
    // EXPAND: https://support.microsoft.com/en-us/excel/functions/expand-function
    // 結果は文書の説明の文から決めた
    doc(
      "EXPAND",
      "=EXPAND(A2:B3,3,3)",
      Spill([
        [n(1), n(2), err(NA)],
        [n(3), n(4), err(NA)],
        [err(NA), err(NA), err(NA)],
      ]),
      cells=array_put(0, array_count_rows(2, 2)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "EXPAND",
      "=EXPAND(A2,3,3, \"-\")",
      Spill([
        [n(1), t("-"), t("-")],
        [t("-"), t("-"), t("-")],
        [t("-"), t("-"), t("-")],
      ]),
      cells=array_put(0, array_count_rows(2, 2)),
    ),
    // HSTACK: https://support.microsoft.com/en-us/excel/functions/hstack-function
    // 1 つ目の例の表は、式の参照（A2:C3 と E2:G3）から、D 列を空けて置いたと読んだ
    // 結果は文書の説明の文から決めた
    doc(
      "HSTACK",
      "=HSTACK(A2:C3,E2:G3)",
      Spill([
        [t("A"), t("B"), t("C"), t("AA"), t("BB"), t("CC")],
        [t("D"), t("E"), t("F"), t("DD"), t("EE"), t("FF")],
      ]),
      cells=array_letters_pairs(),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "HSTACK",
      "=HSTACK(A2:B4,C2:D3,E2:F2)",
      Spill([
        [n(1), n(2), t("A"), t("B"), t("X"), t("Y")],
        [n(3), n(4), t("C"), t("D"), err(NA), err(NA)],
        [n(5), n(6), err(NA), err(NA), err(NA), err(NA)],
      ]),
      cells=array_three_xy(),
    ),
    // 説明の文の「F3 は空なので 0 が入る」も合わせて結果を決めた
    // 結果は文書の説明の文から決めた
    doc(
      "HSTACK",
      "=HSTACK(A2:B4,C2:D3,E2:F3)",
      Spill([
        [n(1), n(2), t("A"), t("B"), t("C"), err(Value)],
        [n(3), n(4), t("D"), t("E"), t("F"), n(0)],
        [n(5), n(6), err(NA), err(NA), err(NA), err(NA)],
      ]),
      cells=array_three_value(),
    ),
    // TAKE: https://support.microsoft.com/en-us/excel/functions/take-function
    // 結果は文書の説明の文から決めた
    doc(
      "TAKE",
      "=TAKE(A2:C4,2)",
      Spill([[n(1), n(2), n(3)], [n(4), n(5), n(6)]]),
      cells=array_put(0, array_count_rows(3, 3)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "TAKE",
      "=TAKE(A2:C4,,2)",
      Spill([[n(1), n(2)], [n(4), n(5)], [n(7), n(8)]]),
      cells=array_put(0, array_count_rows(3, 3)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "TAKE",
      "=TAKE(A2:C4,-2)",
      Spill([[n(4), n(5), n(6)], [n(7), n(8), n(9)]]),
      cells=array_put(0, array_count_rows(3, 3)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "TAKE",
      "=TAKE(A2:C4,2,2)",
      Spill([[n(1), n(2)], [n(4), n(5)]]),
      cells=array_put(0, array_count_rows(3, 3)),
    ),
    // TOCOL: https://support.microsoft.com/en-us/excel/functions/tocol-function
    // 4 つ目の例（=TOCOL(A2:D4,1,TRUE)）は、説明の文が空のセルの扱いを書かないので入れていない
    // 結果は文書の説明の文から決めた
    doc(
      "TOCOL",
      "=TOCOL(A2:D4)",
      Spill(array_names(true).map(v => [v])),
      cells=array_put(0, array_names_rows(true)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "TOCOL",
      "=TOCOL(A2:D4)",
      Spill([..array_names(false), n(0), n(0)].map(v => [v])),
      cells=array_put(0, array_names_rows(false)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "TOCOL",
      "=TOCOL(A2:D4,1)",
      Spill(array_names(false).map(v => [v])),
      cells=array_put(0, array_names_rows(false)),
    ),
    // TOROW: https://support.microsoft.com/en-us/excel/functions/torow-function
    // 4 つ目の例（=TOROW(A2:D4,1,TRUE)）は、説明の文が空のセルの扱いを書かないので入れていない
    // 結果は文書の説明の文から決めた
    doc(
      "TOROW",
      "=TOROW(A2:D4)",
      Spill([array_names(true)]),
      cells=array_put(0, array_names_rows(true)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "TOROW",
      "=TOROW(A2:D4)",
      Spill([[..array_names(false), n(0), n(0)]]),
      cells=array_put(0, array_names_rows(false)),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "TOROW",
      "=TOROW(A2:D4,1)",
      Spill([array_names(false)]),
      cells=array_put(0, array_names_rows(false)),
    ),
    // VSTACK: https://support.microsoft.com/en-us/excel/functions/vstack-function
    // 1 つ目の例の表は、式の参照（A2:C3 と E2:G3）から、D 列を空けて置いたと読んだ
    // 結果は文書の説明の文から決めた
    doc(
      "VSTACK",
      "=VSTACK(A2:C3,E2:G3)",
      Spill([
        [t("A"), t("B"), t("C")],
        [t("D"), t("E"), t("F")],
        [t("AA"), t("BB"), t("CC")],
        [t("DD"), t("EE"), t("FF")],
      ]),
      cells=array_letters_pairs(),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "VSTACK",
      "=VSTACK(A2:B4,C2:D3,E2:F2)",
      Spill([
        [n(1), n(2)],
        [n(3), n(4)],
        [n(5), n(6)],
        [t("A"), t("B")],
        [t("C"), t("D")],
        [t("X"), t("Y")],
      ]),
      cells=array_three_xy(),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "VSTACK",
      "=VSTACK(A2:B4,C2:E3,F2)",
      Spill([
        [n(1), n(2), err(NA)],
        [n(3), n(4), err(NA)],
        [n(5), n(6), err(NA)],
        [t("A"), t("B"), t("C")],
        [t("D"), t("E"), t("F")],
        [err(Value), err(NA), err(NA)],
      ]),
      cells=array_three_value(),
    ),
    // WRAPCOLS: https://support.microsoft.com/en-us/excel/functions/wrapcols-function
    // 1 つ目の例（=WRAPCOLS(A2:F2,3)）は、説明の文が A2:G2 の 7 つを包むと書き、式の範囲と合わないので入れていない
    // 結果は文書の説明の文から決めた
    doc(
      "WRAPCOLS",
      "=WRAPCOLS(A2:G2,3,\"x\")",
      Spill([
        [t("A"), t("D"), t("G")],
        [t("B"), t("E"), t("x")],
        [t("C"), t("F"), t("x")],
      ]),
      cells=array_put(0, [array_a_to_g()]),
    ),
    // WRAPROWS: https://support.microsoft.com/en-us/excel/functions/wraprows-function
    // 結果は文書の説明の文から決めた
    doc(
      "WRAPROWS",
      "=WRAPROWS(A2:G2,3)",
      Spill([
        [t("A"), t("B"), t("C")],
        [t("D"), t("E"), t("F")],
        [t("G"), err(NA), err(NA)],
      ]),
      cells=array_put(0, [array_a_to_g()]),
    ),
    // 結果は文書の説明の文から決めた
    doc(
      "WRAPROWS",
      "=WRAPROWS(A2:G2,3,\"x\")",
      Spill([
        [t("A"), t("B"), t("C")],
        [t("D"), t("E"), t("F")],
        [t("G"), t("x"), t("x")],
      ]),
      cells=array_put(0, [array_a_to_g()]),
    ),
  ])
}

///|
/// 表を 2 行目の col0 列目（0 が A）から置く。Empty は置かない。
fn array_put(
  col0 : Int32,
  rows : Array[Array[@core.Value]],
) -> Array[(String, @core.Value)] {
  let letters = ["A", "B", "C", "D", "E", "F", "G"]
  let out = []
  for i, row in rows {
    for j, v in row {
      if v is Empty {
        continue
      }
      out.push(("\{letters[col0 + j]}\{i + 2}", v))
    }
  }
  out
}

///|
/// 1 から順に数を詰めた rows 行 cols 列の表。
fn array_count_rows(rows : Int32, cols : Int32) -> Array[Array[@core.Value]] {
  Array::makei(rows, i => {
    Array::makei(cols, j => n((i * cols + j + 1).to_double()))
  })
}

///|
/// CHOOSECOLS の 2 つ目と 3 つ目の例の表（A2:D7）。
fn array_choosecols() -> Array[(String, @core.Value)] {
  array_put(0, [
    [n(1), n(2), n(13), n(14)],
    [n(3), n(4), n(15), n(16)],
    [n(5), n(6), n(17), n(18)],
    [n(7), n(8), n(19), n(20)],
    [n(9), n(10), n(21), n(22)],
    [n(11), n(12), n(23), n(24)],
  ])
}

///|
/// HSTACK と VSTACK の 1 つ目の例の表（A2:C3 と E2:G3）。
fn array_letters_pairs() -> Array[(String, @core.Value)] {
  [
    ..array_put(0, [[t("A"), t("B"), t("C")], [t("D"), t("E"), t("F")]]),
    ..array_put(4, [[t("AA"), t("BB"), t("CC")], [t("DD"), t("EE"), t("FF")]]),
  ]
}

///|
/// HSTACK と VSTACK の 2 つ目の例の表（A2:F4）。
fn array_three_xy() -> Array[(String, @core.Value)] {
  array_put(0, [
    [n(1), n(2), t("A"), t("B"), t("X"), t("Y")],
    [n(3), n(4), t("C"), t("D")],
    [n(5), n(6)],
  ])
}

///|
/// HSTACK と VSTACK の 3 つ目の例の表（A2:F4）。F2 の #VALUE! はエラー値と読んだ。
fn array_three_value() -> Array[(String, @core.Value)] {
  array_put(0, [
    [n(1), n(2), t("A"), t("B"), t("C"), err(Value)],
    [n(3), n(4), t("D"), t("E"), t("F")],
    [n(5), n(6)],
  ])
}

///|
/// TOCOL と TOROW の例の名前を行の順に並べたもの。full が偽なら、表の最後の 2 つ（空のセル）を除く。
fn array_names(full : Bool) -> Array[@core.Value] {
  let names = [
    "Ben", "Peter", "Mary", "Sam", "John", "Hillary", "Jenny", "James", "Agnes",
    "Harry",
  ]
  if full {
    names.push("Felicity")
    names.push("Joe")
  }
  names.map(t)
}

///|
/// TOCOL と TOROW の例の表（A2:D4）。
fn array_names_rows(full : Bool) -> Array[Array[@core.Value]] {
  let names = array_names(full)
  Array::makei(3, i => {
    Array::makei(4, j => names.get(i * 4 + j).unwrap_or(Empty))
  })
}

///|
/// WRAPCOLS と WRAPROWS の例の表（A2:G2）。
fn array_a_to_g() -> Array[@core.Value] {
  ["A", "B", "C", "D", "E", "F", "G"].map(t)
}
