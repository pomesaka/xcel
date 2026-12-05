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
      iso_date(wb.to_1900_serial(x))
    _ => None
  }
  Some({ value: cell.value, text, format_error, formula: cell.formula, date, })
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
/// シリアル値を `yyyy-mm-dd`（秒で丸めて時刻が 0 でなければ `yyyy-mm-ddThh:mm:ss`）にする。範囲の外は None。
/// シリアル値 0（1900-01-00）と 60（1900-02-29）は、Excel の暦のとおり実在しない日付の綴りになる。
pub fn iso_date(serial : Double) -> String? {
  guard @core.serial_to_datetime(serial) is Some(dt) else { return None }
  let p = fn(n : Int32, w : Int32) { n.to_string().pad_start(w, '0') }
  let d = p(dt.date.year, 4) +
    "-" +
    p(dt.date.month, 2) +
    "-" +
    p(dt.date.day, 2)
  if dt.hour == 0 && dt.minute == 0 && dt.second == 0 {
    Some(d)
  } else {
    Some(
      d + "T" + p(dt.hour, 2) + ":" + p(dt.minute, 2) + ":" + p(dt.second, 2),
    )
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
