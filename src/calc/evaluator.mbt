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
/// 式と origin の組ごとに、行だけ、列だけで決まる部分木の値を控える（@formula.ShiftMemo）。控えは返す関数が持つので、
/// 返す関数は値の変わらない間（1 回の読む問い、塊 1 つの描画）だけ使い、書き込みの後は作り直す。
/// input を渡すと、sheet のそのセルが打った値を持つとして評価する（with_input）。
fn Calc::shifted_evaluator(
  self : Calc,
  sheet : String,
  input? : TypedInput,
) -> (String, @core.CellRef, @core.CellRef) -> Result[@core.Value, String] {
  guard self.canonical(sheet) is Some(name) else {
    return (_, _, _) => Err("シートが無い: " + sheet)
  }
  let base = self.with_input(
    self
    .read_only()
    .env({ sheet: name, at: { row: 0, col: 0, }, }, (_, _) => ()),
    name,
    input,
  )
  // 規則の式は、同じ文字列の物のまま、セルごとに規則の数だけ繰り返して来る。式と origin の組を、綴りの表を
  // 引かずに物の同じさで探す（規則の数は少ない）
  let seen : Array[
    (String, @core.CellRef, Result[(@formula.Expr, @formula.ShiftMemo), String]),
  ] = []
  (formula, origin, at) => {
    let found = seen.search_by(x => {
      physical_equal(x.0, formula) && x.1 == origin
    })
    let parsed = match found {
      Some(i) => seen[i].2
      None => {
        let r = self
          .parse_cached(formula)
          .map(e => (e, @formula.ShiftMemo::new(e)))
        seen.push((formula, origin, r))
        r
      }
    }
    match parsed {
      Err(e) => Err(e)
      Ok((e, memo)) =>
        Ok(
          @formula.eval_value(
            e,
            { ..base, cell: at, },
            shift=(at.row - origin.row, at.col - origin.col),
            memo~,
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
/// input を渡すと、sheet のそのセルが打った値を持つとして評価する（with_input）。書く前に、打った値が
/// 規則に合うかを確かめるため（ユーザー設定の規則の式は、ふつう規則を掛けたセル自身を読む）。
pub fn Calc::validation_evaluator(
  self : Calc,
  sheet : String,
  input? : TypedInput,
) -> @core.ValidationEvaluator {
  {
    eval: self.shifted_evaluator(sheet, input?),
    expand: (f, origin) => self.expand(sheet, f, origin, input?),
  }
}

///|
/// セルに打ったもの。書く前に、打った値で入力規則の式を評価するのに使う（@view.parse_input が読んだ値と形式）。
#derive(Eq, Debug)
pub(all) struct TypedInput {
  at : @core.CellRef
  value : @core.Value
  /// 打った形が表す表示の形式。書けばセルの形式が標準のときだけ当たる
  num_fmt : @core.NumFmtSpec?
}

///|
/// 評価の口 env の、sheet（ブックの綴り）のセル input.at を、書いた後の値と表示の形式に差し替える。
/// ブックのモデルは書き換えない。差し替えるのは、そのセルを読むところだけで、そのセルを読む式（下流）の値は今のまま読む。
/// 形式は、書き込みと同じく、セルの形式が標準のときだけ打った形の形式にする（`CELL("format")` が日付と見るため）。
/// FIXME: Excel が入力規則の式を評価するときに、下流の式を打った値で計算し直すかと、打った形の形式を当てた後で
/// 評価するかは確かめていない。
fn Calc::with_input(
  self : Calc,
  env : @formula.Env,
  sheet : String,
  input : TypedInput?,
) -> @formula.Env {
  guard input is Some({ at, value, num_fmt, }) else { return env }
  let here = (s : String) => self.canonical(s) == Some(sheet)
  let typed_format = match num_fmt {
    Some(spec) if self.num_fmt_id_at(sheet, at) == 0 =>
      self.book.styles.num_fmt_spec_code(spec).map(@core.NumFmt::parse)
    _ => None
  }
  {
    ..env,
    get_cell: (s, c) => {
      if c == at && here(s) {
        value
      } else {
        (env.get_cell)(s, c)
      }
    },
    number_format: (s, c) => {
      match typed_format {
        Some(f) if c == at && here(s) => f
        _ => (env.number_format)(s, c)
      }
    },
    sheet_extent: s => {
      let ext = (env.sheet_extent)(s)
      match ext {
        Some(e) if here(s) =>
          Some({
            rows: @cmp.maximum(e.rows, at.row + 1),
            cols: @cmp.maximum(e.cols, at.col + 1),
          })
        _ => ext
      }
    },
  }
}

///|
fn Calc::expand(
  self : Calc,
  sheet : String,
  formula : String,
  origin : @core.CellRef,
  input? : TypedInput,
) -> Result[Array[@core.Value], String] {
  guard self.canonical(sheet) is Some(name) else {
    return Err("シートが無い: " + sheet)
  }
  let e = match self.parse_cached(formula) {
    Ok(e) => e
    Err(e) => return Err(e)
  }
  let env = self.with_input(
    self.read_only().env({ sheet: name, at: origin, }, (_, _) => ()),
    name,
    input,
  )
  match @formula.evaluate(e, env) {
    Scalar(v) => Ok([v])
    Lambda(_) | Refs(_, _) | Ref3d(_, _) as v => Ok([Error(v.unvalued_error())])
    Arr(rows) => Ok(rows.iter().flat_map(r => r.iter()).collect())
    Ref(s, r) => {
      let ext = (env.sheet_extent)(s).unwrap_or({ rows: 0, cols: 0, })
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

///|
/// sheet のセル at が HYPERLINK の式なら、その行き先（@formula.hyperlink_target）。計算済みの値を読む。
/// 式の無いセル、シートの無いセルは None。
pub fn Calc::hyperlink_target(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
) -> String? {
  guard self.canonical(sheet) is Some(name) &&
    self.formula_expr(name, at) is Some(e) else {
    return None
  }
  @formula.hyperlink_target(
    e,
    self.read_only().env({ sheet: name, at, }, (_, _) => ()),
  )
}
