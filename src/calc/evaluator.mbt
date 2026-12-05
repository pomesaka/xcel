///|
/// 条件付き書式と入力規則の式を評価する口。計算済みの値（ブックのセルの value）を読む。
/// 再計算の後に使う。

///|
/// 式を読む。読めない式と、実装していない関数を使う式は Err にする（評価できたふりをしないため）。
/// FIXME: 名前の管理に置いた LAMBDA を呼ぶ式も、実装していない関数を使う式として Err にしている
/// （式の綴りだけで控えるので、シートで引く定義された名前を見ていない）。
fn Calc::parse_cached(
  self : Calc,
  formula : String,
) -> Result[@formula.Expr, String] {
  if self.parsed.get(formula) is Some(r) {
    return r
  }
  let r : Result[@formula.Expr, String] = try {
    let e = @formula.parse(formula)
    let missing = e.unimplemented_functions()
    if missing.length() > 0 {
      Err("実装していない関数: " + missing.join(", "))
    } else {
      Ok(e)
    }
  } catch {
    @formula.ParseError(pos~, message~) =>
      Err("式を読めない（\{pos}）: \{message}")
  }
  self.parsed[formula] = r
  r
}

///|
/// 何も計算し直さない、読むだけの計算の状態。
fn Calc::read_only(self : Calc) -> Pass {
  {
    calc: self,
    dirty: @hashset.HashSet([]),
    marks: Map([]),
    stack: [],
    circular: @hashset.HashSet([]),
    changed: [],
    resized: @hashset.HashSet([]),
  }
}

///|
/// sheet のセルで式を評価する関数を作る。返す関数は、origin のセルに書かれた式を at のセルへずらして評価する。
/// 範囲のセルの数だけ呼ばれるので、読むだけの計算の状態と評価の口は 1 度だけ作り、式は木を作り直さずにずらす。
fn Calc::shifted_evaluator(
  self : Calc,
  sheet : String,
) -> (String, @core.CellRef, @core.CellRef) -> Result[@core.Value, String] {
  guard self.canonical(sheet) is Some(name) else {
    return (_, _, _) => Err("シートが無い: " + sheet)
  }
  let base = self
    .read_only()
    .env({ sheet: name, at: { row: 0, col: 0, }, }, (_, _) => ())
  // 同じ規則の式は同じ文字列のまま続けて来るので、直前の式は綴りを引き直さずに使う
  let mut last : (String, Result[@formula.Expr, String])? = None
  (formula, origin, at) => {
    let parsed = match last {
      Some((f, r)) if physical_equal(f, formula) => r
      _ => {
        let r = self.parse_cached(formula)
        last = Some((formula, r))
        r
      }
    }
    match parsed {
      Err(e) => Err(e)
      Ok(e) =>
        Ok(
          @formula.eval_value(
            e,
            { ..base, cell: at, },
            shift=(at.row - origin.row, at.col - origin.col),
          ),
        )
    }
  }
}

///|
/// sheet の条件付き書式の式を評価する口。
pub fn Calc::cf_evaluator(self : Calc, sheet : String) -> @core.CfEvaluator {
  { eval: self.shifted_evaluator(sheet), }
}

///|
/// sheet の入力規則の式を評価する口。expand は範囲を返す式（`Sheet2!$A$1:$A$9`、名前、OFFSET）を、
/// 範囲の値の並び（行の順、行の中は列の順）にする。列全体の範囲は、シートの使っている所で切る。
pub fn Calc::validation_evaluator(
  self : Calc,
  sheet : String,
) -> @core.ValidationEvaluator {
  {
    eval: self.shifted_evaluator(sheet),
    expand: (f, origin) => self.expand(sheet, f, origin),
  }
}

///|
fn Calc::expand(
  self : Calc,
  sheet : String,
  formula : String,
  origin : @core.CellRef,
) -> Result[Array[@core.Value], String] {
  guard self.canonical(sheet) is Some(name) else {
    return Err("シートが無い: " + sheet)
  }
  let e = match self.parse_cached(formula) {
    Ok(e) => e
    Err(e) => return Err(e)
  }
  let env = self.read_only().env({ sheet: name, at: origin, }, (_, _) => ())
  match @formula.evaluate(e, env) {
    Scalar(v) => Ok([v])
    Lambda(_) => Ok([Error(Calc)])
    Arr(rows) => Ok(rows.iter().flat_map(r => r.iter()).collect())
    Ref(s, r) => {
      let ext = self.extent(s).unwrap_or({ rows: 0, cols: 0, })
      let last_row = @cmp.minimum(r.end.row, ext.rows - 1)
      let last_col = @cmp.minimum(r.end.col, ext.cols - 1)
      let out = []
      for i = r.start.row; i <= last_row; i = i + 1 {
        for j = r.start.col; j <= last_col; j = j + 1 {
          out.push((env.get_cell)(s, { row: i, col: j, }))
        }
      }
      Ok(out)
    }
  }
}
