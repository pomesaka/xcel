///|
/// 条件付き書式と入力規則。式は `=` を付けない文字列で持ち、評価は src/formula がする。
/// 式の中の相対参照は、範囲の左上のセル（sqref の最初の範囲の左上）から見た位置で書かれている。

///|
/// 値を比べる演算子と、比べる式。between と notBetween は 2 つの式を必ず持つ。
#derive(Eq, Debug)
pub(all) enum Comparison {
  Between(String, String)
  NotBetween(String, String)
  Equal(String)
  NotEqual(String)
  GreaterThan(String)
  GreaterThanOrEqual(String)
  LessThan(String)
  LessThanOrEqual(String)
}

///|
/// 条件付き書式の規則の種類。xlsx の `<cfRule type="…">`。
#derive(Eq, Debug)
pub(all) enum CfKind {
  /// `type="expression"`。式が真ならセルに書式を当てる。
  Expression(String)
  /// `type="cellIs"`。セルの値を比べる。
  CellIs(Comparison)
  /// `type="duplicateValues"`。規則の範囲の中で、同じ値が 2 つ以上あるセルに当てる。
  DuplicateValues
  /// `type="uniqueValues"`。規則の範囲の中で、値が 1 つしか無いセルに当てる。
  UniqueValues
  /// まだ解釈しない種類（colorScale、dataBar、iconSet、top10 など）。xlsx の type の綴りを持つ。
  /// 評価では当たらない扱いにせず、評価できないと返すこと。
  Unsupported(String)
}

///|
/// 条件付き書式の 1 つの規則。
#derive(Eq, Debug)
pub(all) struct CfRule {
  kind : CfKind
  /// 小さいほど先に当てる。
  priority : Int32
  stop_if_true : Bool
  /// StyleTable::dxfs の番号。書式を持たない規則（dataBar など）は None。
  dxf : Int32?
}

///|
/// 1 つの `<conditionalFormatting>`。同じ範囲に当てる規則の並び。
#derive(Eq, Debug)
pub(all) struct ConditionalFormat {
  /// sqref。空白で区切られた範囲を順に持つ。空にしない（Sheet::add_conditional_format が断る）。
  ranges : Array[Range]
  rules : Array[CfRule]
}

///|
/// 入力規則で許す値。xlsx の `<dataValidation type="…">` と formula1、formula2。
#derive(Eq, Debug)
pub(all) enum ValidationKind {
  /// `type="none"`。メッセージだけを出す規則。
  AnyValue
  /// 選択肢。`"A,B,C"` の並びか、範囲を指す式（`Sheet2!$A$1:$A$9`、名前）。
  List(String)
  Whole(Comparison)
  Decimal(Comparison)
  Date(Comparison)
  Time(Comparison)
  TextLength(Comparison)
  Custom(String)
}

///|
/// 入力のときに出すメッセージ。
#derive(Eq, Debug)
pub(all) struct ValidationMessage {
  title : String
  text : String
}

///|
/// 入力規則の、値を断るときの強さ。
#derive(Eq, Debug)
pub(all) enum ErrorStyle {
  Stop
  Warning
  Information
}

///|
/// 1 つの `<dataValidation>`。
#derive(Eq, Debug)
pub(all) struct DataValidation {
  ranges : Array[Range]
  kind : ValidationKind
  allow_blank : Bool
  /// 選択肢のドロップダウンを出すか。xlsx の showDropDown は「出さない」の意味なので、読む側で反転する。
  show_dropdown : Bool
  error_style : ErrorStyle
  /// 入力のときにメッセージを出すか（showInputMessage）。文があっても出さない設定がある。
  show_prompt : Bool
  /// 規則に合わない値を断るときにメッセージを出すか（showErrorMessage）。
  show_error : Bool
  prompt : ValidationMessage?
  error : ValidationMessage?
}

///|
/// オートフィルター。並べ替えと絞り込みの条件はまだ解釈しない。
#derive(Eq, Debug)
pub(all) struct AutoFilter {
  range : Range
}

///|
/// 固定した行と列。rows 行と cols 列を固定する。0 はその向きに固定しない。
#derive(Eq, Debug)
pub(all) struct Freeze {
  rows : Int32
  cols : Int32
}
