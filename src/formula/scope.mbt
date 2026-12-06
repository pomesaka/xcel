///|
/// LET と LAMBDA が束縛する名前の決まり。式の中の名前（Expr::Name）と、名前で呼ぶ関数（Expr::Call の `f(3)`）は、
/// 囲む LET か LAMBDA がその綴りを束縛していればその値を指し、無ければ定義された名前（か組み込みの関数）を指す。
/// 名前は大文字小文字を区別しない（小文字にして比べる）。
/// - LET(name1, value1, [name2, value2, ...], calculation) の偶数番目（0 から、最後を除く）が名前の引数で、
///   i 番目の引数からは、それより前の組（名前と値）の名前が見える。名前の値の式からは、その名前自身は見えない
/// - LAMBDA([param1, ...], calculation) の最後を除く引数が名前の引数で、最後の式から全部が見える。
///   省ける引数（`[y]`、Expr::OptionalParam）も名前の引数
/// 印字（`_xlpm.` を付ける）、定義された名前の一覧、実装していない関数の一覧、評価が、この決まりをここから引く。

///|
/// 関数 name の i 番目の引数が、名前を束縛する引数か。
fn binds_name(name : String, args : Array[Expr], i : Int32) -> Bool {
  match name {
    "LET" => i % 2 == 0 && i < args.length() - 1
    "LAMBDA" => i < args.length() - 1
    _ => false
  }
}

///|
/// 名前が scope で束縛されていれば、束縛した綴り。大文字小文字を区別しない。
fn bound_spelling(scope : Array[String], name : String) -> String? {
  let lower = name.to_lower()
  for i = scope.length() - 1; i >= 0; i = i - 1 {
    if scope[i].to_lower() == lower {
      return Some(scope[i])
    }
  }
  None
}

///|
/// 関数 name の i 番目の引数から見える名前。scope は外から見える名前（束縛した綴りのまま）。
fn scope_at(
  name : String,
  args : Array[Expr],
  i : Int32,
  scope : Array[String],
) -> Array[String] {
  // LET は組の値まで済んだ名前、LAMBDA は最後の式からすべての引数の名前
  let visible = match name {
    "LET" => (j : Int32) => j + 1 < i
    "LAMBDA" => (_ : Int32) => i == args.length() - 1
    _ => return scope
  }
  let out = scope.copy()
  for j = 0; j < i; j = j + 1 {
    if visible(j) &&
      binds_name(name, args, j) &&
      args[j] is (Name(n) | OptionalParam(n)) {
      out.push(n)
    }
  }
  out
}

///|
/// 式の中の、束縛されていない名前（定義された名前を指す名前）を前から順に f に渡す。
/// calls が渡されれば、束縛されていない名前で呼ぶ関数の名前（Call の名前）も渡す。
fn Expr::each_free_name(
  self : Expr,
  scope : Array[String],
  f : (String) -> Unit,
  calls? : (String) -> Unit,
) -> Unit {
  let go = (e : Expr, sc : Array[String]) => e.each_free_name(sc, f, calls?)
  match self {
    Name(n) => if bound_spelling(scope, n) is None { f(n) }
    Call(name, args) => {
      if calls is Some(g) && bound_spelling(scope, name) is None {
        g(name)
      }
      for i, a in args {
        if binds_name(name, args, i) && a is Name(_) {
          continue
        }
        go(a, scope_at(name, args, i, scope))
      }
    }
    Apply(callee, args) => {
      go(callee, scope)
      for a in args {
        go(a, scope)
      }
    }
    Unary(_, x) | Percent(x) | Paren(x) | Trimmed(_, x) => go(x, scope)
    Union(xs) => xs.each(x => go(x, scope))
    Binary(_, l, r) => {
      go(l, scope)
      go(r, scope)
    }
    _ => ()
  }
}

///|
/// LET(name1, value1, [name2, value2, ...], calculation)。値を順に評価して名前に束縛し、最後の式を評価する。
/// 値は範囲なら参照のまま束縛する（`LET(x,A1:A3,ROWS(x))`）。
/// 根拠: LET の文書「名前と値の組は 1 から 126 組。最後の引数は計算。名前は文字で始まり、範囲の書き方と
/// 衝突しない（"c" は R1C1 の参照と衝突するので使えない）」
/// （https://support.microsoft.com/en-us/office/let-function-34842dd8-b92b-4d3f-b325-b8b8f9908999）。
/// FIXME: Excel は決まりに合わない LET を式として受け付けない。xcel は読めた式を評価して #VALUE! にしている。
/// 名前の決まりは、セルの参照に読める綴り（構文解析が Cell にする）と "r"、"c" を断るだけにしている。
fn fn_let(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let n = args.length()
  if n < 3 || n % 2 == 0 || n > 253 {
    raise Fail(Value)
  }
  let mut locals = ctx.locals
  for i = 0; i < n - 1; i = i + 2 {
    guard args[i] is Name(name) && !(name.to_lower() is ("r" | "c")) else {
      raise Fail(Value)
    }
    let v = eval(args[i + 1], { ..ctx, locals, })
    locals = [..locals, (name.to_lower(), Bound(v))]
  }
  eval(args[n - 1], { ..ctx, locals, })
}

///|
/// LAMBDA([param1, ...], calculation)。関数の値を作る。引数の名前は LET と同じ決まりで、重ねて書けば #VALUE!。
/// 文書「引数は 253 個まで、超えれば #VALUE!。引数の数が合わなければ #VALUE!。セルで作って呼ばなければ #CALC!。
/// 引数の名前に `.` を使わない」。
/// 根拠: LAMBDA の文書（https://support.microsoft.com/en-us/excel/functions/lambda-function）。
/// FIXME: Excel は決まりに合わない LAMBDA を式として受け付けない。xcel は読めた式を評価して #VALUE! にしている。
fn fn_lambda(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let n = args.length()
  if n < 1 || n > 254 {
    raise Fail(Value)
  }
  let params : Array[Param] = []
  for i = 0; i < n - 1; i = i + 1 {
    // LET と違い "r" と "c" は断らない（MAKEARRAY の文書の例が LAMBDA(r,c,r*c) を使う）
    let (name, optional) = match args[i] {
      Name(name) => (name, false)
      // 構文解析が Name にしない綴り（セルの参照、TRUE、数で始まる語など）は、Name と同じく名前にならない
      OptionalParam(name) if is_name_spelling(name) => (name, true)
      _ => raise Fail(Value)
    }
    let lower = name.to_lower()
    if name.contains(".") || params.iter().any(p => p.name == lower) {
      raise Fail(Value)
    }
    params.push({ name: lower, optional, })
  }
  Lambda({
    params,
    body: args[n - 1],
    locals: ctx.locals,
    drow: ctx.drow,
    dcol: ctx.dcol,
  })
}

///|
/// 関数の値を、式の引数で呼ぶ。引数は呼ぶ側で評価する。関数の値でなければ #VALUE!。
fn apply_val(v : Val, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  match v {
    Lambda(c) => apply_closure(c, args, ctx)
    Scalar(Error(e)) => raise Fail(e)
    _ => raise Fail(Value)
  }
}

///|
/// 空にして書いた引数（`f(1,)`）は、省ける引数でなくても省いたことになる（ISOMITTED の文書の例
/// `LAMBDA(x,y,IF(ISOMITTED(y),…))(1,)`。https://support.microsoft.com/en-us/office/isomitted-function-831d6fbc-0f07-40c4-9c5b-9c73fd1d60c1）。
fn apply_closure(c : Closure, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  bind_and_call(
    c,
    args.map(a => if a is Missing { Omitted } else { Bound(eval(a, ctx)) }),
    ctx,
  )
}

///|
/// 関数の値を値の並びで呼ぶ（MAP や REDUCE が呼ぶ）。
fn call_closure(c : Closure, vals : Array[Val], ctx : Ctx) -> Val raise Fail {
  bind_and_call(c, vals.map(v => Bound(v)), ctx)
}

///|
/// 引数を名前に束縛して本体を評価する。書かなかった後ろの引数は、省ける引数なら省いたことにし、省けない引数なら #VALUE!。
/// 多すぎても #VALUE!（文書「引数の数が合わなければ #VALUE!」）。自分を呼ぶ再帰は、評価の深さの限り（eval）で #NUM! になる。
/// FIXME: 省けない引数を省ける引数の後ろに置く `LAMBDA([y],x,x)` を Excel が断るかは確かめていない（xcel は受け、x を書かなければ #VALUE!）。
/// FIXME: MAP、REDUCE などの文書は「LAMBDA の引数の数が違えば #VALUE!」と書く。省ける引数を数に入れず受けるかは確かめていない
/// 本体は、作ったときの束縛とずらし方に、引数の名前を足して評価する。
fn bind_and_call(
  c : Closure,
  given : Array[Binding],
  ctx : Ctx,
) -> Val raise Fail {
  if given.length() > c.params.length() {
    raise Fail(Value)
  }
  let locals = c.locals.copy()
  for i, p in c.params {
    let b = match given.get(i) {
      Some(b) => b
      None if p.optional => Omitted
      None => raise Fail(Value)
    }
    locals.push((p.name, b))
  }
  eval(c.body, { ..ctx, depth: 0, drow: c.drow, dcol: c.dcol, locals, })
}

///|
/// ISOMITTED(argument)。LAMBDA の引数の名前を渡し、その引数を省いていれば TRUE。ほかの値（省いていない引数、
/// LET の名前、参照、定数）は FALSE。
/// 根拠: ISOMITTED の文書「LAMBDA の値が省かれているかを調べ、TRUE か FALSE を返す」
/// （https://support.microsoft.com/en-us/office/isomitted-function-831d6fbc-0f07-40c4-9c5b-9c73fd1d60c1）。
/// FIXME: 名前でない引数を FALSE にしたのは文書に無い
fn fn_isomitted(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  Scalar(Bool(args[0] is Name(n) && binding_of(ctx, n) is Some(Omitted)))
}

///|
/// 組み込みでない名前で呼ぶ関数。定義された名前（名前の管理に置いた LAMBDA）を引いて呼ぶ。
/// 名前が無ければ #NAME?、関数の値でなければ #VALUE!。
fn call_defined(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  guard (ctx.env.defined_name)(name) is Some(x) && ctx.depth < 32 else {
    raise Fail(Name)
  }
  let v = eval(x, { ..ctx, depth: ctx.depth + 1, drow: 0, dcol: 0, locals: [], })
  apply_val(v, args, ctx)
}
