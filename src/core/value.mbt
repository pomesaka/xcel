///|
/// Excel のエラー値。セルの値として持ち、式の評価でも伝わる。
#derive(Eq, Debug)
pub(all) enum ErrorValue {
  Null
  Div0
  Value
  Ref
  Name
  Num
  NA
  /// こぼれる式の範囲が、値か式のセルで塞がれている
  Spill
  /// 配列を返す関数の結果が空（FILTER で 1 行も残らないなど）
  Calc
}

///|
/// Excel が表示する綴り（`#DIV/0!` など）。xlsx の `t="e"` のセルもこの綴りで書かれる。
pub fn ErrorValue::to_excel(self : ErrorValue) -> String {
  match self {
    Null => "#NULL!"
    Div0 => "#DIV/0!"
    Value => "#VALUE!"
    Ref => "#REF!"
    Name => "#NAME?"
    Num => "#NUM!"
    NA => "#N/A"
    Spill => "#SPILL!"
    Calc => "#CALC!"
  }
}

///|
/// `to_excel` の逆。知らない綴りは None。
pub fn ErrorValue::from_excel(s : StringView) -> ErrorValue? {
  match s {
    "#NULL!" => Some(Null)
    "#DIV/0!" => Some(Div0)
    "#VALUE!" => Some(Value)
    "#REF!" => Some(Ref)
    "#NAME?" => Some(Name)
    "#NUM!" => Some(Num)
    "#N/A" => Some(NA)
    "#SPILL!" => Some(Spill)
    "#CALC!" => Some(Calc)
    _ => None
  }
}

///|
/// セルの値。日付は Number（1900 年基準のシリアル値）で持ち、日付かどうかは表示の形式が決める。
#derive(Eq, Debug)
pub(all) enum Value {
  Empty
  Number(Double)
  Text(String)
  Bool(Bool)
  Error(ErrorValue)
}
