///|
/// 入力規則の評価。条件付き書式と同じく、式の評価は呼ぶ側から関数で受け取る。

///|
/// 入力規則の式を評価する関数。
/// - eval: 式を 1 つの値にする。引数と相対参照の読み方は CfEvaluator::eval と同じ
///   （式、基準のセル、評価するセル）
/// - expand: 選択肢の式（`Sheet2!$A$1:$A$9`、名前、OFFSET などの範囲を返す式）を、
///   範囲の値の並び（行の順、行の中は列の順）にする。引数は（式、基準のセル）
///
/// 評価できないときは Err に理由を入れる。Excel のエラー値は Ok(Error(_)) で返す。
pub(all) struct ValidationEvaluator {
  eval : (String, CellRef, CellRef) -> Result[Value, String]
  expand : (String, CellRef) -> Result[Array[Value], String]
}

///|
/// 規則の式の基準のセル。sqref の最初の範囲の左上とする（条件付き書式と同じ。Excel では未検証）。
pub fn DataValidation::origin(self : DataValidation) -> CellRef {
  self.ranges[0].start
}

///|
/// セルに掛かる入力規則。Excel は 1 つのセルに 1 つの規則しか許さないので、最初に見つかったもの。
pub fn Sheet::validation_at(self : Sheet, at : CellRef) -> DataValidation? {
  for v in self.validations {
    if v.ranges.iter().any(fn(r) { r.contains(at) }) {
      return Some(v)
    }
  }
  None
}

///|
/// `"A,B,C"` の形の選択肢の並びを読む。引用符で囲まれていなければ None（範囲を指す式）。
/// 引用符の中の `""` は `"` 1 つ。区切りの前後の空白は削らない（Excel の振る舞いは未検証）。
pub fn parse_list_literal(formula : String) -> Array[String]? {
  let cs = formula.to_array()
  let n = cs.length()
  if n < 2 || cs[0] != '"' || cs[n - 1] != '"' {
    return None
  }
  let items = []
  let buf = StringBuilder()
  let mut i = 1
  while i < n - 1 {
    let c = cs[i]
    if c == '"' && i + 1 < n - 1 && cs[i + 1] == '"' {
      buf.write_char('"')
      i = i + 2
    } else if c == ',' {
      items.push(buf.to_string())
      buf.reset()
      i = i + 1
    } else {
      buf.write_char(c)
      i = i + 1
    }
  }
  items.push(buf.to_string())
  Some(items)
}

///|
/// 選択肢の規則なら、選択肢の値の並び。選択肢の規則でなければ None。
/// 範囲を指す式は ev.expand で展開する。範囲の中の空のセルは選択肢に入れない（Excel の
/// ドロップダウンは空の行も出すが、選べる値としては意味が無いため。Excel の振る舞いとの差は未検証）。
pub fn DataValidation::choices(
  self : DataValidation,
  ev : ValidationEvaluator,
) -> Result[Array[Value], String]? {
  guard self.kind is List(f) else { return None }
  match parse_list_literal(f) {
    Some(items) => Some(Ok(items.map(fn(s) { Value::Text(s) })))
    None =>
      Some(
        match (ev.expand)(f, self.origin()) {
          Ok(vs) => Ok(vs.filter(fn(v) { !(v is Empty) }))
          Err(e) => Err(e)
        },
      )
  }
}

///|
/// 選択肢と値が同じか。数と文字は、文字にして大文字小文字を区別せずに比べる
/// （選択肢 "1" に数の 1 が合う）。
fn same_choice(a : Value, b : Value) -> Bool {
  match compare_values(a, b) {
    Some(c) => c == 0
    None => value_text(a).to_lower() == value_text(b).to_lower()
  }
}

///|
fn value_text(v : Value) -> String {
  match v {
    Empty => ""
    Number(x) => general_number(x)
    Text(s) => s
    Bool(b) => if b { "TRUE" } else { "FALSE" }
    Error(e) => e.to_excel()
  }
}

///|
/// 値が入力規則に合うか。評価できなければ Err。
/// 空の値は allow_blank のとおりにする（allow_blank が偽のとき Excel が空を断るかは未検証）。
pub fn DataValidation::accepts(
  self : DataValidation,
  value : Value,
  at : CellRef,
  ev : ValidationEvaluator,
) -> Result[Bool, String] {
  if value is Empty {
    return Ok(self.allow_blank)
  }
  let origin = self.origin()
  let eval = fn(f : String) { (ev.eval)(f, origin, at) }
  let number_rule = fn(cmp : Comparison, whole : Bool) -> Result[Bool, String] {
    match value {
      Number(x) =>
        if whole && x != x.floor() {
          Ok(false)
        } else {
          eval_comparison(cmp, value, eval)
        }
      _ => Ok(false)
    }
  }
  match self.kind {
    AnyValue => Ok(true)
    List(_) =>
      match self.choices(ev) {
        Some(Ok(cs)) => Ok(cs.iter().any(fn(c) { same_choice(c, value) }))
        Some(Err(e)) => Err(e)
        None => Ok(false)
      }
    Whole(cmp) => number_rule(cmp, true)
    Decimal(cmp) | Date(cmp) | Time(cmp) => number_rule(cmp, false)
    TextLength(cmp) => {
      let len = value_text(value).length().to_double()
      eval_comparison(cmp, Number(len), eval)
    }
    Custom(f) =>
      match eval(f) {
        Ok(v) => Ok(is_truthy(v))
        Err(e) => Err(e)
      }
  }
}
