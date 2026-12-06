///|
/// エージェントに見せるセルの形。CLI の read、diff の before と after、dump が使う。
/// core の Cell と書式の表から作る写しで、新しい決まりは持たない。
#derive(Eq, Debug)
pub(all) struct CellView {
  value : @core.Value
  /// 表示の形式を当てた文字。表示の形式が読めないときは General で出し、format_error に理由を入れる。
  text : String
  /// 表示の形式が読めなかった理由。text が Excel の画面と違いうることを、読む側が知るため。
  format_error : String?
  /// 式。新しい関数の接頭辞は display_formula で外してある。
  formula : @core.Formula?
  /// 日付の表示の形式が付いた数なら `yyyy-mm-dd`、時刻もあれば `yyyy-mm-ddThh:mm:ss`。
  date : String?
}

///|
/// 値と式の無いセル（書式だけのセル）と、置かれていないセルは None。agent-guide の「空のセルは出さない」。
pub fn cell_view(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> CellView? {
  guard sheet.get(at) is Some(cell) else { return None }
  if cell.value is Empty && cell.formula is None {
    return None
  }
  let (text, format_error) = match wb.display(sheet, at) {
    Ok(d) => (d.text, None)
    Err(e) => (fallback_text(cell.value), Some(error_text(e)))
  }
  let date = match (cell.value, wb.styles.num_fmt_of(cell.style)) {
    (Number(x), Ok(nf)) if nf.temporal() is Some(DateValue) =>
      @core.serial_to_datetime(wb.to_1900_serial(x)).map(fn(dt) { dt.to_iso() })
    _ => None
  }
  let formula = cell.formula.map(f => {
    ..f,
    text: @formula.display_formula(f.text),
  })
  Some({ value: cell.value, text, format_error, formula, date, })
}

///|
/// 中身 entry を、セル at の今の表示の形式で見せる文字。式は "=" と見せる綴り（@formula.display_formula）、空は ""。
/// 変更の一覧が、書き込みの前と後の中身を、セルの今の形式（日付のセルなら 46361 でなく 2026/12/6）で出すのに使う。
/// 形式が読めなければ General（fallback_text）。
pub fn entry_shown(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  at : @core.CellRef,
  entry : Entry,
) -> String {
  match entry {
    Formula(f) => "=" + @formula.display_formula(f)
    Value(v) => {
      let style = match sheet.get(at) {
        Some(c) => c.style
        None => 0
      }
      match wb.styles.num_fmt_of(style) {
        Ok(nf) =>
          nf.format(v, locale=wb.styles.locale(), date_system=wb.date_system()).text
        Err(_) => fallback_text(v)
      }
    }
  }
}

///|
fn error_text(e : @core.NumFmtError) -> String {
  match e {
    Unsupported(m) => "未対応の表示の形式: " + m
    Invalid(m) => "読めない表示の形式: " + m
  }
}

///|
/// 表示の形式を使わない文字。数は General。
pub fn fallback_text(v : @core.Value) -> String {
  match v {
    Empty => ""
    Number(x) => @core.general_number(x)
    Text(s) => s
    Bool(b) => if b { "TRUE" } else { "FALSE" }
    Error(e) => e.to_excel()
  }
}

///|
/// 表やキーに使う平らな値。日付の書式のセルは日付の文字にする。
#derive(Eq, Debug)
pub(all) enum FlatValue {
  FlatNumber(Double)
  FlatText(String)
  FlatBool(Bool)
  /// `yyyy-mm-dd`（時刻があれば `yyyy-mm-ddThh:mm:ss`）。
  FlatDate(String)
  FlatError(@core.ErrorValue)
}

///|
pub fn CellView::flat(self : CellView) -> FlatValue? {
  match (self.date, self.value) {
    (Some(d), _) => Some(FlatDate(d))
    (None, Number(x)) => Some(FlatNumber(x))
    (None, Text(s)) => Some(FlatText(s))
    (None, Bool(b)) => Some(FlatBool(b))
    (None, Error(e)) => Some(FlatError(e))
    (None, Empty) => None
  }
}

///|
/// キーや見出しとして比べるための文字。日付は日付の文字、数は General、ほかは fallback_text。
pub fn FlatValue::key_text(self : FlatValue) -> String {
  match self {
    FlatNumber(x) => @core.general_number(x)
    FlatText(s) => s
    FlatBool(b) => if b { "TRUE" } else { "FALSE" }
    FlatDate(d) => d
    FlatError(e) => e.to_excel()
  }
}
