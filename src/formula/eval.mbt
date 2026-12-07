///|
/// シートが値を持ちうる行と列の数（A1 からの大きさ）。列全体の参照（`A:A`）を読むとき、
/// この外のセルは空として扱い、読まない。
#derive(Eq, Debug)
pub(all) struct Extent {
  rows : Int32
  cols : Int32
}

///|
/// 評価に要るものを、呼ぶ側から受け取る口。src/ の外（ブックのモデル、サーバー）が作って渡す。
/// 循環参照の検出は呼ぶ側が持つ（get_cell が式のセルを評価するときに見張る）。
pub(all) struct Env {
  /// 式のあるシートの名前。シートを書かない参照はここを指す
  sheet : String
  /// 式のあるセル。ROW() と暗黙の交差に使う
  cell : @core.CellRef
  /// 今日の日付の、1900 年基準のシリアル値。TODAY() は date_system の基準にして返す
  today : Int32
  /// 今の日付と時刻の、1900 年基準のシリアル値（小数部が時刻）。NOW() が返す。整数部は today と同じ日にする
  now : Double
  /// ブックの日付のシリアル値の基準（Workbook::date_system の写し）。日付の関数は、セルの値と返す値をこの基準で扱う
  date_system : @core.DateSystem
  /// シートと位置からセルの値を引く。空のセルは Empty
  get_cell : (String, @core.CellRef) -> @core.Value
  /// シートの大きさ。None はそのシートが無いことを表し、参照は #REF! になる
  sheet_extent : (String) -> Extent?
  /// セルの表示の形式。CELL("format") に使う。読めない形式は Err（core の StyleTable::num_fmt_of と同じ）
  number_format : (String, @core.CellRef) -> Result[
    @core.NumFmt,
    @core.NumFmtError,
  ]
  /// 定義された名前の式。知らない名前は None で、#NAME? になる。名前は式に書かれた綴りのまま渡すので、
  /// 引く側が大文字小文字を区別せずに引く（Excel の名前は大文字小文字を区別しない）。
  /// シートに限った名前と、ブック全体の名前のどちらを返すかも、引く側が sheet を見て決める。sheet は、
  /// `Sheet1!名前` と書かれたときはそのシート名（書かれた綴りのまま）、名前だけのときは None で式のシート
  defined_name : (String?, String) -> Expr?
  /// 式の `[n]` が指す外部のブック（core の Workbook::external）。無ければ None で、参照は #REF! になる
  external : (Int32) -> @core.ExternalBook?
  /// 評価で作った参照の範囲（OFFSET の結果と、片側が関数か名前の `:`）を知らせる。シート名は書かれた綴りのまま。
  /// 再計算は、これを次の評価までの依存として覚える（Expr::has_dynamic_refs）。使わないなら何もしない関数を渡す
  dynamic_ref : (String, @core.Range) -> Unit
  /// こぼれた範囲の参照（`A1#`）の範囲。セルがこぼれる式の持ち主でないか、範囲を塞がれて #SPILL! なら None。
  /// シート名は書かれた綴りのまま。持ち主がまだ計算されていなければ、先に計算してから返す
  spill_range : (String, @core.CellRef) -> @core.Range?
  /// 行の見え方（xlsx の `<row hidden="1">` と、シートと表のオートフィルターの範囲）。行は 0 から数える。シート名は
  /// 書かれた綴りのまま。SUBTOTAL と AGGREGATE が、隠れた行を除くのに使う
  row_visibility : (String, Int32) -> RowVisibility
  /// セルの式。式の無いセル（こぼした値のセルも）は None。シート名は書かれた綴りのまま。
  /// SUBTOTAL と AGGREGATE が、範囲の中の SUBTOTAL と AGGREGATE の式のセルを除くのに使う
  cell_formula : (String, @core.CellRef) -> Expr?
  /// セルの読み（ふりがな、core の Cell::phonetic）。読みの無いセルは None。シート名は書かれた綴りのまま。PHONETIC が使う
  cell_phonetic : (String, @core.CellRef) -> String?
  /// ブックのシートの名前（ブックの並びの順）。SHEET と SHEETS が、シートの番号と数に使う
  sheet_names : () -> Array[String]
  /// 構造化参照の表。名前があれば名前で（大文字小文字を区別しない）、None なら式のシート（sheet）の、
  /// 渡したセル（評価しているセル。ずらして評価する式ではずらした先）を含む表を引く。無ければ None で、
  /// 構造化参照は #REF! になる
  table : (String?, @core.CellRef) -> @core.SheetTable?
  /// 完全一致の検索（VLOOKUP と HLOOKUP）が探す 1 列か 1 行の索引を控える口。シート名は書かれた綴りのまま、範囲は
  /// 探す列か行。控えがあれば返し、無ければ渡した関数で作って控える。控えた範囲のセルの値が変わったら捨てるのは、
  /// 控える側の決まり。None なら控えず、検索のたびに並びをなめる。get_cell を差し替えた Env は、控えが差し替える前の
  /// 値で作られているので None にする
  column_index : ((String, @core.Range, () -> ColumnIndex) -> ColumnIndex)?
}

///|
/// 行の見え方。xlsx では手で隠した行もフィルターで隠れた行も `hidden="1"` で書かれるので、シートのオートフィルターか
/// 表（ListObject）の、条件のあるオートフィルターの範囲（見出しの行を除く）の中で隠れた行をフィルターで隠れた行とみなす
/// （core の Sheet::filtered_row）。
/// FIXME: 条件のあるオートフィルターの範囲の中で手で隠した行も Filtered になる。
#derive(Eq, Debug)
pub(all) enum RowVisibility {
  Shown
  /// 手で隠した行
  Hidden
  /// フィルターで隠れた行
  Filtered
}

///|
/// 評価の途中の値。参照はセルを読まずに範囲のまま持ち、OFFSET や INDEX が参照を返せるようにする。
#derive(Eq, Debug)
pub(all) enum Val {
  Scalar(@core.Value)
  Ref(String, @core.Range)
  /// 範囲の和（`(A1:B2,C3)`）。範囲は 2 つ以上で、書いた順に持ち、どれも同じシートにある。
  /// 受けるのは AREAS、INDEX の参照の形、集計の関数（each_item で範囲を順に読む）だけで、ほかは #VALUE!。
  /// 根拠: INDEX の文書「和の範囲はどれも 1 つのシートになければならず、違えば #VALUE!」
  /// （https://support.microsoft.com/en-us/office/index-function-a5dcf0dd-996d-40a4-a822-b56b061328bd）。
  /// FIXME: INDEX のほかの関数でも、シートの違う和が #VALUE! になるかは確かめていない
  Refs(String, Array[@core.Range])
  /// 3D 参照の値。シートはブックの並びの順で 1 枚以上、どのシートでも同じ範囲を指す。
  /// 受けるのは 3D 参照を受ける関数（FnSpec の accepts_3d）と SHEETS だけで、ほかは #VALUE!
  Ref3d(Array[String], @core.Range)
  /// 配列の定数か、配列の演算の結果。行の並びで、どの行も同じ長さ
  Arr(Array[Array[@core.Value]])
  /// LAMBDA が作った関数の値。評価の途中にだけあり、セルの値にはならない（セルに入れば #CALC!）
  Lambda(Closure)
}

///|
/// 値の形にならない Val（関数の値と範囲の和）を、セルの値か演算の項として使ったときのエラー。
/// 関数の値（呼ばない LAMBDA）は #CALC!、範囲の和は #VALUE!。呼ぶ側は Lambda と Refs の腕でだけ呼ぶ。
/// FIXME: 範囲の和を 1 つの値として使ったとき（セルの `=(A1,B1)`、`(A1,B1)+1`）の Excel の値を確かめていない
pub fn Val::unvalued_error(self : Val) -> @core.ErrorValue {
  match self {
    Lambda(_) => Calc
    _ => Value
  }
}

///|
/// 1 つの値として読めば 2 つ以上の値を持つか（複数のセルの範囲、2 つ以上の要素の配列）。持ち上げ（scalar）で使う。
/// 範囲の和と 3D 参照は入れない（1 つの値として読めば今までどおりエラーにする）。
fn Val::has_many_values(self : Val) -> Bool {
  match self {
    Ref(_, r) => r.start != r.end
    Arr(rows) =>
      rows.length() > 1 || (rows.length() == 1 && rows[0].length() > 1)
    Scalar(_) | Refs(_, _) | Ref3d(_, _) | Lambda(_) => false
  }
}

///|
/// 関数の値。params は引数、locals は作ったときに見えていた LET と LAMBDA の束縛。
/// drow と dcol は、作ったときの式のずらし方（本体の相対参照を同じにずらす）。
#derive(Eq, Debug)
pub(all) struct Closure {
  params : Array[Param]
  body : Expr
  locals : Array[(String, Binding)]
  drow : Int32
  dcol : Int32
}

///|
/// LAMBDA の引数。name は小文字。optional は `[y]` と書いた省ける引数で、呼ぶときに書かなくてよい。
#derive(Eq, Debug)
pub(all) struct Param {
  name : String
  optional : Bool
}

///|
/// LET と LAMBDA が名前に束縛したもの。Omitted は、LAMBDA を呼ぶときに省いた引数（`f(1,)` の 2 つ目と、
/// 書かなかった省ける引数）。ISOMITTED だけが Omitted を見分け、ほかの使い方では空の値になる。
#derive(Eq, Debug)
pub(all) enum Binding {
  Bound(Val)
  Omitted
}

///|
/// 評価の中で投げる。どちらも関数の入口（call）で受ける。
/// - Fail: Excel のエラー値を返す。関数の入口で値に戻す
/// - Lift: 持ち上げの合図。配列の評価（Ctx の array）で、1 つの値として読む引数に 2 つ以上の値が来た。
///   引数の式と、その評価の値を持つ。call が受け、関数を要素ごとに呼び直す（call_lifted）。
///   合図を出すのは arg を渡した scalar だけなので、関数の引数を読まない所の catch は Lift を #VALUE! にしておく（来ない）
priv suberror Fail {
  Fail(@core.ErrorValue)
  Lift(Expr, Val)
}

///|
priv struct Ctx {
  env : Env
  /// 式のあるセル。ROW() と暗黙の交差に使う。外から渡した Env の cell で始め、ShiftedEval が評価のたびに書き換える
  mut cell : @core.CellRef
  /// 配列数式として評価するか。true なら、演算子に渡った範囲を暗黙の交差にせず要素ごとに計算する
  array : Bool
  /// 定義された名前をたどった深さ。自分を指す名前で止まらなくなるのを防ぐ
  depth : Int32
  /// 式の相対参照をずらす行と列の数（Expr::shift と同じずらし方）。名前の中の参照はずらさない。
  /// ShiftedEval が評価のたびに書き換える
  mut drow : Int32
  mut dcol : Int32
  /// 囲む LET と LAMBDA が束縛した名前（小文字）と値。後ろのほうが内側で、同じ名前なら後ろを使う。
  /// 定義された名前の中へ入るときは空にする（名前の式からは、使う側の LET の名前は見えない）
  locals : Array[(String, Binding)]
  /// 呼んでいる組み込みの関数の仕様。call が関数ごとに決め、引数を読む所（each_item、to_number、scalar）が
  /// accepts_3d と toolpak を見る。引数の中で別の関数を呼べば、その関数の仕様に変わる（`SUM(ABS(Sheet1:Sheet2!A1))` の
  /// ABS は 3D 参照を受けない）。None は、関数の外の式（セルの式の外側、名前の式）を評価するときか、組み込みでない
  /// 名前（束縛した名前で呼ぶ関数、定義された名前の関数）を呼んでいるとき。どちらの属性も持たないものとして読む。
  /// その場で呼ぶ LAMBDA（`LAMBDA(x,x)(A1)`）は call を通らないので、囲む関数の仕様を引き継ぐ。
  /// call は束縛した名前を引く前に決めるので、LET が組み込みと同じ名前を束縛して呼ぶと、組み込みの仕様が入る。
  /// FIXME: そう書いた式を Excel が受け付けるかと、どう読むかは確かめていない
  callee : FnSpec?
  /// 評価の再帰の深さ。1 つの式の評価（名前と関数の値の中も）で共有する
  budget : Budget
  /// ずらして評価する式の、行だけ、列だけで決まる部分木の控え（eval_value の memo）
  memo : ShiftMemo?
  /// 持ち上げ（call_lifted）の間に読んだ範囲の値の控え。要素ごとに関数を呼び直すと、持ち上げない引数の範囲
  /// （VLOOKUP の table_array）を要素の数だけ読むため、1 度読んだ範囲を写しで返す。1 つの式の評価の中では
  /// セルの値は変わらない。持ち上げの外では None
  grids : Map[(String, @core.CellRef, @core.CellRef), Array[Array[@core.Value]]]?
}

///|
/// 評価の再帰の深さを数える。式の木の深さは構文解析が限るが、定義された名前の中へ入る評価と、
/// 自分を呼ぶ LAMBDA は、木の深さを足し重ねてスタックを使うので、評価の側でも限る。
priv struct Budget {
  mut depth : Int32
}

///|
/// 外から式を評価するときの最初の評価の状態。名前の深さ、LET の束縛、再帰の数は空から始める。
fn Ctx::top(
  env : Env,
  array~ : Bool = false,
  shift~ : (Int32, Int32) = (0, 0),
  memo? : ShiftMemo,
) -> Ctx {
  {
    env,
    cell: env.cell,
    array,
    depth: 0,
    drow: shift.0,
    dcol: shift.1,
    locals: [],
    callee: None,
    budget: { depth: 0, },
    memo,
    grids: None,
  }
}

///|
/// 式を評価する。array は xlsx の `t="array"` の式（配列数式）で true にする。
pub fn evaluate(expr : Expr, env : Env, array~ : Bool = false) -> Val {
  eval(expr, Ctx::top(env, array~))
}

///|
/// セルに入る値を出す。範囲の結果は暗黙の交差か左上の値にし、空のセルを指す結果は 0 にする
/// （`=A1` の A1 が空なら Excel は 0 を表示する）。
/// shift を渡すと、式を `expr.shift(shift.0, shift.1)` にしてから評価したのと同じ値を、木を作り直さずに出す
/// （条件付き書式の式は、範囲のセルの数だけずらして評価するため）。
/// 同じ式を多くのセルへずらして評価するなら、ShiftedEval を使う。
pub fn eval_value(
  expr : Expr,
  env : Env,
  shift~ : (Int32, Int32) = (0, 0),
) -> @core.Value {
  cell_result(expr, Ctx::top(env, shift~))
}

///|
/// eval_value の本体。
fn cell_result(expr : Expr, ctx : Ctx) -> @core.Value {
  let v = scalar(eval(expr, ctx), ctx) catch {
    Fail(e) => Error(e)
    Lift(_, _) => Error(Value)
  }
  match v {
    Empty => Number(0.0)
    _ => v
  }
}

///|
/// 式を評価する。評価の再帰が限り（max_eval_depth）を超えれば #NUM!（LAMBDA の文書の「再帰の呼び出しが多すぎれば
/// #NUM! を返しうる」に合わせた）。
fn eval(e : Expr, ctx : Ctx) -> Val {
  if ctx.budget.depth >= max_eval_depth {
    return Scalar(Error(Num))
  }
  ctx.budget.depth += 1
  let v = match ctx.memo {
    Some(m) => m.eval(e, ctx)
    None => eval_node(e, ctx)
  }
  ctx.budget.depth -= 1
  v
}

///|
fn eval_node(e : Expr, ctx : Ctx) -> Val {
  match e {
    Number(n) => Scalar(Number(n))
    Text(s) => Scalar(Text(s))
    Bool(b) => Scalar(Bool(b))
    Error(err) => Scalar(Error(err))
    Missing => Scalar(Empty)
    Paren(x) => eval(x, ctx)
    // 構文解析は LAMBDA の引数にだけ置き、fn_lambda は評価せずに読む
    OptionalParam(_) => Scalar(Error(Value))
    Structured(r) => eval_structured(r, ctx)
    Union(xs) => union(xs, ctx)
    Cell(sheet, a) =>
      match shift_addr(a, ctx.drow, ctx.dcol) {
        Some(a) => make_ref(ctx, sheet, a.to_cell_ref(), a.to_cell_ref())
        None => Scalar(Error(Ref))
      }
    Area(sheet, area) =>
      match shift_area(area, ctx.drow, ctx.dcol) {
        Some(area) => {
          let (s, t) = area_bounds(area)
          make_ref(ctx, sheet, s, t)
        }
        None => Scalar(Error(Ref))
      }
    Ref3d(span, area) =>
      match shift_area(area, ctx.drow, ctx.dcol) {
        Some(area) =>
          match span.resolve((ctx.env.sheet_names)()) {
            Some(sheets) => {
              let (s, t) = area_bounds(area)
              Ref3d(sheets, {
                start: {
                  row: @cmp.minimum(s.row, t.row),
                  col: @cmp.minimum(s.col, t.col),
                },
                end: {
                  row: @cmp.maximum(s.row, t.row),
                  col: @cmp.maximum(s.col, t.col),
                },
              })
            }
            None => Scalar(Error(Ref))
          }
        None => Scalar(Error(Ref))
      }
    Name(n) => {
      if bound_value(ctx, n) is Some(v) {
        return v
      }
      match (ctx.env.defined_name)(None, n) {
        Some(x) if ctx.depth < 32 =>
          eval(x, { ..ctx, depth: ctx.depth + 1, drow: 0, dcol: 0, locals: [], })
        _ => Scalar(Error(Name))
      }
    }
    External(book, target) =>
      match (ctx.env.external)(book) {
        Some(b) => external_value(b, target, ctx)
        None => Scalar(Error(Ref))
      }
    SheetName(s, n) =>
      match (ctx.env.defined_name)(Some(s), n) {
        Some(x) if ctx.depth < 32 =>
          eval(x, { ..ctx, depth: ctx.depth + 1, drow: 0, dcol: 0, locals: [], })
        _ => Scalar(Error(Name))
      }
    Unary(Plus, x) => eval(x, ctx)
    Unary(Neg, x) =>
      lift1(eval(x, ctx), ctx, v => Number(-operator_number(v, ctx)))
    Percent(x) =>
      lift1(eval(x, ctx), ctx, v => Number(operator_number(v, ctx) / 100.0))
    Binary(Range, l, r) =>
      match (eval(l, ctx), eval(r, ctx)) {
        (Ref(s1, a), Ref(s2, b)) if s1 == s2 =>
          dynamic(ctx, e, s1, {
            start: {
              row: @cmp.minimum(a.start.row, b.start.row),
              col: @cmp.minimum(a.start.col, b.start.col),
            },
            end: {
              row: @cmp.maximum(a.end.row, b.end.row),
              col: @cmp.maximum(a.end.col, b.end.col),
            },
          })
        (Scalar(Error(err)), _) | (_, Scalar(Error(err))) => Scalar(Error(err))
        _ => Scalar(Error(Value))
      }
    Binary(Intersect, l, r) => intersect(eval(l, ctx), eval(r, ctx))
    Binary(op, l, r) =>
      lift2(operand_of(l, ctx), operand_of(r, ctx), ctx, fn(a, b) {
        binary(op, a, b, ctx)
      })
    ArrayConst(rows) => Arr(rows)
    Call(name, args) => call(name, args, ctx)
    Apply(callee, args) =>
      try {
        match eval(callee, ctx) {
          Lambda(c) => apply_closure(c, args, ctx)
          Scalar(Error(e)) => raise Fail(e)
          _ => raise Fail(Value)
        }
      } catch {
        Fail(e) => Scalar(Error(e))
        Lift(_, _) => Scalar(Error(Value))
      }
  }
}

///|
/// 範囲の和を評価する。要素が参照でなければ #VALUE!、エラー値ならそのエラー。入れ子の和は平らにする。
fn union(xs : Array[Expr], ctx : Ctx) -> Val {
  let mut sheet : String? = None
  let ranges = []
  for x in xs {
    let (s, rs) = match eval(x, ctx) {
      Ref(s, r) => (s, [r])
      Refs(s, rs) => (s, rs)
      Scalar(Error(e)) => return Scalar(Error(e))
      _ => return Scalar(Error(Value))
    }
    match sheet {
      None => sheet = Some(s)
      Some(t) if t.to_lower() != s.to_lower() => return Scalar(Error(Value))
      Some(_) => ()
    }
    ranges.append(rs)
  }
  Refs(sheet.unwrap(), ranges)
}

///|
/// 交差の演算子（`B2:D4 C3:E5`）の値。両側の範囲の重なりで、和（`(A1:B2,C3:D4)`）は範囲ごとの重なりを集める。
/// 重なりが無ければ #NULL!。参照でない項は #VALUE!、エラー値はそのエラー（左を先に見る）。
/// 重なりは両側の範囲の中にあるので、依存は両側の参照で足りる（評価で作った参照として知らせない）。
/// 根拠: 演算子の文書の "Intersection operator, which produces a reference to cells common to the two references"
/// （https://support.microsoft.com/en-us/office/calculation-operators-and-precedence-in-excel-48be406d-4975-4d31-b2b8-7af9e0e2878a）。
/// FIXME: 重ならないときの #NULL! は #NULL! の文書で確かめていない（文書の URL を見つけられなかった）。
/// シートの違う参照の交差を Excel が #VALUE! にするかも確かめていない
fn intersect(left : Val, right : Val) -> Val {
  let areas = (v : Val) => {
    match v {
      Ref(s, r) => Ok((s, [r]))
      Refs(s, rs) => Ok((s, rs))
      Scalar(Error(e)) => Err(e)
      _ => Err(@core.ErrorValue::Value)
    }
  }
  let (s1, a) = match areas(left) {
    Ok(p) => p
    Err(e) => return Scalar(Error(e))
  }
  let (s2, b) = match areas(right) {
    Ok(p) => p
    Err(e) => return Scalar(Error(e))
  }
  if s1.to_lower() != s2.to_lower() {
    return Scalar(Error(Value))
  }
  let out = []
  for x in a {
    for y in b {
      if overlap(x, y) is Some(o) {
        out.push(o)
      }
    }
  }
  match out {
    [] => Scalar(Error(Null))
    [r] => Ref(s1, r)
    rs => Refs(s1, rs)
  }
}

///|
/// 囲む LET と LAMBDA が名前に束縛したもの。
fn binding_of(ctx : Ctx, name : String) -> Binding? {
  if ctx.locals.is_empty() {
    return None
  }
  let lower = name.to_lower()
  for i = ctx.locals.length() - 1; i >= 0; i = i - 1 {
    if ctx.locals[i].0 == lower {
      return Some(ctx.locals[i].1)
    }
  }
  None
}

///|
/// 囲む LET と LAMBDA が束縛した名前の値。省いた引数は空の値にする。
/// FIXME: 省いた引数を計算に使ったときの値は文書に無い。関数の省いた引数（`IF(A1,,2)`）と同じ空の値（数では 0、
/// 文字では ""）にした
fn bound_value(ctx : Ctx, name : String) -> Val? {
  match binding_of(ctx, name) {
    Some(Bound(v)) => Some(v)
    Some(Omitted) => Some(Scalar(Empty))
    None => None
  }
}

///|
/// 評価で作った参照を返す。書かれたとおりに決まる `:`（`A1:B2`）は知らせない。
fn dynamic(ctx : Ctx, e : Expr, sheet : String, r : @core.Range) -> Val {
  if is_dynamic_ref(e) {
    (ctx.env.dynamic_ref)(sheet, r)
  }
  Ref(sheet, r)
}

///|
fn make_ref(
  ctx : Ctx,
  sheet : String?,
  s : @core.CellRef,
  t : @core.CellRef,
) -> Val {
  // シートを書かない参照は式のシートを指し、式のシートはいつもある（Env の sheet）
  let sheet = match sheet {
    None => ctx.env.sheet
    Some(name) => {
      if (ctx.env.sheet_extent)(name) is None {
        return Scalar(Error(Ref))
      }
      name
    }
  }
  Ref(sheet, {
    start: { row: @cmp.minimum(s.row, t.row), col: @cmp.minimum(s.col, t.col), },
    end: { row: @cmp.maximum(s.row, t.row), col: @cmp.maximum(s.col, t.col), },
  })
}

///|
/// 演算子の項を評価する。式のシートの 1 つのセルなら、参照（Ref）を作らずに値を読む。eval の後に operand を
/// 通したのと同じ値になる（1 つのセルの参照は、配列の評価でも暗黙の交差でもそのセルの値）。条件付き書式の式は
/// `CF$3>=$O5` のような比べを範囲のセルの数だけ評価するので、項ごとに参照の物を作らない。
/// 控え（ShiftMemo）が項の値を持っていれば、セルを引かずにそれを使う。
fn operand_of(e : Expr, ctx : Ctx) -> Val {
  guard e is Cell(None, a) else { return eval(e, ctx) }
  if ctx.memo is Some(m) && m.find_operand(e) is Some(i) {
    if m.operand_value(i, ctx) is Some(v) {
      return Scalar(v)
    }
    let v = shifted_cell_value(a, ctx)
    m.keep_operand_value(i, ctx, v)
    return Scalar(v)
  }
  Scalar(shifted_cell_value(a, ctx))
}

///|
/// 式のシートの、ずらした a のセルの値。
fn shifted_cell_value(a : CellAddr, ctx : Ctx) -> @core.Value {
  match shift_addr(a, ctx.drow, ctx.dcol) {
    Some(a) => cell_value(ctx, ctx.env.sheet, a.to_cell_ref())
    None => Error(Ref)
  }
}

///|
fn cell_value(ctx : Ctx, sheet : String, c : @core.CellRef) -> @core.Value {
  (ctx.env.get_cell)(sheet, c)
}

///|
/// 単一の値として使う。範囲は暗黙の交差（式のある行か列と交わるセル）にし、交わらなければ #VALUE!。
/// 配列は左上の値にする。
/// arg は、v が関数の引数 arg を評価した値のときに渡す。配列の評価で v が 2 つ以上の値（複数のセルの範囲、
/// 2 つ以上の要素の配列）なら、暗黙の交差にせず持ち上げの合図（Lift）を投げる。合図を出すのはここだけ。
/// 旧アドインの関数（Ctx::toolpak）は持ち上げない。
/// 根拠: 動的配列の文書の「Lifting」（関数が 1 つの値を受ける引数に範囲か配列を渡すと、値ごとに関数を計算する）
/// （https://support.microsoft.com/en-us/office/dynamic-array-formulas-and-spilled-array-behavior-205c6b06-03ba-4151-89a1-87a7eb36e531）。
fn scalar(v : Val, ctx : Ctx, arg? : Expr) -> @core.Value raise Fail {
  if ctx.array && !ctx.toolpak() && arg is Some(e) && v.has_many_values() {
    raise Lift(e, v)
  }
  match v {
    Scalar(x) => x
    Arr(rows) => rows[0][0]
    Lambda(_) | Refs(_, _) | Ref3d(_, _) => raise Fail(v.unvalued_error())
    Ref(sheet, r) => {
      let here = ctx.cell
      if r.start == r.end {
        cell_value(ctx, sheet, r.start)
      } else if r.start.col == r.end.col &&
        here.row >= r.start.row &&
        here.row <= r.end.row {
        cell_value(ctx, sheet, { row: here.row, col: r.start.col, })
      } else if r.start.row == r.end.row &&
        here.col >= r.start.col &&
        here.col <= r.end.col {
        cell_value(ctx, sheet, { row: r.start.row, col: here.col, })
      } else {
        raise Fail(Value)
      }
    }
  }
}

///|
/// 引数を評価して単一の値にする。エラー値はそのまま返す（IFERROR などが見る）。投げるのは持ち上げの合図だけ。
fn arg_value(e : Expr, ctx : Ctx) -> @core.Value raise Fail {
  scalar(eval(e, ctx), ctx, arg=e) catch {
    Fail(err) => Error(err)
    Lift(_, _) as l => raise l
  }
}

///|
/// 範囲の中で値を持ちうる部分。シートの大きさで切り、少なくとも 1 セルは残す。
/// 形（行と列の数）が変わるので、数えるだけで形を使わない所（集計の関数）でだけ使う。
fn clip(ctx : Ctx, sheet : String, r : @core.Range) -> @core.Range {
  match (ctx.env.sheet_extent)(sheet) {
    None => r
    Some(ext) => {
      let end_row = @cmp.maximum(
        r.start.row,
        @cmp.minimum(r.end.row, ext.rows - 1),
      )
      let end_col = @cmp.maximum(
        r.start.col,
        @cmp.minimum(r.end.col, ext.cols - 1),
      )
      { start: r.start, end: { row: end_row, col: end_col, }, }
    }
  }
}

///|
/// 範囲を値の 2 次元の並びにする。形は範囲のまま保ち、シートの大きさの外は読まずに空にする。
/// ただし列全体と行全体（シートの端から端まで届く向き）は、シートの大きさで切る。
/// 100 万行の並びを作らないためで、`A:A` と `B:B` のように同じ向きで切った並びどうしは形が揃う。
/// FIXME: `SUMPRODUCT(A:A,C1:C1048576)` のように、列全体と同じ大きさを明示した範囲を混ぜると形が合わない。
fn materialize(
  ctx : Ctx,
  sheet : String,
  r : @core.Range,
) -> Array[Array[@core.Value]] {
  guard ctx.grids is Some(grids) else { return read_range(ctx, sheet, r) }
  let key = (sheet, r.start, r.end)
  let rows = match grids.get(key) {
    Some(rows) => rows
    None => {
      let rows = read_range(ctx, sheet, r)
      grids[key] = rows
      rows
    }
  }
  // 受け取った側が並びを書き換えても控えが変わらないよう、写しを返す
  rows.map(row => row.copy())
}

///|
/// materialize の本体。
fn read_range(
  ctx : Ctx,
  sheet : String,
  r : @core.Range,
) -> Array[Array[@core.Value]] {
  let shaped = shaped_range(ctx, sheet, r)
  let ext = (ctx.env.sheet_extent)(sheet).unwrap_or({ rows: 0, cols: 0, })
  let rows = []
  for i = shaped.start.row; i <= shaped.end.row; i = i + 1 {
    let row = []
    for j = shaped.start.col; j <= shaped.end.col; j = j + 1 {
      row.push(shaped_value(ctx, sheet, ext, { row: i, col: j, }))
    }
    rows.push(row)
  }
  rows
}

///|
/// 範囲を値の並びにするときの形（materialize の決まり）。列全体と行全体の向きだけをシートの大きさで切り、
/// ほかは範囲のまま。検索の関数が範囲を配列にせずに読むとき（lookup_table.mbt の Table）も、この形を使う。
fn shaped_range(ctx : Ctx, sheet : String, r : @core.Range) -> @core.Range {
  let clipped = clip(ctx, sheet, r)
  let last_row = if r.start.row == 0 && r.end.row == @core.MAX_ROWS - 1 {
    clipped.end.row
  } else {
    r.end.row
  }
  let last_col = if r.start.col == 0 && r.end.col == @core.MAX_COLS - 1 {
    clipped.end.col
  } else {
    r.end.col
  }
  { start: r.start, end: { row: last_row, col: last_col, }, }
}

///|
/// shaped_range の中の 1 つのセルの値。シートの大きさ（ext）の外は読まずに空にする。
fn shaped_value(
  ctx : Ctx,
  sheet : String,
  ext : Extent,
  at : @core.CellRef,
) -> @core.Value {
  if at.row < ext.rows && at.col < ext.cols {
    cell_value(ctx, sheet, at)
  } else {
    Empty
  }
}

///|
/// 演算子に渡す形。配列数式なら範囲を配列にし、そうでなければ暗黙の交差で 1 つの値にする。
fn operand(v : Val, ctx : Ctx) -> Val {
  match v {
    Ref(sheet, r) if ctx.array && r.start != r.end =>
      Arr(materialize(ctx, sheet, r))
    Ref(_, _) | Refs(_, _) | Ref3d(_, _) =>
      Scalar(
        scalar(v, ctx) catch {
          Fail(e) => Error(e)
          Lift(_, _) => Error(Value)
        },
      )
    _ => v
  }
}

///|
fn apply1(
  v : @core.Value,
  f : (@core.Value) -> @core.Value raise Fail,
) -> @core.Value {
  match v {
    Error(_) => v
    _ =>
      f(v) catch {
        Fail(e) => Error(e)
        Lift(_, _) => Error(Value)
      }
  }
}

///|
fn lift1(
  v : Val,
  ctx : Ctx,
  f : (@core.Value) -> @core.Value raise Fail,
) -> Val {
  match operand(v, ctx) {
    Arr(rows) => Arr(rows.map(fn(row) { row.map(fn(x) { apply1(x, f) }) }))
    Scalar(x) => Scalar(apply1(x, f))
    Ref(_, _) => Scalar(Error(Value))
    Lambda(_) | Refs(_, _) | Ref3d(_, _) as x =>
      Scalar(Error(x.unvalued_error()))
  }
}

///|
/// 2 つの値に要素ごとに演算する。片方が 1 行か 1 列なら、もう片方の大きさに広げる。
/// 大きさの合わない部分は #N/A になる（Excel の配列の演算と同じ）。
fn lift2(
  a : Val,
  b : Val,
  ctx : Ctx,
  f : (@core.Value, @core.Value) -> @core.Value,
) -> Val {
  let a = operand(a, ctx)
  let b = operand(b, ctx)
  match (a, b) {
    (Scalar(x), Scalar(y)) => Scalar(f(x, y))
    _ => {
      let ra = to_rows(a)
      let rb = to_rows(b)
      let h = @cmp.maximum(ra.length(), rb.length())
      let w = @cmp.maximum(ra[0].length(), rb[0].length())
      let out = []
      for i = 0; i < h; i = i + 1 {
        let row = []
        for j = 0; j < w; j = j + 1 {
          match (broadcast(ra, i, j), broadcast(rb, i, j)) {
            (Some(x), Some(y)) => row.push(f(x, y))
            _ => row.push(@core.Value::Error(NA))
          }
        }
        out.push(row)
      }
      Arr(out)
    }
  }
}

///|
fn to_rows(v : Val) -> Array[Array[@core.Value]] {
  match v {
    Arr(rows) => rows
    Scalar(x) => [[x]]
    Ref(_, _) => [[Error(Value)]]
    Lambda(_) | Refs(_, _) | Ref3d(_, _) => [[Error(v.unvalued_error())]]
  }
}

///|
fn[T] broadcast(rows : Array[Array[T]], i : Int32, j : Int32) -> T? {
  let i = if rows.length() == 1 { 0 } else { i }
  let j = if rows[0].length() == 1 { 0 } else { j }
  if i < rows.length() && j < rows[0].length() {
    Some(rows[i][j])
  } else {
    None
  }
}

///|
fn binary(
  op : BinaryOp,
  a : @core.Value,
  b : @core.Value,
  ctx : Ctx,
) -> @core.Value {
  // エラーは左から伝わる
  if a is Error(_) {
    return a
  }
  if b is Error(_) {
    return b
  }
  let r : @core.Value = try {
    match op {
      Add => Number(add_sub(operator_number(a, ctx), operator_number(b, ctx)))
      Sub => Number(add_sub(operator_number(a, ctx), -operator_number(b, ctx)))
      Mul => Number(finite(operator_number(a, ctx) * operator_number(b, ctx)))
      Div => {
        let x = operator_number(a, ctx)
        let y = operator_number(b, ctx)
        if y == 0.0 {
          raise Fail(Div0)
        }
        Number(finite(x / y))
      }
      Pow => Number(power(operator_number(a, ctx), operator_number(b, ctx)))
      Concat => Text(to_text(a) + to_text(b))
      Eq => Bool(compare(a, b) == 0)
      Ne => Bool(compare(a, b) != 0)
      Lt => Bool(compare(a, b) < 0)
      Le => Bool(compare(a, b) <= 0)
      Gt => Bool(compare(a, b) > 0)
      Ge => Bool(compare(a, b) >= 0)
      Range | Intersect => Error(Value)
    }
  } catch {
    Fail(e) => Error(e)
    Lift(_, _) => Error(Value)
  }
  r
}

///|
/// 足し算と引き算。結果が両辺に比べて 15 桁の精度より小さければ 0 にする
/// （Excel は =0.1+0.2-0.3 を 0 にする）。
fn add_sub(x : Double, y : Double) -> Double raise Fail {
  let r = finite(x + y)
  let m = @cmp.maximum(x.abs(), y.abs())
  if r != 0.0 && r.abs() < m * 1.0e-15 {
    0.0
  } else {
    r
  }
}

///|
fn finite(x : Double) -> Double raise Fail {
  if x.is_nan() || x.is_inf() {
    raise Fail(Num)
  }
  x
}

///|
fn power(x : Double, y : Double) -> Double raise Fail {
  if x == 0.0 && y == 0.0 {
    raise Fail(Num)
  }
  if x == 0.0 && y < 0.0 {
    raise Fail(Div0)
  }
  finite(@math.pow(x, y))
}

///|
/// 外部の参照の値。控えの値を読み、1 つのセルは値に、範囲は配列にする（外部のブックのセルは Ref にできない）。
/// FIXME: 1 つのセルを値で返すので、SUM([1]Data!A1) は控えの文字を直に書いた引数として #VALUE! にする（自分のブックの
/// SUM(A1) は文字を飛ばす）。1×1 の配列で返すと IFERROR などスカラーを取る関数が変わる。外部の参照を参照として持つ
/// Val が要る
/// 名前は、外部のブックの名前の式がそのブックのセルか範囲なら、それを読む。無い名前は #NAME?、ほかの名前の式
/// （数、関数）は評価せず #REF!。列全体と行全体の範囲は、控えのセルのある所までに切る。
/// FIXME: 切るので、`ROWS([1]Data!A:A)` は 1,048,576 でなく控えのある行の数になる
/// FIXME: 外部のブックの名前の式が、セルと範囲のほかのとき（定数、式）の値を、Excel がどう出すかは確かめていない
fn external_value(
  book : @core.ExternalBook,
  target : ExternalTarget,
  ctx : Ctx,
) -> Val {
  let area = match target {
    BookCell(s, a) =>
      shift_addr(a, ctx.drow, ctx.dcol).map(a => (s, Cells(a, a)))
    BookArea(s, area) => shift_area(area, ctx.drow, ctx.dcol).map(x => (s, x))
    BookName(s, n) => {
      // 外部のブックに無い名前と、式の無い名前は #NAME?。根拠: Excel が保存した値。公開のテストのブック（formulas の
      // test/test_files/test.xlsx）で、refersTo の無い外部の名前 `[2]!A` は #NAME? だった（2026-12-06 に確かめた）
      guard book.name_text(s, n) is Some(text) && text != "" else {
        return Scalar(Error(Name))
      }
      // 名前の式の番地は、写した式でもずらさない
      let e = parse(text) catch { _ => return Scalar(Error(Ref)) }
      match e {
        Cell(Some(sh), a) => Some((sh, Cells(a, a)))
        Area(Some(sh), a) => Some((sh, a))
        _ => None
      }
    }
  }
  guard area is Some((sheet, area)) else { return Scalar(Error(Ref)) }
  let (top, bottom) = area_bounds(area)
  let values = book.values(
    sheet,
    { start: top, end: bottom, },
    clip_rows=area is Cols(_, _),
    clip_cols=area is Rows(_, _),
  )
  match (target, values) {
    (BookCell(_, _), Some([[v]])) => Scalar(v)
    (_, Some(rows)) => Arr(rows)
    (_, None) => Scalar(Error(Ref))
  }
}

///|
/// 呼んでいる関数が旧アドインの関数か（FnSpec の toolpak）。
fn Ctx::toolpak(self : Ctx) -> Bool {
  self.callee is Some({ toolpak: true, .. })
}

///|
/// 呼んでいる関数が 3D 参照を引数に受けるか（FnSpec の accepts_3d）。
fn Ctx::accepts_3d(self : Ctx) -> Bool {
  self.callee is Some({ accepts_3d: true, .. })
}
