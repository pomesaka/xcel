///|
/// 並べ替えの比べ方。データの並べ替え（sort_order）と SORT、SORTBY 関数が通す。
/// 昇順は 数（日付）< 文字 < 論理値（FALSE < TRUE）< エラー < 空。エラーどうしは同じ。
/// 降順は逆で、空だけはどちらの向きでも最後。
/// 文字は sort_text_compare で比べる。
/// 根拠: Sort data in a range or table in Excel
/// （https://support.microsoft.com/en-us/excel/sort-data-in-a-range-or-table-in-excel）の昇順の表と
/// "Blank cells are always placed last, in both ascending and descending sorts"。
pub fn sort_compare(
  a : @core.Value,
  b : @core.Value,
  descending~ : Bool,
  case_sensitive~ : Bool,
) -> Int32 {
  match (a, b) {
    (Empty, Empty) => return 0
    (Empty, _) => return 1
    (_, Empty) => return -1
    _ => ()
  }
  let rank = (v : @core.Value) => {
    match v {
      Number(_) => 0
      Text(_) => 1
      Bool(_) => 2
      Error(_) | Empty => 3
    }
  }
  let c = match (a, b) {
    (Number(_), Number(_)) | (Bool(_), Bool(_)) => compare(a, b)
    (Text(x), Text(y)) => sort_text_compare(x, y, case_sensitive~)
    (Error(_), Error(_)) => 0
    _ => rank(a) - rank(b)
  }
  if descending {
    -c
  } else {
    c
  }
}

///|
/// 並べ替えの文字の比べ方。左から 1 字ずつ、Excel の並べ替えの文字の順で比べる。
/// - 順は 0〜9、空白と記号（文書の並び）、A〜Z、ほかの字（符号の位置の順）
/// - アポストロフィとハイフンは無視する。それだけが違えば、ハイフンの多い方が後（アポストロフィだけの違いは同じ）
/// - 大文字と小文字は区別しない。case_sensitive なら、ほかが同じときに同じ字の小文字を先にする（a A b B の順）
/// FIXME: 日本語はふりがな（共有文字列の rPh）を読まず、字の符号の位置の順に並べる。Excel の既定はふりがなの順
pub fn sort_text_compare(
  x : String,
  y : String,
  case_sensitive~ : Bool,
) -> Int32 {
  let xs = x.iter().filter(c => c != '\'' && c != '-').collect()
  let ys = y.iter().filter(c => c != '\'' && c != '-').collect()
  let n = @cmp.minimum(xs.length(), ys.length())
  for i in 0..<n {
    let c = sort_char_rank(xs[i]) - sort_char_rank(ys[i])
    if c != 0 {
      return c
    }
  }
  if xs.length() != ys.length() {
    return xs.length() - ys.length()
  }
  if case_sensitive {
    for i in 0..<n {
      let lx = is_lower(xs[i])
      let ly = is_lower(ys[i])
      if lx != ly {
        return if lx { -1 } else { 1 }
      }
    }
  }
  let hyphens = (s : String) => s.iter().filter(c => c == '-').count()
  hyphens(x) - hyphens(y)
}

///|
fn is_lower(c : Char) -> Bool {
  c >= 'a' && c <= 'z'
}

///|
/// Excel の並べ替えの文書の、文字の中の数と記号の順（数字の後、A の前）。
/// アポストロフィとハイフンは無視するので入れない。
let sort_symbols : String = " !\"#$%&()*,./:;?@[\\]^_`{|}~+<=>"

///|
/// 並べ替えでの字の位置。小文字は大文字と同じ位置にする。
fn sort_char_rank(c : Char) -> Int32 {
  if c >= '0' && c <= '9' {
    return c.to_int() - '0'.to_int()
  }
  if sort_symbols.find(c.to_string()) is Some(i) {
    return 10 + i
  }
  if c >= 'A' && c <= 'Z' {
    return 100 + c.to_int() - 'A'.to_int()
  }
  if c >= 'a' && c <= 'z' {
    return 100 + c.to_int() - 'a'.to_int()
  }
  200 + c.to_int()
}

///|
/// 鍵で並べた行の置換（@core.RowOrder）。鍵の値はセルの今の値（式は最後に計算した結果）。
/// 隠れた行は動かさず、見える行どうしを並べる（Excel の文書の "hidden rows are not moved when you sort rows"）。
/// 鍵が全部同じ行は元の順を保つ（安定）。
/// 安定は公式の文書に記述が無く、Excel 互換の Apiary の文書（https://docs.grid.is/apiary/explain/sort-cells/）に合わせた。
/// spec は呼ぶ側が SortSpec::check で確かめてあること。
pub fn sort_order(spec : @core.SortSpec, sheet : @core.Sheet) -> @core.RowOrder {
  let r = spec.range
  let visible : Array[Int32] = []
  for row = r.start.row; row <= r.end.row; row = row + 1 {
    if !sheet.row_hidden(row) {
      visible.push(row)
    }
  }
  let keys = spec.keys.map(k => {
    visible.map(row => {
      match sheet.get({ row, col: k.col, }) {
        Some(c) => c.value
        None => Empty
      }
    })
  })
  let idx = Array::makei(visible.length(), i => i)
  // 標準の sort は安定でないので、同じ鍵なら元の位置で比べる
  idx.sort_by((x, y) => {
    for j, k in spec.keys {
      let c = sort_compare(
        keys[j][x],
        keys[j][y],
        descending=k.descending,
        case_sensitive=spec.case_sensitive,
      )
      if c != 0 {
        return c
      }
    }
    x - y
  })
  let rows : Array[Int32] = []
  let mut next = 0
  for row = r.start.row; row <= r.end.row; row = row + 1 {
    if sheet.row_hidden(row) {
      rows.push(row)
    } else {
      rows.push(visible[idx[next]])
      next += 1
    }
  }
  { sheet: spec.sheet, range: r, rows, }
}

///|
/// 並べ替えで動いたセルの式の書き換え（@core.Workbook::apply_row_order に渡す）。
/// 相対の参照を行の差（drow）だけずらす。`$` の付いた行と、シート名の付いた参照（同じシートでも）はずらさない。
/// シートの端の外へ出た参照は #REF! にする。参照の変わらない式は元の綴りのまま、読めない式は None。
/// 根拠: 公式の文書に記述が無く、Excel 互換の Apiary の文書（https://docs.grid.is/apiary/explain/sort-cells/）の
/// "Bare relative references adjust to reflect the new row position"、"Sheet-prefixed references ... stay as-is" に合わせた。
/// FIXME: Excel の実機で確かめていない
pub fn sort_rewrite(
  read~ : (String) -> Expr? = read_or_none,
) -> @core.FormulaRewrite {
  fn(text : String, _home : String, drow : Int32, dcol : Int32) -> String? {
    guard read(text) is Some(e) else { return None }
    let out = e.shift_unqualified(drow, dcol)
    if out == e {
      Some(text)
    } else {
      Some(out.to_formula())
    }
  }
}

///|
/// シート名の無い参照だけを Expr::shift の決まりでずらす。
fn Expr::shift_unqualified(self : Expr, drow : Int32, dcol : Int32) -> Expr {
  let go = (e : Expr) => e.shift_unqualified(drow, dcol)
  match self {
    Cell(None, _) | Area(None, _) => self.shift(drow, dcol)
    Cell(Some(_), _) | Area(Some(_), _) => self
    Unary(op, x) => Unary(op, go(x))
    Percent(x) => Percent(go(x))
    Binary(op, l, r) => Binary(op, go(l), go(r))
    Call(name, args) => Call(name, args.map(go))
    Apply(f, args) => Apply(go(f), args.map(go))
    Paren(x) => Paren(go(x))
    Number(_)
    | Text(_)
    | Bool(_)
    | Error(_)
    | Name(_)
    | ArrayConst(_)
    | Missing => self
  }
}
