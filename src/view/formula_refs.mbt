///|
/// 打っている式の中の参照の位置と範囲。画面が、参照を色分けし、その範囲を格子に同じ色の枠で描くのに使う。

///|
/// 式の文字の中の 1 つの参照。start と end は式の文字の中の位置（UTF-16 の単位。end は含まない）で、
/// シート名（`Sheet2!`）があればそれも含む。
#derive(Eq, Debug)
pub(all) struct FormulaRef {
  start : Int32
  end : Int32
  /// 書かれたシート名（引用を外したもの）。無ければ None（式のあるシートを指す）
  sheet : String?
  range : @core.Range
}

///|
/// 式の文字から参照を読む。セル（`B3`、`$B$3`）、範囲（`A1:C4`）、列だけ（`A:C`）、行だけ（`3:5`）と、
/// その前のシート名（`Sheet2!`、`'a b'!`）を読む。関数の名前（後ろが `(`）と、文字列の定数の中は読まない。
/// 3 つ続く範囲（`A1:B2:C3`）は、前の 2 つの範囲と残りのセルに分けて読む。ほかのブックの参照は読まない。
/// FIXME: 定義された名前、こぼれた範囲（`A1#`）、端を切る参照（`A1.:.C4`）、3D 参照（`S1:S3!A1`）は色分けしない
pub fn formula_refs(text : String) -> Array[FormulaRef] {
  let pieces = @formula.formula_pieces(text)
  let n = pieces.length()
  // 各 piece の始まりの位置
  let at : Array[Int32] = []
  let mut pos = 0
  for p in pieces {
    at.push(pos)
    pos += p.text().length()
  }
  at.push(pos)
  let word = (i : Int32) => {
    match pieces.get(i) {
      Some(Word(w)) if !(pieces.get(i + 1) is Some(Sym('(') | Sym('!'))) =>
        Some(w)
      _ => None
    }
  }
  let colon = (i : Int32) => pieces.get(i) is Some(Sym(':'))
  let out = []
  let mut i = 0
  while i < n {
    guard word(i) is Some(w) else {
      i += 1
      continue
    }
    // ほかのブックの参照（`[1]Sheet1!A1`）のシート名は、開いているブックのシートでない
    if i >= 3 && pieces.get(i - 3) is Some(Raw(r)) && r.has_prefix("[") {
      i += 1
      continue
    }
    let (start, sheet) = match (pieces.get(i - 1), pieces.get(i - 2)) {
      (Some(Sym('!')), Some(Word(s))) if i >= 2 => (at[i - 2], Some(s))
      (Some(Sym('!')), Some(Quoted(q))) if i >= 2 =>
        (at[i - 2], Some(unquote_sheet(q)))
      _ => (at[i], None)
    }
    let second = if colon(i + 1) { word(i + 2) } else { None }
    let found = match (cell_parts(w), second.bind(cell_parts)) {
      (Some((c0, r0)), Some((c1, r1))) =>
        Some((ref_range(r0.index, c0.index, r1.index, c1.index), i + 2))
      (Some((c, r)), _) =>
        Some((ref_range(r.index, c.index, r.index, c.index), i))
      (None, _) =>
        match
          (
            second.bind(col_part),
            col_part(w),
            second.bind(row_part),
            row_part(w),
          ) {
          (Some(c1), Some(c0), _, _) =>
            Some((ref_range(0, c0.index, @core.MAX_ROWS - 1, c1.index), i + 2))
          (_, _, Some(r1), Some(r0)) =>
            Some((ref_range(r0.index, 0, r1.index, @core.MAX_COLS - 1), i + 2))
          _ => None
        }
    }
    match found {
      Some((range, last)) => {
        out.push({ start, end: at[last + 1], sheet, range, })
        i = last + 1
      }
      None => i += 1
    }
  }
  out
}

///|
/// 2 つの角から、左上と右下の範囲を作る（`C4:A1` も `A1:C4` と同じ）。
fn ref_range(r0 : Int32, c0 : Int32, r1 : Int32, c1 : Int32) -> @core.Range {
  {
    start: { row: @cmp.minimum(r0, r1), col: @cmp.minimum(c0, c1), },
    end: { row: @cmp.maximum(r0, r1), col: @cmp.maximum(c0, c1), },
  }
}
