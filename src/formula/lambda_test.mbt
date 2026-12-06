///|
test "LAMBDA の引数の名前と、束縛した名前で呼ぶ関数に _xlpm. を付けて書く" {
  let cases = [
    ("LAMBDA(x,x+1)(5)", "_xlfn.LAMBDA(_xlpm.x,_xlpm.x+1)(5)"),
    (
      "LET(f,LAMBDA(x,x*2),f(3))", "_xlfn.LET(_xlpm.f,_xlfn.LAMBDA(_xlpm.x,_xlpm.x*2),_xlpm.f(3))",
    ),
    (
      "_xlfn.LET(_xlpm.f,_xlfn.LAMBDA(_xlpm.x,_xlpm.x*2),_xlpm.f(3))", "_xlfn.LET(_xlpm.f,_xlfn.LAMBDA(_xlpm.x,_xlpm.x*2),_xlpm.f(3))",
    ),
    // LAMBDA の外の同じ綴りは束縛されていない。名前で呼ぶ関数は名前の管理の LAMBDA
    ("LAMBDA(x,x)(1)+x+F(2)", "_xlfn.LAMBDA(_xlpm.x,_xlpm.x)(1)+x+F(2)"),
    (
      "BYROW(A1:B2,LAMBDA(r1x,SUM(r1x)))", "_xlfn.BYROW(A1:B2,_xlfn.LAMBDA(_xlpm.r1x,SUM(_xlpm.r1x)))",
    ),
    // 省ける引数の宣言は _xlop.、本体の名前は _xlpm.（[MS-XLSX] 2.2.2 の lambda-parameter-name）
    (
      "LAMBDA(x,[y],IF(ISOMITTED(y),x,x+y))(1)", "_xlfn.LAMBDA(_xlpm.x,_xlop.y,IF(_xlfn.ISOMITTED(_xlpm.y),_xlpm.x,_xlpm.x+_xlpm.y))(1)",
    ),
    (
      "_xlfn.LAMBDA(_xlpm.x,_xlop.y,IF(_xlfn.ISOMITTED(_xlpm.y),_xlpm.x,_xlpm.x+_xlpm.y))(1)",
      "_xlfn.LAMBDA(_xlpm.x,_xlop.y,IF(_xlfn.ISOMITTED(_xlpm.y),_xlpm.x,_xlpm.x+_xlpm.y))(1)",
    ),
    ("LAMBDA(x,[y],y)(1)+y", "_xlfn.LAMBDA(_xlpm.x,_xlop.y,_xlpm.y)(1)+y"),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0).to_formula(), c.1, msg=c.0)
  }
}

///|
test "束縛した名前で呼ぶ関数は実装していない関数に入らず、名前の管理の関数は入る" {
  let cases : Array[(String, Array[String], Array[String])] = [
    ("LET(f,LAMBDA(x,x),f(1))", [], []),
    ("TOCELSIUS(A2)", ["TOCELSIUS"], []),
    ("LAMBDA(x,F(x)+y)(1)", ["F"], ["y"]),
    ("LAMBDA(x,[y],ISOMITTED(y)+y+Rate)(1)", [], ["Rate"]),
    ("_xlfn.LAMBDA(_xlpm.x,_xlop.y,_xlpm.y)(1)", [], []),
  ]
  for c in cases {
    let e = @formula.parse(c.0)
    assert_eq(e.unimplemented_functions(), c.1, msg=c.0)
    assert_eq(e.defined_names(), c.2, msg=c.0)
  }
}

///|
test "LAMBDA は呼べば本体を評価し、呼ばずにセルに入れば #CALC!" {
  let env = env_of(
    [
      ("A1", n(1.0)),
      ("A2", n(2.0)),
      ("A3", t("Something wicked this way comes.")),
      ("B2", n(100.0)),
    ],
    names=[
      ("TOCELSIUS", "LAMBDA(temp, (5/9) * (Temp-32))"),
      ("HYPOTENUSE", "LAMBDA(a, b, SQRT((a^2+b^2)))"),
      (
        "COUNTWORDS", "LAMBDA(text, LEN(TRIM(text)) - LEN(SUBSTITUTE(TRIM(text), \" \", \"\")) + 1)",
      ),
      ("FACT", "LAMBDA(n,IF(n<=1,1,n*FACT(n-1)))"),
      ("LOOP", "LAMBDA(n,LOOP(n))"),
      ("SUMTO", "LAMBDA(n,IF(n<=0,0,LET(m,n,m+SUMTO(n-1))))"),
      ("NOTFN", "1"),
      ("k", "1000"),
      ("ADDOPT", "LAMBDA(x,[y],IF(ISOMITTED(y),x,x+y))"),
    ],
  )
  let cases : Array[(String, @core.Value)] = [
    // 根拠: LAMBDA の文書の例
    ("LAMBDA(number, number + 1)(1)", n(2.0)),
    ("TOCELSIUS(104)", n(40.0)),
    ("TOCELSIUS(32)", n(0.0)),
    ("HYPOTENUSE(5,12)", n(13.0)),
    ("COUNTWORDS(A3)", n(5.0)),
    // 名前は大文字小文字を区別しない
    ("tocelsius(68)", n(20.0)),
    // 自分を呼ぶ名前
    ("FACT(5)", n(120.0)),
    ("LOOP(1)", e(Num)),
    // 本体に IF と LET のある再帰も、js の評価の深さの限り（128 段、1 回の呼び出しで 4 段）の近くまで呼べる
    ("SUMTO(25)", n(325.0)),
    // 限るのは呼び出しの回数でなく深さ。浅い呼び出しは何百回でも呼べる
    ("REDUCE(0,SEQUENCE(300),LAMBDA(a,b,a+b))", n(45150.0)),
    // 作ったときの束縛を持つ。呼ぶ側の同じ名前は見えない
    ("LET(k,10,f,LAMBDA(x,x*k),LET(k,1,f(2)))", n(20.0)),
    ("LET(f,LAMBDA(x,x*k),f(2))", n(2000.0)),
    ("LAMBDA(x,LAMBDA(y,x+y))(1)(2)", n(3.0)),
    // 引数の無い LAMBDA と、省いた引数
    ("LAMBDA(42)()", n(42.0)),
    ("LAMBDA(x,y,ISBLANK(y))(1,)", Bool(true)),
    // 省ける引数と ISOMITTED。根拠: ISOMITTED の文書の例
    (
      "LAMBDA(x,y,IF(ISOMITTED(y),\"Missing second argument\",x+y))(1,)",
      t("Missing second argument"),
    ),
    (
      "LAMBDA(x,y,IF(ISOMITTED(y),\"Missing second argument\",x+y))(1,2)",
      n(3.0),
    ),
    ("LAMBDA(x,[y],ISOMITTED(y))(1)", Bool(true)),
    ("LAMBDA(x,[y],ISOMITTED(y))(1,)", Bool(true)),
    ("LAMBDA(x,[y],ISOMITTED(y))(1,2)", Bool(false)),
    ("LAMBDA(x,[y],y)(1,2)", n(2.0)),
    ("LAMBDA(x,[y],[z],ISOMITTED(z))(1,2)", Bool(true)),
    ("LAMBDA(x,[y],LET(y,1,ISOMITTED(y)))(1)", Bool(false)),
    ("LAMBDA(x,[y],LAMBDA(z,ISOMITTED(y))(1))(1)", Bool(true)),
    // 省いた引数を渡した先の引数は、空の値を受け取り、省いたことにならない
    ("LAMBDA(x,[y],LAMBDA(z,ISOMITTED(z))(y))(1)", Bool(false)),
    ("LET(z,1,ISOMITTED(z))", Bool(false)),
    ("ISOMITTED(A9)", Bool(false)),
    ("ISOMITTED(1)", Bool(false)),
    // 省いた引数を計算に使えば空の値（FIXME の扱い）
    ("LAMBDA(x,[y],y+1)(1)", n(1.0)),
    ("LAMBDA(x,[y],y&\"a\")(1)", t("a")),
    ("ADDOPT(1)", n(1.0)),
    ("ADDOPT(1,2)", n(3.0)),
    ("LAMBDA(x,[y],x)()", e(Value)),
    ("LAMBDA(x,[y],x)(1,2,3)", e(Value)),
    ("LAMBDA(x,[x],1)(1)", e(Value)),
    ("LAMBDA([A1],1)(1)", e(Value)),
    // 省ける引数の名前も、普通の引数と同じく名前の綴りでなければ断る
    ("LAMBDA(x,[TRUE],1)(1)", e(Value)),
    ("LAMBDA(x,[1],1)(1)", e(Value)),
    ("LAMBDA(x,[$A],1)(1)", e(Value)),
    // 誤り
    ("LAMBDA(x,x+1)", e(Calc)),
    ("LAMBDA(x,x+1)+1", e(Calc)),
    ("LAMBDA(x,x+1)(1,2)", e(Value)),
    ("LAMBDA(x,x,1)(1,2)", e(Value)),
    ("LAMBDA(x.y,1)(1)", e(Value)),
    ("LAMBDA(A1,1)(1)", e(Value)),
    ("NOTFN(1)", e(Value)),
    ("NOSUCH(1)", e(Name)),
    ("LET(v,5,v(1))", e(Value)),
  ]
  for c in cases {
    assert_eq(ev(c.0, env), c.1, msg=c.0)
  }
  // 共有の式としてずらすと、LAMBDA の本体の相対参照もずれる
  assert_eq(
    @formula.eval_value(@formula.parse("LAMBDA(x,x+A1)(1)"), env, shift=(1, 1)),
    n(101.0),
  )
}

///|
test "BYROW、BYCOL、MAP、REDUCE、SCAN、MAKEARRAY" {
  // 文書の例のデータ（A1:C2）は画像だけなので、1 から 6 を置く
  let env = env_of([
    ("A1", n(1.0)),
    ("B1", n(2.0)),
    ("C1", n(3.0)),
    ("A2", n(4.0)),
    ("B2", n(5.0)),
    ("C2", n(6.0)),
    ("E1", Bool(true)),
    ("E2", Bool(false)),
    ("F1", Bool(true)),
    ("F2", Bool(true)),
  ])
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    // 文書の例の式
    ("BYROW(A1:C2, LAMBDA(array, MAX(array)))", [[n(3.0)], [n(6.0)]]),
    ("BYCOL(A1:C2, LAMBDA(array, MAX(array)))", [[n(4.0), n(5.0), n(6.0)]]),
    (
      "MAP(A1:C2, LAMBDA(a, IF(a>4,a*a,a)))",
      [[n(1.0), n(2.0), n(3.0)], [n(4.0), n(25.0), n(36.0)]],
    ),
    ("MAP(E1:E2,F1:F2,LAMBDA(a,b,AND(a,b)))", [[Bool(true)], [Bool(false)]]),
    // 省ける引数を持つ関数も渡せる
    ("MAP(A1:B1,LAMBDA(a,[b],IF(ISOMITTED(b),a*10,a)))", [[n(10.0), n(20.0)]]),
    ("REDUCE(0,{1,2},LAMBDA(a,b,[c],a+b))", [[n(3.0)]]),
    // initial_value を省けば、最初の値を初めの値にする（1 + 2^2 + ... + 6^2）
    ("REDUCE(, A1:C2, LAMBDA(a,b,a+b^2))", [[n(91.0)]]),
    ("REDUCE(0, A1:C2, LAMBDA(a,b,a+b^2))", [[n(91.0)]]),
    ("REDUCE(1,{10,60,70},LAMBDA(a,b,IF(b>50,a*b,a)))", [[n(4200.0)]]),
    ("REDUCE(0,{1,2,3,4},LAMBDA(a,n,IF(ISEVEN(n),1+a, a)))", [[n(2.0)]]),
    // 積み上げた値は配列でもよい
    ("REDUCE(0,{1,2},LAMBDA(a,b,VSTACK(a,b)))", [[n(0.0)], [n(1.0)], [n(2.0)]]),
    (
      "SCAN(1, A1:C2, LAMBDA(a,b,a*b))",
      [[n(1.0), n(2.0), n(6.0)], [n(24.0), n(120.0), n(720.0)]],
    ),
    (
      "SCAN(\"\",{\"a\",\"b\";\"c\",\"d\"},LAMBDA(a,b,a&b))",
      [[t("a"), t("ab")], [t("abc"), t("abcd")]],
    ),
    (
      "MAKEARRAY(3,3,LAMBDA(r,c,r*c))",
      [
        [n(1.0), n(2.0), n(3.0)],
        [n(2.0), n(4.0), n(6.0)],
        [n(3.0), n(6.0), n(9.0)],
      ],
    ),
    // 誤り: LAMBDA が 1 つの値でないものを返す、LAMBDA が無い、引数の数が合わない、大きさが 1 未満
    ("BYROW(A1:C2, LAMBDA(r, r*2))", [[e(Calc)]]),
    ("BYROW(A1:C2)", [[e(Calc)]]),
    ("BYROW(A1:C2, 1)", [[e(Value)]]),
    ("MAP(A1:C2, LAMBDA(a,b,a))", [[e(Value)]]),
    ("MAKEARRAY(0,2,LAMBDA(r,c,1))", [[e(Value)]]),
    ("MAKEARRAY(\"x\",2,LAMBDA(r,c,1))", [[e(Value)]]),
  ]
  for c in cases {
    assert_eq(ev_rows(c.0, env), c.1, msg=c.0)
  }
}
