///|
/// 値を比べる 6 つの演算子。条件付き書式の cellIs、入力規則、オートフィルターの customFilter、表示の形式の節の条件が使う。
#derive(Eq, Debug)
pub(all) enum CmpOp {
  Eq
  Ne
  Gt
  Ge
  Lt
  Le
}

///|
/// 6 つの演算子の全部。
pub let cmp_ops : Array[CmpOp] = [Eq, Ne, Gt, Ge, Lt, Le]

///|
/// 比べた結果 c（compare の負、0、正）が、この演算子に当たるか。
pub fn CmpOp::holds(self : CmpOp, c : Int32) -> Bool {
  match self {
    Eq => c == 0
    Ne => c != 0
    Gt => c > 0
    Ge => c >= 0
    Lt => c < 0
    Le => c <= 0
  }
}

///|
/// xlsx と JSON での名前。cfRule と dataValidation の operator、customFilter の operator は同じ綴り。
pub fn CmpOp::name(self : CmpOp) -> String {
  match self {
    Eq => "equal"
    Ne => "notEqual"
    Gt => "greaterThan"
    Ge => "greaterThanOrEqual"
    Lt => "lessThan"
    Le => "lessThanOrEqual"
  }
}

///|
/// name の逆。知らない名前は None。
pub fn CmpOp::parse(name : StringView) -> CmpOp? {
  match name {
    "equal" => Some(Eq)
    "notEqual" => Some(Ne)
    "greaterThan" => Some(Gt)
    "greaterThanOrEqual" => Some(Ge)
    "lessThan" => Some(Lt)
    "lessThanOrEqual" => Some(Le)
    _ => None
  }
}
