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
  let formula = cell.formula.map(f => { ..f, text: display_formula(f.text), })
  Some({ value: cell.value, text, format_error, formula, date, })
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

///|
/// ファイルの式に付く、新しい関数とその引数の接頭辞。Excel の画面には出ない。
let hidden_prefixes : Array[String] = ["_xlfn.", "_xlws.", "_xlpm."]

///|
/// 式を Excel の画面に近い綴りにする。`_xlfn.` `_xlws.` `_xlpm.` の接頭辞を外す（大文字と小文字を区別しない）。
/// 文字列の定数 `"…"`、引用したシート名 `'…'`、構造化参照の `[…]` の中は変えない。構造化参照の中の `'` は
/// 次の文字を逃がす印で、引用の始まりではない。`_xlfn.SINGLE(x)` と `_xlfn.ANCHORARRAY(x)` は、Excel の画面の
/// `@x` と `x#` に直さず、接頭辞だけを外す。見せるためだけの綴りで、ファイルに書き戻す式は元の文字のまま持つ。
pub fn display_formula(text : String) -> String {
  guard text.to_lower().contains("_xl") else { return text }
  let chars = text.to_array()
  let prefixes = hidden_prefixes.map(p => p.to_array())
  let starts_at = fn(i : Int32, p : Array[Char]) -> Bool {
    if i + p.length() > chars.length() {
      return false
    }
    for k, c in p {
      if chars[i + k].to_string().to_lower() != c.to_string() {
        return false
      }
    }
    true
  }
  let buf = StringBuilder(capacity=text.length())
  let mut quote : Char? = None
  let mut depth = 0
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if quote is Some(q) {
      // 閉じの引用符。2 つ続けば引用符そのもので、次の周回でまた開く。
      if c == q {
        quote = None
      }
    } else if depth > 0 {
      if c == '\'' && i + 1 < chars.length() {
        // 構造化参照の中の逃がしの印と、逃がした文字をそのまま写す
        buf.write_char(c)
        i += 1
        buf.write_char(chars[i])
        i += 1
        continue
      } else if c == '[' {
        depth += 1
      } else if c == ']' {
        depth -= 1
      }
    } else if c == '"' || c == '\'' {
      quote = Some(c)
    } else if c == '[' {
      depth = 1
    } else if prefixes.search_by(p => starts_at(i, p)) is Some(k) {
      i += prefixes[k].length()
      continue
    }
    buf.write_char(c)
    i += 1
  }
  buf.to_string()
}
