///|
/// 条件付き書式と入力規則の式を評価する口。計算済みの値（ブックのセルの value）を読む。
/// 再計算の後に使う。

///|
/// 式を読む。読めない式と、実装していない関数を使う式は Err にする（評価できたふりをしないため）。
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
  }
}

///|
/// origin のセルに書かれた式を、at のセルへずらして評価する。
fn Calc::eval_shifted(
  self : Calc,
  sheet : String,
  formula : String,
  origin : @core.CellRef,
  at : @core.CellRef,
) -> Result[@core.Value, String] {
  guard self.canonical(sheet) is Some(name) else {
    return Err("シートが無い: " + sheet)
  }
  match self.parse_cached(formula) {
    Err(e) => Err(e)
    Ok(e) => {
      let e = e.shift(at.row - origin.row, at.col - origin.col)
      Ok(
        @formula.eval_value(
          e,
          self.read_only().env({ sheet: name, at, }, (_, _) => ()),
        ),
      )
    }
  }
}

///|
/// sheet の条件付き書式の式を評価する口。
pub fn Calc::cf_evaluator(self : Calc, sheet : String) -> @core.CfEvaluator {
  { eval: (f, origin, at) => self.eval_shifted(sheet, f, origin, at), }
}

///|
/// sheet の入力規則の式を評価する口。expand は範囲を返す式（`Sheet2!$A$1:$A$9`、名前、OFFSET）を、
/// 範囲の値の並び（行の順、行の中は列の順）にする。列全体の範囲は、シートの使っている所で切る。
pub fn Calc::validation_evaluator(
  self : Calc,
  sheet : String,
) -> @core.ValidationEvaluator {
  {
    eval: (f, origin, at) => self.eval_shifted(sheet, f, origin, at),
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
