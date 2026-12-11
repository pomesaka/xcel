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
/// 外部の参照が指す先。シート名は外部のブックのシート名で、書かれた綴りのまま持つ。
#derive(Eq, Debug)
pub(all) enum ExternalTarget {
  BookCell(String, CellAddr)
  BookArea(String, AreaRef)
  /// 外部のブックの名前。シートで絞っていれば Some
  BookName(String?, String)
}

///|
/// 3D 参照のシートの並び（`Sheet1:Sheet3!`）。両端のシートの名前を書かれた綴りと順のまま持つ。間のシートは持たず、
/// 評価と依存の取り出しのたびにブックのシートの並びから導く（Excel は、間に足したシートを含め、間から出したシートを
/// 除く）。両端がブックの並びで逆でも、両端の間のシートを指す。
/// 根拠: 3D 参照の文書（https://support.microsoft.com/en-us/office/create-a-3-d-reference-to-the-same-cell-range-on-multiple-worksheets-40ca91ff-9dcb-4ad1-99d2-787d0bc888b6）と
/// [MS-XLSX] 2.2.2 Formulas の `sheet-range = sheet-name ":" sheet-name / apostrophe sheet-name-special ":" sheet-name-special apostrophe`
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/3d025add-118d-4413-9856-ab65712ec1b0 、2026-12-06 に読んだ）。
#derive(Eq, Debug)
pub(all) struct SheetSpan {
  first : String
  last : String
}

///|
/// 両端の間のシート（両端を含む）を、order（ブックのシートの並び）の順と綴りで返す。名前は大文字小文字を区別せずに比べる。
/// どちらかの端が order に無ければ None（参照は #REF!）。
pub fn SheetSpan::resolve(
  self : SheetSpan,
  order : Array[String],
) -> Array[String]? {
  let find = (name : String) => {
    let lower = @core.name_key(name)
    order.search_by(n => @core.name_key(n) == lower)
  }
  guard (find(self.first), find(self.last)) is (Some(i), Some(j)) else {
    return None
  }
  Some(order[@cmp.minimum(i, j):@cmp.maximum(i, j) + 1].to_owned())
}

///|
#derive(Eq, Debug)
pub(all) enum UnaryOp {
  Neg
  Plus
}

///|
/// 2 項の演算子。Range は `:` で、両側の参照を囲む範囲を作る。Intersect は空白（`B2:D4 C3:E5`）で、両側の参照の
/// 重なる範囲を作る。参照の演算子（`:`、空白、`,`）は単項の `-` より強い。
/// 根拠: 演算子の文書の「参照の演算子」と「優先順位」の表
/// （https://support.microsoft.com/en-us/office/calculation-operators-and-precedence-in-excel-48be406d-4975-4d31-b2b8-7af9e0e2878a）と、
/// [MS-XLSX] 2.2.2 Formulas の `intersection-operator = space`（2026-12-06 に読んだ）。
/// FIXME: 文書の表は 3 つを同じ強さの行に置き、左から結合するとだけ書く。ここでは `:` を空白より強くした
/// （`A1 B1:C2` は `A1 (B1:C2)`）。Excel の実機で確かめていない
#derive(Eq, Debug)
pub(all) enum BinaryOp {
  Range
  Intersect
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
  /// 3D 参照 `Sheet1:Sheet3!A1`、`'A:C'!B2:B5`。1 つのセルも `Cells(a, a)` で持ち、両端が同じなら `A1` と書く。
  /// 文法に `Sheet1:Sheet3!#REF!` は無い（[MS-XLSX] の sheet-range-reference は A1-reference だけを受ける）
  Ref3d(SheetSpan, AreaRef)
  /// 定義された名前
  Name(String)
  /// 外部のブックの参照 `[1]Sheet1!A1`、`'[1]My Sheet'!A1:B2`、`[1]!名前`、`[1]Sheet1!名前`。番号は外部のブックの並びの
  /// 何番目か（1 から。core の Workbook::external）。値は外部のブックの控えを読む。行と列の編集、範囲の移動、シートの
  /// 編集では動かない（別のブックを指す）。式を写すとき（共有の式）の相対の番地はずらす
  External(Int32, ExternalTarget)
  /// シートで絞った定義された名前 `Sheet1!名前`。そのシートに限った名前を引き、無ければブック全体の名前を引く。
  /// シート名は書かれた綴りのまま持つ。行と列の編集と範囲の移動では動かず、シートの名前の変更と削除だけで変わる。
  /// FIXME: そのシートに限った名前が無いとき、Excel がブック全体の名前を引くかは確かめていない
  SheetName(String, String)
  Unary(UnaryOp, Expr)
  Percent(Expr)
  Binary(BinaryOp, Expr, Expr)
  /// 実装した関数の名前は大文字で持ち、xlsx の `_xlfn.` の接頭辞は外す。実装していない関数は書かれた綴りのまま持つ。
  /// LET と LAMBDA が束縛した名前で呼ぶ `f(3)`（xlsx では `_xlpm.f(3)`）は、接頭辞を外した綴りのまま持つ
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
  /// LAMBDA の省ける引数の名前 `[y]`（xlsx では `_xlop.y`）。構文解析は LAMBDA の最後でない引数にだけ置く
  OptionalParam(String)
  /// 関数の省略した引数（`IF(A1,,2)` の 2 番目）。構文解析は関数の引数にだけ置く
  Missing
  /// 構造化参照 `Sales[列]`、`Sales[[#This Row],[a]:[b]]`（Excel の表の名前と列の名前で範囲を指す。structured.mbt）。
  /// 表の名前だけの `Sales` は、構文では Name で、calc が定義された名前に無く表にある名前を Structured に引く。
  /// セルの番地に読める名前（`T1`）の後の `[` は構造化参照にならない（Excel も表の名前にセルの番地を許さない）
  Structured(StructuredRef)
}

///|
/// 構造化参照の中身。table が None は表の名前を省いた形（`[列]`）で、式のセルを含む表を指す。
/// cols は列の名前の両端（1 列は (a, a)、書いた綴りのまま）。None は表の全部の列。
#derive(Eq, Debug)
pub(all) struct StructuredRef {
  table : String?
  items : TableItems
  cols : (String, String)?
}

///|
/// 構造化参照が指す行（[MS-XLSX] 2.2.2 Formulas の keyword と keyword-list）。
/// 許される組は `[#Headers],[#Data]` と `[#Data],[#Totals]` だけで、#This Row はほかと組めない。
#derive(Eq, Debug)
pub(all) enum TableItems {
  /// `[#Data]`。見出しと集計を除いた行。キーワードを書かない形（`T1[a]`、`T1[]`）もこれ
  Data
  /// `[#All]`
  All
  /// `[#Headers]`
  Headers
  /// `[#Totals]`
  Totals
  /// `[#This Row]`（画面の綴りは `@`）。式のセルの行
  ThisRow
  /// `[#Headers],[#Data]`
  HeadersData
  /// `[#Data],[#Totals]`
  DataTotals
}
