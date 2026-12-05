///|
/// LET が束縛する名前の決まり。式の中の名前（Expr::Name）は、囲む LET がその綴りを束縛していれば
/// その値を指し、無ければ定義された名前を指す。名前は大文字小文字を区別しない（小文字にして比べる）。
/// LET(name1, value1, [name2, value2, ...], calculation) の偶数番目（0 から、最後を除く）が名前の引数で、
/// i 番目の引数からは、それより前の組（名前と値）の名前が見える。名前の値の式からは、その名前自身は見えない。
/// 印字（`_xlpm.` を付ける）、定義された名前の一覧、評価が、この決まりをここから引く。

///|
/// 関数 name の i 番目の引数が、名前を束縛する引数か。
fn binds_name(name : String, args : Array[Expr], i : Int32) -> Bool {
  name == "LET" && i % 2 == 0 && i < args.length() - 1
}

///|
/// 関数 name の i 番目の引数から見える名前。scope は外から見える名前（小文字）。
fn scope_at(
  name : String,
  args : Array[Expr],
  i : Int32,
  scope : Array[String],
) -> Array[String] {
  if name != "LET" {
    return scope
  }
  let out = scope.copy()
  for j = 0; j + 1 < i; j = j + 1 {
    if binds_name(name, args, j) && args[j] is Name(n) {
      out.push(n.to_lower())
    }
  }
  out
}

///|
/// 式の中の、束縛されていない名前（定義された名前を指す名前）を前から順に f に渡す。
fn Expr::each_free_name(
  self : Expr,
  scope : Array[String],
  f : (String) -> Unit,
) -> Unit {
  match self {
    Name(n) => if !scope.contains(n.to_lower()) { f(n) }
    Call(name, args) =>
      for i, a in args {
        if binds_name(name, args, i) && a is Name(_) {
          continue
        }
        a.each_free_name(scope_at(name, args, i, scope), f)
      }
    Unary(_, x) | Percent(x) | Paren(x) => x.each_free_name(scope, f)
    Binary(_, l, r) => {
      l.each_free_name(scope, f)
      r.each_free_name(scope, f)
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
    locals = [..locals, (name.to_lower(), v)]
  }
  eval(args[n - 1], { ..ctx, locals, })
}
