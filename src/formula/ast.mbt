///|
/// 式の中のセルの位置。row と col は 0 から数え、`$` の付いた方を abs で持つ。
/// 共有の式をずらすとき、abs でない方だけが動く。
#derive(Eq, Debug)
pub(all) struct CellAddr {
  row : Int32
  col : Int32
  row_abs : Bool
  col_abs : Bool
}

///|
pub fn CellAddr::to_cell_ref(self : CellAddr) -> @core.CellRef {
  { row: self.row, col: self.col, }
}

///|
/// 列だけか行だけの範囲の端。`$C` は index=2、abs=true。`3` は index=2、abs=false。
#derive(Eq, Debug)
pub(all) struct LineRef {
  index : Int32
  abs : Bool
}

///|
/// 範囲。`A1:B2` はセルの端、`A:C` は列の端、`1:3` は行の端を持つ。
/// 列の端と行の端は、セルの端と組まない（Excel にその書き方は無い）。
#derive(Eq, Debug)
pub(all) enum AreaRef {
  Cells(CellAddr, CellAddr)
  Cols(LineRef, LineRef)
  Rows(LineRef, LineRef)
}

///|
/// 端を切る参照（Trim Refs）の、範囲の `:` の替わりの綴りと、TRIMRANGE の trim_rows と trim_cols の値。
/// Leading は `.:`（1）、Trailing は `:.`（2）、Both は `.:.`（3）。
/// 根拠: TRIMRANGE の文書の Trim Refs の表（https://support.microsoft.com/en-us/office/trimrange-function-d7812248-3bc5-4c6b-901c-1afa9564f999）。
#derive(Eq, Debug)
pub(all) enum Trim {
  Leading
  Trailing
  Both
}

///|
#derive(Eq, Debug)
pub(all) enum UnaryOp {
  Neg
  Plus
}

///|
/// 2 項の演算子。Range は `:` で、両側の参照を囲む範囲を作る。
#derive(Eq, Debug)
pub(all) enum BinaryOp {
  Range
  Pow
  Mul
  Div
  Add
  Sub
  Concat
  Eq
  Ne
  Lt
  Le
  Gt
  Ge
}

///|
/// 数式の構文木。sheet が None の参照は、式のあるシートを指す。
/// Paren は書かれた括弧をそのまま持ち、文字列に戻したときに元の綴りに近づける。
#derive(Eq, Debug)
pub(all) enum Expr {
  Number(Double)
  Text(String)
  Bool(Bool)
  Error(@core.ErrorValue)
  /// `A1`、`Sheet1!$B$2`
  Cell(String?, CellAddr)
  /// `A1:B2`、`A:C`、`1:3`
  Area(String?, AreaRef)
  /// 定義された名前
  Name(String)
  Unary(UnaryOp, Expr)
  Percent(Expr)
  Binary(BinaryOp, Expr, Expr)
  /// 関数の名前は大文字で持ち、xlsx の `_xlfn.` の接頭辞は外す。LET と LAMBDA が束縛した名前で呼ぶ
  /// `f(3)`（xlsx では `_xlpm.f(3)`）は、接頭辞を外した綴りのまま持つ
  Call(String, Array[Expr])
  /// 関数の値を返す式を、その場で呼ぶ（`LAMBDA(x,x+1)(5)`）
  Apply(Expr, Array[Expr])
  /// `{1,2;3,4}`。行の並びで、どの行も同じ長さ。要素は数値、文字列、真偽値、エラー値（Empty は入らない）
  ArrayConst(Array[Array[@core.Value]])
  Paren(Expr)
  /// 範囲の和 `(A1:B2,C3)`。括弧を含めて 1 つの式で、要素は 2 つ以上。括弧の中の `,` だけが和で、関数の引数を区切る
  /// `,` とは違う（構文解析は `(` の後に `,` が続いたときだけ作る）。要素はどれも参照になる式のつもりだが、構文では
  /// 限らず、評価で参照にならなければ #VALUE!
  Union(Array[Expr])
  /// 端を切る参照 `A1.:.E10`、`A:.A`。中は範囲（Area）で、行の編集や範囲の移動は中の範囲を書き換える。
  /// 評価は TRIMRANGE と同じ。印字は元の綴り（xlsx の保存の綴りを文書で確かめられないため。FIXME: Excel の保存した
  /// ファイルで確かめる）。中が #REF! になれば、印字も #REF!
  Trimmed(Trim, Expr)
  /// LAMBDA の省ける引数の名前 `[y]`（xlsx では `_xlop.y`）。構文解析は LAMBDA の最後でない引数にだけ置く
  OptionalParam(String)
  /// 関数の省略した引数（`IF(A1,,2)` の 2 番目）。構文解析は関数の引数にだけ置く
  Missing
}
