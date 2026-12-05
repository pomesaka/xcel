///|
/// COUNTIF、SUMIF の条件。比較の演算子と、照らす値の組。
priv enum Criteria {
  /// 数値として比べる。数値のセルと、数値として読める文字列のセルに当たる
  Num(BinaryOp, Double)
  /// 文字列として比べる。= と <> はワイルドカード（* ? ~）を使え、大文字小文字を区別しない
  Str(BinaryOp, String)
  BoolC(BinaryOp, Bool)
  Err(BinaryOp, @core.ErrorValue)
  /// `=`。空のセルだけに当たる
  EmptyOnly
  /// `<>`。空でないセルに当たる
  NonEmpty
}

///|
/// 条件の値を読む。文字列なら先頭の比較の演算子を外し、残りを数値、真偽値、エラー値、文字列の順に読む。
/// 根拠: COUNTIF の文書「? は任意の 1 文字、* は任意の並び、? や * そのものは ~ を前に付ける。
/// 条件は大文字小文字を区別しない」（https://support.microsoft.com/en-us/office/countif-function-e0de10c6-f885-4e71-abb4-1f464816df34）。
/// 空のセルを条件に渡すと 0 として扱う。根拠: COUNTIFS の文書「criteria が空のセルへの参照なら、
/// 空のセルを 0 として扱う」（https://support.microsoft.com/en-us/office/countifs-function-dda3dc6e-f74e-4aee-88bc-aa8c2a866842）。
/// FIXME: `""`、`"="`、`"<>"` の違いと、数値の条件が数値に読める文字列のセルに当たることは、
/// 公式の文書に無く、Excel の実機でも確かめていない。
fn parse_criteria(c : @core.Value, today : Int32) -> Criteria {
  match c {
    Number(n) => Num(Eq, n)
    Bool(b) => BoolC(Eq, b)
    Error(e) => Err(Eq, e)
    Empty => Num(Eq, 0.0)
    Text(s) => {
      let (op, rest) = if s.has_prefix("<>") {
        (Ne, s[2:].to_owned())
      } else if s.has_prefix("<=") {
        (Le, s[2:].to_owned())
      } else if s.has_prefix(">=") {
        (Ge, s[2:].to_owned())
      } else if s.has_prefix("=") {
        (Eq, s[1:].to_owned())
      } else if s.has_prefix("<") {
        (Lt, s[1:].to_owned())
      } else if s.has_prefix(">") {
        (Gt, s[1:].to_owned())
      } else {
        (Eq, s)
      }
      if rest == "" && s != "" {
        return if op is Eq {
          EmptyOnly
        } else if op is Ne {
          NonEmpty
        } else {
          Str(op, "")
        }
      }
      match text_to_number(rest, today) {
        Some(n) => return Num(op, n)
        None => ()
      }
      match rest.to_upper() {
        "TRUE" => return BoolC(op, true)
        "FALSE" => return BoolC(op, false)
        _ => ()
      }
      match @core.ErrorValue::from_excel(rest.to_upper()) {
        Some(e) => Err(op, e)
        None => Str(op, rest)
      }
    }
  }
}

///|
fn holds(op : BinaryOp, cmp : Int32) -> Bool {
  match op {
    Eq => cmp == 0
    Ne => cmp != 0
    Lt => cmp < 0
    Le => cmp <= 0
    Gt => cmp > 0
    Ge => cmp >= 0
    _ => false
  }
}

///|
fn num_cmp(x : Double, y : Double) -> Int32 {
  compare(Number(x), Number(y))
}

///|
/// セルの値が条件に当たるか。<> は、型の違う値（空を含む）にも当たる。
fn Criteria::matches(self : Criteria, v : @core.Value, today : Int32) -> Bool {
  match self {
    EmptyOnly => v is Empty
    NonEmpty => !(v is Empty)
    Num(op, n) => {
      let x = match v {
        Number(x) => Some(x)
        Text(s) => text_to_number(s, today)
        _ => None
      }
      match x {
        Some(x) => holds(op, num_cmp(x, n))
        None => op is Ne
      }
    }
    Str(op, s) =>
      match (op, v) {
        (Eq, Empty) => s == ""
        (Eq, Text(t)) => wildcard_match(s, t)
        (Ne, Text(t)) => !wildcard_match(s, t)
        (Ne, Empty) => s != ""
        (Ne, _) => true
        (_, Text(t)) => holds(op, text_compare(t, s))
        _ => false
      }
    BoolC(op, b) =>
      match v {
        Bool(x) => holds(op, x.to_int() - b.to_int())
        _ => op is Ne
      }
    Err(op, e) =>
      match v {
        Error(x) => if op is Eq { x == e } else { op is Ne && x != e }
        _ => op is Ne
      }
  }
}

///|
/// ワイルドカードの照合。全体が一致するか。大文字小文字を区別しない。
fn wildcard_match(pattern : String, text : String) -> Bool {
  // ワイルドカードの無い条件が多いので、表を作らずに比べる
  if !pattern.contains_any(chars="*?~") {
    return text_compare(pattern, text) == 0
  }
  wildcard_matcher(pattern, text, prefix=false)(0)
}

///|
/// ワイルドカードで text の from 文字目（0 から）以降を探し、一致の始まる最初の位置を返す（SEARCH が使う）。
/// 大文字小文字を区別しない。
fn wildcard_search(pattern : String, text : String, from : Int32) -> Int32? {
  let at = wildcard_matcher(pattern, text, prefix=true)
  for j = from; j < text.length(); j = j + 1 {
    if at(j) {
      return Some(j)
    }
  }
  None
}

///|
/// text の位置 j から pattern が一致するかを返す関数。prefix が true なら、pattern を使い切った時点で
/// text が残っていても一致とする。一致の表は始まりの位置によらないので、同じ関数で位置を変えて何度も引ける。
fn wildcard_matcher(
  pattern : String,
  text : String,
  prefix~ : Bool,
) -> (Int32) -> Bool {
  let p = pattern.to_lower().to_array()
  let t = text.to_lower().to_array()
  // p の位置 i 以降が t の位置 j 以降に一致するか、を後ろから埋める
  let memo : Array[Array[Bool?]] = Array::makei(p.length() + 1, _ => {
    Array::make(t.length() + 1, None)
  })
  fn go(i : Int32, j : Int32) -> Bool {
    if memo[i][j] is Some(b) {
      return b
    }
    let r = if i == p.length() {
      prefix || j == t.length()
    } else {
      match p[i] {
        '*' => go(i + 1, j) || (j < t.length() && go(i, j + 1))
        '?' => j < t.length() && go(i + 1, j + 1)
        '~' if i + 1 < p.length() && p[i + 1] is ('*' | '?' | '~') =>
          j < t.length() && t[j] == p[i + 1] && go(i + 2, j + 1)
        c => j < t.length() && t[j] == c && go(i + 1, j + 1)
      }
    }
    memo[i][j] = Some(r)
    r
  }
  j => go(0, j)
}
