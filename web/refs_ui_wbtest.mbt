///|
test "color_refs: 同じシートと範囲の参照は同じ色、新しい参照は次の色で、色の数を超えたら回る" {
  let refs = @view.formula_refs("=A1+B2+a1+Two!A1+two!A1+C1+D1+E1+F1+G1+H1")
  let got = color_refs(refs).map(c => c.color)
  // A1、B2、a1（A1 と同じ）、Two!A1、two!A1（同じ）、C1 … H1。8 つ目の違う参照の G1 で 0 に戻る
  assert_eq(got, [0, 1, 0, 2, 2, 3, 4, 5, 6, 0, 1])
}

///|
test "ref_frames: 今のシートを指す参照だけを、格子の行と列の数に切り詰めて描く" {
  let refs = color_refs(
    @view.formula_refs("=A1:B2+one!C3+Two!A1+A:A+Z1+B5:B999"),
  )
  // 格子は 10 行 × 20 列（A..T）。Z1 は格子の外から始まるので描かない
  assert_eq(ref_frames(refs, "One", 10, 20), [
    (0, 0, 0, 1, 1),
    (1, 2, 2, 2, 2),
    (3, 0, 0, 9, 0),
    (5, 4, 1, 9, 1),
  ])
}

///|
test "ref_frames: 格子の最後の行と列のセルは描き、その外は描かない" {
  let refs = color_refs(@view.formula_refs("=A11+U1+T10"))
  // 格子は 10 行 × 20 列。A11 と U1 は外、T10 は右下の角
  assert_eq(ref_frames(refs, "One", 10, 20), [(2, 9, 19, 9, 19)])
}
