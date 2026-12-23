///|
/// 参照と環境の情報の関数（HYPERLINK、AREAS、TRIMRANGE、INFO）と PERCENTOF。

///|
/// refinfo.mbt の関数の仕様。
fn refinfo_specs() -> Array[FnSpec] {
  [
    // 根拠: HYPERLINK の文書「friendly_name を省けば link_location をセルに出す。friendly_name がエラーなら、そのエラーを出す」
    // （https://support.microsoft.com/en-us/office/hyperlink-function-333c7ce6-c5ae-4164-9c47-7de9b76f577f）。
    // FIXME: セルを押してリンクを開くのは画面の仕事で、まだ無い。値は表示の文字だけを返す
    spec("HYPERLINK", Documented(["link_location", "[friendly_name]"]), (
      args,
      ctx,
    ) => {
      let link = value_arg(args, 0, ctx)
      Scalar(if absent(args, 1) { link } else { value_arg(args, 1, ctx) })
    }),
    // 根拠: AREAS の文書「参照の中の範囲の数」と例「=AREAS((B2:D4,E5,F6:I9)) は 3」
    // （https://support.microsoft.com/en-us/office/areas-function-8392ba32-7a41-43b3-96b0-3695d2ec6152）。
    // FIXME: 参照でない値は #VALUE! にした（文書に無い）
    spec(
      "AREAS",
      Documented(["reference"]),
      (args, ctx) => {
        match eval(args[0], ctx) {
          Ref(_, _) => num(1.0)
          Refs(_, rs) => num(rs.length().to_double())
          Scalar(Error(e)) => raise Fail(e)
          _ => raise Fail(Value)
        }
      },
      position_args=All,
    ),
    // 根拠: TRIMRANGE の文書「範囲か配列の外側の空の行と列を除く。trim_rows と trim_cols は 0 が除かない、1 が先頭、
    // 2 が末尾、3（省略）が両方」（https://support.microsoft.com/en-us/office/trimrange-function-d7812248-3bc5-4c6b-901c-1afa9564f999）。
    // 参照を渡せば、除いた後の参照を返す。
    // FIXME: 文書はエラーの条件を書いていない。trim の値が 0 から 3 の外なら #VALUE!、全部が空なら #CALC! にした
    spec(
      "TRIMRANGE",
      Documented(["range", "[trim_rows]", "[trim_cols]"]),
      (args, ctx) => {
        let mode = (i : Int32) => {
          let m = if absent(args, i) {
            3
          } else {
            int_trunc(num_arg(args, i, ctx))
          }
          if m < 0 || m > 3 {
            raise Fail(Value)
          }
          m
        }
        let v = eval(args[0], ctx)
        trim_range(v, mode(1), mode(2), ctx)
      },
      prefix=Xlfn,
    ),
    // 根拠: PERCENTOF の文書「SUM(data_subset)/SUM(data_all) と同じ」
    // （https://support.microsoft.com/en-us/office/percentof-function-7c66da0a-ac30-45d0-bfc7-834a8bd7c962）
    spec("PERCENTOF", Documented(["data_subset", "data_all"]), (args, ctx) => {
      let part = sum_of(numbers_of([args[0]], ctx))
      let all = sum_of(numbers_of([args[1]], ctx))
      if all == 0.0 {
        raise Fail(Div0)
      }
      num(part / all)
    }),
    // 根拠: INFO の文書の type_text の表と「memavail、memused、totmem は #N/A」
    // （https://support.microsoft.com/en-us/office/info-function-725f259a-0e4b-49b3-8b52-58815c69acae）。
    // xcel はブックを 1 つだけ開き、OS と版を式に見せないので、次の値は Excel と違う。numfile は開いているブックのシートの数、
    // recalc は常に "Automatic"、osversion、release、system は "xcel"、origin は "$A:$A$1"、directory は #N/A。
    // FIXME: 表に無い type_text は #VALUE! にした（文書に無い）
    spec(
      "INFO",
      Documented(["type_text"]),
      (args, ctx) => {
        match text_arg(args, 0, ctx).to_lower() {
          "numfile" => num((ctx.env.sheet_names)().length().to_double())
          "recalc" => Scalar(Text("Automatic"))
          "osversion" | "release" | "system" => Scalar(Text("xcel"))
          "origin" => Scalar(Text("$A:$A$1"))
          "directory" | "memavail" | "memused" | "totmem" => raise Fail(NA)
          _ => raise Fail(Value)
        }
      },
      volatility=Always,
    ),
  ]
}

///|
/// TRIMRANGE の本体。参照は除いた後の参照に、ほかは配列にする。全部が空なら #CALC!。
fn trim_range(
  v : Val,
  rows_mode : Int32,
  cols_mode : Int32,
  ctx : Ctx,
) -> Val raise Fail {
  let g = grid(v, ctx)
  guard trim_bounds(g, rows_mode, cols_mode) is Some((r0, r1, c0, c1)) else {
    raise Fail(Calc)
  }
  match v {
    Ref(s, r) =>
      Ref(s, {
        start: { row: r.start.row + r0, col: r.start.col + c0, },
        end: { row: r.start.row + r1, col: r.start.col + c1, },
      })
    _ =>
      Arr(g[r0:r1 + 1].iter().map(row => row[c0:c1 + 1].to_owned()).collect())
  }
}

///|
/// 表の外側の空の行と列を除いた範囲（行の始めと終わり、列の始めと終わり、どれも両端を含む）。mode は 1 が先頭、2 が末尾、
/// 3 が両方を除く。全部が空なら None。
fn trim_bounds(
  g : Array[Array[@core.Value]],
  rows_mode : Int32,
  cols_mode : Int32,
) -> (Int32, Int32, Int32, Int32)? {
  let rows = g.length()
  let cols = if rows == 0 { 0 } else { g[0].length() }
  let filled = (r : Int32, c : Int32) => !(g[r][c] is Empty)
  let row_used = (r : Int32) => (0).until(cols).any(c => filled(r, c))
  let col_used = (c : Int32) => (0).until(rows).any(r => filled(r, c))
  guard (0).until(rows).any(row_used) else { return None }
  let mut r0 = 0
  let mut r1 = rows - 1
  let mut c0 = 0
  let mut c1 = cols - 1
  if rows_mode % 2 == 1 {
    while !row_used(r0) {
      r0 += 1
    }
  }
  if rows_mode >= 2 {
    while !row_used(r1) {
      r1 -= 1
    }
  }
  if cols_mode % 2 == 1 {
    while !col_used(c0) {
      c0 += 1
    }
  }
  if cols_mode >= 2 {
    while !col_used(c1) {
      c1 -= 1
    }
  }
  Some((r0, r1, c0, c1))
}

///|
/// 式のいちばん外が HYPERLINK の呼び出し（括弧は外す）で引数の数が合えば、その引数。
/// hyperlink_target と is_hyperlink が同じ見分け方を通るよう、ここだけで決める。
fn hyperlink_args(e : Expr) -> Array[Expr]? {
  match e {
    Paren(inner) => hyperlink_args(inner)
    Call("HYPERLINK", args) if args.length() is (1 | 2) => Some(args)
    _ => None
  }
}

///|
/// 式のいちばん外が HYPERLINK の呼び出しか。行き先は評価しないので、計算の無い所（xcel check）でも使える。
/// 行き先が空かエラーの式も真（hyperlink_target は None）。
pub fn is_hyperlink(e : Expr) -> Bool {
  hyperlink_args(e) is Some(_)
}

///|
/// HYPERLINK の式のセルの行き先（link_location）。式のいちばん外が HYPERLINK の呼び出しなら、第 1 引数を
/// env のセルで評価した文字を返す。ほかの式、行き先が空かエラーの式、引数の数が合わない式は None。
/// 画面が ⌘-クリックしたセルのリンクを開くのに使う（開いてよい行き先かは @view.link_target が決める）。
/// FIXME: IF などの中の HYPERLINK（Excel は、値が HYPERLINK から来ればリンクとして開く）は見ない。
/// Excel の「リンクの挿入」で付くリンク（xlsx の `<hyperlinks>` の部品）は式でないので見ない（@view.cell_link が部品を見る）
pub fn hyperlink_target(e : Expr, env : Env) -> String? {
  guard hyperlink_args(e) is Some(args) else { return None }
  let ctx = Ctx::top(env)
  let link = to_text(scalar(eval(args[0], ctx), ctx)) catch {
    Fail(_) | Lift(_, _) => return None
  }
  if link == "" {
    None
  } else {
    Some(link)
  }
}
