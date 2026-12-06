///|
/// オートフィルター。range の最初の行が見出しで、条件は 2 行目から最後の行に当てる。
/// 条件と隠れた行は別に持つ（Excel と同じ）。開いたときはファイルの行の隠れをそのまま使い、
/// 条件を当てたとき（Workbook::filter_hidden_rows の結果を Calc::set_auto_filter が当てる）だけ、隠れを作り直す。
/// 並べ替えの状態（sortState）はモデルに持たず、保存が元の文字のまま残す。
#derive(Eq, Debug)
pub(all) struct AutoFilter {
  range : Range
  /// 条件のある列。条件の無い列は持たない（ECMA-376 の filterColumn と同じ）。col の順に並べる
  columns : Array[FilterColumn]
}

///|
/// 列の条件。col は range の左の列から 0 で数えた位置（xlsx の colId）。
#derive(Eq, Debug)
pub(all) struct FilterColumn {
  col : Int32
  criterion : FilterCriterion
}

///|
/// 列の条件の種類。
#derive(Eq, Debug)
pub(all) enum FilterCriterion {
  /// 値の一覧から選ぶ（`<filters>`）。表示の文字が values のどれかと同じ行を見せる。blank なら空のセルの行も見せる
  Values(values~ : Array[String], blank~ : Bool)
  /// 比べる条件（`<customFilters>`）。conds は 1 か 2 個。all なら両方、でなければどちらかを満たす行を見せる
  Custom(all~ : Bool, conds~ : Array[FilterCond])
  /// 解釈しない条件（top10、dynamicFilter、colorFilter、iconFilter、dateGroupItem を含む filters）。
  /// 中身は `<filterColumn>` の子の XML で、保存がそのまま書き戻す。評価できないので、このフィルターには条件を当て直さない
  Kept(String)
}

///|
/// 比べる条件の 1 つ。value は xlsx の customFilter の val（文字）。
#derive(Eq, Debug)
pub(all) struct FilterCond {
  op : FilterOp
  value : String
}

///|
/// ECMA-376 の ST_FilterOperator。
#derive(Eq, Debug)
pub(all) enum FilterOp {
  Equal
  NotEqual
  GreaterThan
  GreaterThanOrEqual
  LessThan
  LessThanOrEqual
}

///|
/// xlsx と JSON での名前（ST_FilterOperator の綴り）。
pub fn FilterOp::name(self : FilterOp) -> String {
  match self {
    Equal => "equal"
    NotEqual => "notEqual"
    GreaterThan => "greaterThan"
    GreaterThanOrEqual => "greaterThanOrEqual"
    LessThan => "lessThan"
    LessThanOrEqual => "lessThanOrEqual"
  }
}

///|
pub fn FilterOp::parse(name : String) -> FilterOp? {
  match name {
    "equal" => Some(Equal)
    "notEqual" => Some(NotEqual)
    "greaterThan" => Some(GreaterThan)
    "greaterThanOrEqual" => Some(GreaterThanOrEqual)
    "lessThan" => Some(LessThan)
    "lessThanOrEqual" => Some(LessThanOrEqual)
    _ => None
  }
}

///|
/// 解釈しない条件の列を持つか。持てば条件を当て直せない。
pub fn AutoFilter::has_kept(self : AutoFilter) -> Bool {
  self.columns.iter().any(c => c.criterion is Kept(_))
}

///|
/// 条件を当てる行（見出しの次の行から最後の行）。見出しだけの範囲なら None。
pub fn AutoFilter::body_rows(self : AutoFilter) -> (Int32, Int32)? {
  if self.range.start.row >= self.range.end.row {
    None
  } else {
    Some((self.range.start.row + 1, self.range.end.row))
  }
}

///|
/// セルが条件を満たすか。value はセルの値、text はセルの表示の文字。
/// Kept は評価できないので true（呼ぶ側が先に has_kept で断る）。
///
/// 決めたこと（Microsoft の一次資料に無く、未検証。PM と決めた推す答え）:
/// - Values は表示の文字と、大文字と小文字を区別せずに比べる
/// - Custom は、セルが数で値が数として読めれば数で比べる。ほかは表示の文字と比べる。equal と notEqual は大文字と小文字を
///   区別せず、`*` `?` を当てはめの記号として扱う（`~` で逃がす）。大小は、文字のセルと数として読めない値だけを辞書順で比べる
///   （数のセルと数として読めない値、文字のセルと数の値、空のセルは偽）。文字のセルと数の値の equal は偽、notEqual は真
pub fn FilterCriterion::matches(
  self : FilterCriterion,
  value : Value,
  text : String,
) -> Bool {
  match self {
    Values(values~, blank~) =>
      if is_blank(value) {
        blank
      } else {
        let t = text.to_lower()
        values.iter().any(v => v.to_lower() == t)
      }
    Custom(all~, conds~) =>
      if all {
        conds.iter().all(c => c.matches(value, text))
      } else {
        conds.iter().any(c => c.matches(value, text))
      }
    Kept(_) => true
  }
}

///|
fn is_blank(value : Value) -> Bool {
  value is (Empty | Text(""))
}

///|
fn FilterCond::matches(self : FilterCond, value : Value, text : String) -> Bool {
  let number = @string.parse_double(self.value) catch { _ => 0.0 / 0.0 }
  let numeric = !number.is_nan()
  match (self.op, value) {
    (_, Number(x)) if numeric => compare_op(self.op, x.compare(number))
    // 文字のセルと数の値は型が違う
    (Equal | NotEqual, Text(_)) if numeric && !is_blank(value) =>
      self.op is NotEqual
    (Equal, _) => wildcard_match(self.value, text)
    (NotEqual, _) => !wildcard_match(self.value, text)
    (op, Text(_)) if !numeric && !is_blank(value) =>
      compare_op(op, text.to_lower().lexical_compare(self.value.to_lower()))
    // 大小: 数のセルと数でない値、文字のセルと数の値、空のセル、真偽値とエラー値
    _ => false
  }
}

///|
fn compare_op(op : FilterOp, c : Int32) -> Bool {
  match op {
    Equal => c == 0
    NotEqual => c != 0
    GreaterThan => c > 0
    GreaterThanOrEqual => c >= 0
    LessThan => c < 0
    LessThanOrEqual => c <= 0
  }
}

///|
/// pattern（`*` は 0 文字以上、`?` は 1 文字、`~` の次の文字はそのまま）が text 全体に当てはまるか。大文字と小文字を区別しない。
/// 末尾の `~`（逃がす文字が無い）は捨てる。
fn wildcard_match(pattern : String, text : String) -> Bool {
  // (文字, 記号か)
  let p : Array[(Char, Bool)] = []
  let mut escaped = false
  for ch in pattern.to_lower() {
    if escaped {
      p.push((ch, false))
      escaped = false
    } else if ch == '~' {
      escaped = true
    } else {
      p.push((ch, ch == '*' || ch == '?'))
    }
  }
  let t = text.to_lower().iter().collect()
  // 最後に通った * の位置と、そのとき見ていた text の位置から戻ってやり直す
  let mut i = 0
  let mut j = 0
  let mut star = -1
  let mut mark = 0
  while j < t.length() {
    if i < p.length() && p[i] == ('?', true) {
      i += 1
      j += 1
    } else if i < p.length() && p[i] == ('*', true) {
      star = i
      mark = j
      i += 1
    } else if i < p.length() && !p[i].1 && p[i].0 == t[j] {
      i += 1
      j += 1
    } else if star >= 0 {
      i = star + 1
      mark += 1
      j = mark
    } else {
      return false
    }
  }
  while i < p.length() && p[i] == ('*', true) {
    i += 1
  }
  i == p.length()
}

///|
/// フィルターの条件を当てたときの、見出しの次の行から最後の行までの隠れ（行, 隠すか）。全部の列の条件を満たす行を見せる。
/// シートの行の隠れは変えない（Calc::set_auto_filter が当てる）。Kept の列は評価しないので、呼ぶ側が先に断る。
pub fn Workbook::filter_hidden_rows(
  self : Workbook,
  sheet : Sheet,
  filter : AutoFilter,
) -> Array[(Int32, Bool)] {
  guard filter.body_rows() is Some((first, last)) else { return [] }
  let out = []
  for row = first; row <= last; row = row + 1 {
    let shown = filter.columns
      .iter()
      .all(c => {
        let at = { row, col: filter.range.start.col + c.col, }
        let value = match sheet.get(at) {
          Some(cell) => cell.value
          None => Empty
        }
        let text = match self.display(sheet, at) {
          Ok(d) => d.text
          // 表示の形式が読めなければ、標準の形式の文字で比べる
          Err(_) =>
            match NumFmt::parse("General") {
              Ok(nf) => nf.format(value).text
              Err(_) => ""
            }
        }
        c.criterion.matches(value, text)
      })
    out.push((row, !shown))
  }
  out
}

///|
/// 行か列の編集の後のオートフィルター。範囲が全部消えれば None。消えた列の条件は消える。
pub fn AutoFilter::after_edit(
  self : AutoFilter,
  edit : LineEdit,
) -> AutoFilter? {
  guard edit.range(self.range) is Some(range) else { return None }
  let columns = self.columns.filter_map(c => {
    filter_col_after(self.range, range, [edit], c.col).map(col => { ..c, col, })
  })
  Some({ range, columns, })
}

///|
/// 列の編集の後の、オートフィルターの列の位置。old は編集の前の範囲、new は後の範囲、col は old の左から数えた位置。
/// 列が消えれば None。モデル（AutoFilter::after_edit）と xlsx の書き戻し（filterColumn の colId）が同じ決まりで数え直すため、ここだけで決める。
/// 帯の列の編集は、範囲が全部帯の中のときだけ列を動かす（帯の外か一部だけ掛かる範囲は LineEdit::range が動かさない）。
pub fn filter_col_after(
  old : Range,
  new : Range,
  edits : ArrayView[LineEdit],
  col : Int32,
) -> Int32? {
  let mut r = old
  let mut c = old.start.col + col
  for e in edits {
    if e.axis() is Cols && e.cover(r) is Inside {
      match e.index(c) {
        Some(x) => c = x
        None => return None
      }
    }
    match e.range(r) {
      Some(x) => r = x
      None => return None
    }
  }
  Some(c - new.start.col)
}
