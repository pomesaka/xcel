///|
/// 式の中の、まだ実装していない関数の名前（出た順、重複なし）。
/// 評価するとこれらは #NAME? になり、Excel が知らない関数に返す #NAME? と見分けがつかない。
/// 呼ぶ側は、これが空でない式を評価せず、xlsx に保存された値を残す。
/// LET と LAMBDA が束縛した名前で呼ぶ関数は入らない。名前の管理に置いた LAMBDA を呼ぶ関数は入るので、
/// 呼ぶ側（calc）が、ブックの定義された名前で引けた名前を除く。
pub fn Expr::unimplemented_functions(self : Expr) -> Array[String] {
  let out : Array[String] = []
  self.each_free_name([], _ => (), calls=name => {
    if implemented_spec(name) is None && !out.contains(name) {
      out.push(name)
    }
  })
  out
}

///|
/// 関数を呼ぶ。名前は大文字で来る（束縛した名前で呼ぶ `_xlpm.f(3)` は書かれた綴り）。
/// 囲む LET と LAMBDA が束縛した名前、組み込みの関数、定義された名前の順に引く。どれでもなければ #NAME?。
fn call(name : String, args : Array[Expr], ctx : Ctx) -> Val {
  call_once(name, args, { ..ctx, callee: implemented_spec(name), })
}

///|
/// call の本体。名前の引き方は call のとおり。
fn invoke(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  match bound_value(ctx, name) {
    Some(v) => apply_val(v, args, ctx)
    None =>
      match implemented_spec(name) {
        Some({ body: Native(f), params, .. }) => {
          if params.arity() is Some((min, max)) {
            check_argc(args, min, max)
          }
          f(args, ctx)
        }
        _ => call_defined(name, args, ctx)
      }
  }
}

///|
/// 関数を呼び、持ち上げの合図（Lift）を受けて、持ち上げて呼び直す（call_lifted）。
fn call_once(name : String, args : Array[Expr], ctx : Ctx) -> Val {
  invoke(name, args, ctx) catch {
    Fail(e) => Scalar(Error(e))
    Lift(e, v) =>
      match args.search_by(a => physical_equal(a, e)) {
        Some(i) => call_lifted(name, args, ctx, i, v)
        // FIXME: 合図は scalar に args[i] を渡した所からしか来ないので、ここには来ない。来れば持ち上げの誤り
        None => Scalar(Error(Value))
      }
  }
}

///|
/// 持ち上げ。関数を要素ごとに呼んで配列で返す。first は合図を出した引数の番号、v はその値。
/// 引数は要素の数だけ評価し直さない。合図の後に、省いた引数のほかを 1 度評価する（合図の前に関数が読んだ引数は、
/// それで 2 度になる）。要素ごとの呼び出しでは、引数を
/// 構文解析が作らない綴りの名前（lift_slot）に置き換え、その名前に値を束縛する。持ち上げた引数にはその要素を、
/// ほかの引数には評価した値（範囲は範囲のまま）を束縛する。
/// 形は演算子（lift2）と同じ決まりで、1 行か 1 列の並びは広げ、合わない所は #N/A。要素の呼び出しの中で別の
/// 引数が合図を出せば、その引数を加えて全部をやり直す。要素ごとの結果が範囲か配列なら、結果の形を広げ、
/// その要素の位置の値を同じ決まりで選ぶ（lift_elements。`CHOOSE({1,2},A1:A3,B1:B3)` は 3 行 2 列、
/// `IF(A1:A3>0,B1:B3)` は行ごとに B の同じ行）。
/// FIXME: 要素ごとに形の違う配列を返す関数（`SEQUENCE({2,3})`）の Excel の値は確かめていない。上の決まりで選んでいる。
/// FIXME: 配列を返す関数の 1 つの値の引数に配列を渡した式で、公開のテストのブック（formulas の test.xlsx）の保存値が
/// 持ち上げと合わないものがある（MAKEARRAY の rows に範囲で #VALUE!、TAKE の columns に配列で左上の値の結果）。
/// 同じブックの TOROW と TEXTSPLIT は持ち上げで合う。決まりが分からないので、まだ持ち上げている
/// 合図の前に読んだ引数がエラー値なら、配列でなく 1 つのエラー値になる（`ROUND(1/0,{1,2})` は ROUND が先に読む
/// number で #DIV/0! を投げる）。Excel の値は確かめていない
fn call_lifted(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
  first : Int32,
  v : Val,
) -> Val {
  let ctx = if ctx.grids is None {
    { ..ctx, grids: Some(Map([])), }
  } else {
    ctx
  }
  let vals : Array[Val?] = args.mapi((k, a) => {
    if k == first {
      Some(v)
    } else if a is Missing {
      None
    } else {
      Some(eval(a, ctx))
    }
  })
  let given = args.mapi((k, a) => {
    if vals[k] is Some(_) {
      Name(lift_slot(k))
    } else {
      a
    }
  })
  for lifted = [(first, lift_rows(v, ctx))] {
    match lift_elements(name, given, vals, lifted, ctx) {
      Ok(out) => break Arr(out)
      Err((k, v)) => continue [..lifted, (k, lift_rows(v, ctx))]
    }
  }
}

///|
/// 持ち上げで k 番目の引数に束縛する名前。`\u{1}` は構文解析が名前に読まないので、式に書いた名前と重ならない。
fn lift_slot(k : Int32) -> String {
  "\u{1}lift\{k}"
}

///|
/// 持ち上げる値の並び。
fn lift_rows(v : Val, ctx : Ctx) -> Array[Array[@core.Value]] {
  match v {
    Ref(s, r) => materialize(ctx, s, r)
    _ => to_rows(v)
  }
}

///|
/// call_lifted の要素ごとの呼び出し。別の引数が合図を出せば、その番号と値を Err で返す。
/// 結果の形は、持ち上げた並びと要素ごとの結果の並びの、行と列の数の大きいほう。(i, j) の値は、(i, j) を
/// 持ち上げた並びに広げた位置の要素で呼んだ結果を、さらに (i, j) に広げた値。どちらかで広げられなければ #N/A。
fn lift_elements(
  name : String,
  given : Array[Expr],
  vals : Array[Val?],
  lifted : Array[(Int32, Array[Array[@core.Value]])],
  ctx : Ctx,
) -> Result[Array[Array[@core.Value]], (Int32, Val)] {
  let lh = lifted.fold(init=1, (m, l) => @cmp.maximum(m, l.1.length()))
  let lw = lifted.fold(init=1, (m, l) => @cmp.maximum(m, l.1[0].length()))
  // 要素ごとの結果。持ち上げた並びの大きさが合わない位置は None
  let results : Array[Array[Array[Array[@core.Value]]?]] = []
  let mut h = lh
  let mut w = lw
  for i = 0; i < lh; i = i + 1 {
    let row = []
    for j = 0; j < lw; j = j + 1 {
      let locals = ctx.locals.copy()
      let mut fits = true
      for k = 0; k < vals.length(); k = k + 1 {
        guard vals[k] is Some(v) else { continue }
        let bound = match lifted.search_by(l => l.0 == k) {
          Some(l) =>
            match broadcast(lifted[l].1, i, j) {
              Some(x) => Val::Scalar(x)
              None => {
                fits = false
                break
              }
            }
          None => v
        }
        locals.push((lift_slot(k), Bound(bound)))
      }
      if !fits {
        row.push(None)
        continue
      }
      let ectx = { ..ctx, locals, }
      let v = invoke(name, given, ectx) catch {
        Fail(e) => Scalar(Error(e))
        Lift(e, v) =>
          match given.search_by(a => physical_equal(a, e)) {
            Some(k) if !lifted.iter().any(l => l.0 == k) => return Err((k, v))
            // FIXME: 持ち上げた引数には 1 つの値を束縛したので、合図は来ない。来れば持ち上げの誤り
            _ => Scalar(Error(Value))
          }
      }
      let rows = to_rows(operand(v, ectx))
      h = @cmp.maximum(h, rows.length())
      w = @cmp.maximum(w, rows[0].length())
      row.push(Some(rows))
    }
    results.push(row)
  }
  Ok(
    Array::makei(h, i => {
      Array::makei(w, j => {
        match broadcast(results, i, j) {
          Some(Some(rows)) => broadcast(rows, i, j).unwrap_or(Error(NA))
          _ => Error(NA)
        }
      })
    }),
  )
}

///|
fn num(x : Double) -> Val raise Fail {
  Scalar(Number(finite(x)))
}

///|
/// funcs.mbt の関数の仕様。
fn core_specs() -> Array[FnSpec] {
  [
    // 論理
    spec(
      "IF",
      Documented(["logical_test", "value_if_true", "[value_if_false]"]),
      Native((args, ctx) => fn_if(args, ctx)),
    ),
    spec(
      "IFERROR",
      Documented(["value", "value_if_error"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let v = eval(args[0], ctx)
        lift_many(v, args[0], ctx)
        match operand(v, ctx) {
          Scalar(Error(_)) => eval(args[1], ctx)
          _ => v
        }
      }),
    ),
    spec(
      "IFNA",
      Documented(["value", "value_if_na"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let v = eval(args[0], ctx)
        lift_many(v, args[0], ctx)
        match operand(v, ctx) {
          Scalar(Error(NA)) => eval(args[1], ctx)
          _ => v
        }
      }),
      prefix=Xlfn,
    ),
    spec(
      "AND",
      Documented(["logical1", "[logical2]", "..."]),
      Native((args, ctx) => fn_logical(And, args, ctx)),
    ),
    spec(
      "OR",
      Documented(["logical1", "[logical2]", "..."]),
      Native((args, ctx) => fn_logical(Or, args, ctx)),
    ),
    spec(
      "XOR",
      Documented(["logical1", "[logical2]", "..."]),
      Native((args, ctx) => fn_logical(Xor, args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "IFS",
      Documented([
        "logical_test1", "value_if_true1", "[logical_test2]", "[value_if_true2]",
        "...",
      ]),
      Native((args, ctx) => fn_ifs(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "SWITCH",
      Documented([
        "expression", "value1", "result1", "[default or value2]", "[result2]", "...",
      ]),
      Native((args, ctx) => fn_switch(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "NOT",
      Documented(["logical"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        Scalar(Bool(!bool_arg(args, 0, ctx)))
      }),
    ),
    spec("TRUE", Documented([]), Native((_, _) => Scalar(Bool(true)))),
    spec("FALSE", Documented([]), Native((_, _) => Scalar(Bool(false)))),
    // 情報
    spec(
      "ISNUMBER",
      Documented(["value"]),
      Native((args, ctx) => is_fn(args, ctx, v => v is Number(_))),
    ),
    spec(
      "ISTEXT",
      Documented(["value"]),
      Native((args, ctx) => is_fn(args, ctx, v => v is Text(_))),
    ),
    spec(
      "ISBLANK",
      Documented(["value"]),
      Native((args, ctx) => is_fn(args, ctx, v => v is Empty)),
    ),
    spec(
      "ISERROR",
      Documented(["value"]),
      Native((args, ctx) => is_fn(args, ctx, v => v is Error(_))),
    ),
    spec(
      "ISNA",
      Documented(["value"]),
      Native((args, ctx) => is_fn(args, ctx, v => v is Error(NA))),
    ),
    spec(
      "ISLOGICAL",
      Documented(["value"]),
      Native((args, ctx) => is_fn(args, ctx, v => v is Bool(_))),
    ),
    spec("NA", Documented([]), Native((_, _) => Scalar(Error(NA)))),
    spec(
      "CELL",
      Documented(["info_type", "[reference]"]),
      Native((args, ctx) => fn_cell(args, ctx)),
      volatility=Always,
      position_args=CellInfo,
      varies_by_cell=true,
    ),
    // 集計
    spec(
      "SUM",
      Documented(["number1", "[number2]", "..."]),
      Native((args, ctx) => {
        let mut s = 0.0
        each_number(args, ctx, n => s += n)
        num(s)
      }),
      accepts_3d=true,
    ),
    spec(
      "AVERAGE",
      Documented(["number1", "[number2]", "..."]),
      Native((args, ctx) => {
        let mut s = 0.0
        let mut n = 0
        each_number(args, ctx, x => {
          s += x
          n += 1
        })
        if n == 0 {
          raise Fail(Div0)
        }
        num(s / n.to_double())
      }),
      accepts_3d=true,
    ),
    spec(
      "MIN",
      Documented(["number1", "[number2]", "..."]),
      by_name("MIN", impl_min),
      accepts_3d=true,
    ),
    spec(
      "MAX",
      Documented(["number1", "[number2]", "..."]),
      by_name("MAX", impl_min),
      accepts_3d=true,
    ),
    spec(
      "COUNT",
      Documented(["value1", "[value2]", "..."]),
      Native((args, ctx) => {
        let mut n = 0
        // 根拠: COUNT の文書「直接の引数の論理値と数値を表す文字列は数え、配列と参照の中では数値だけを数える」
        // （https://support.microsoft.com/en-us/office/count-function-a59cd7fc-b623-4d93-87a4-d23bf411294c）
        each_item(args, 0, ctx, (v, from_ref) => {
          match v {
            Number(_) => n += 1
            Bool(_) if !from_ref => n += 1
            Text(s) if !from_ref && text_to_number(s, ctx.env) is Some(_) =>
              n += 1
            _ => ()
          }
        })
        num(n.to_double())
      }),
      accepts_3d=true,
    ),
    spec(
      "COUNTA",
      Documented(["value1", "[value2]", "..."]),
      Native((args, ctx) => {
        let mut n = 0
        // 根拠: COUNTA の文書「エラー値と空の文字列を含め、空でないセルを数える」
        // （https://support.microsoft.com/en-us/office/counta-function-7dc98875-d5c1-46f1-9a82-53f3219e2509）
        each_item(args, 0, ctx, (v, _) => if !(v is Empty) { n += 1 })
        num(n.to_double())
      }),
      accepts_3d=true,
    ),
    spec(
      "COUNTBLANK",
      Documented(["range"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let (s, r) = ref_arg(args, 0, ctx)
        let total = (r.end.row - r.start.row + 1).to_double() *
          (r.end.col - r.start.col + 1).to_double()
        // シートの大きさの外は空なので、中で空でないものを数えて引く
        let c = clip(ctx, s, r)
        let mut filled = 0.0
        for i = c.start.row; i <= c.end.row; i = i + 1 {
          for j = c.start.col; j <= c.end.col; j = j + 1 {
            match cell_value(ctx, s, { row: i, col: j, }) {
              Empty | Text("") => ()
              _ => filled += 1.0
            }
          }
        }
        num(total - filled)
      }),
    ),
    spec(
      "COUNTIF",
      Documented(["range", "criteria"]),
      by_name("COUNTIF", impl_countif),
    ),
    spec(
      "COUNTIFS",
      Documented([
        "criteria_range1", "criteria1", "[criteria_range2]", "[criteria2]", "...",
      ]),
      by_name("COUNTIFS", impl_countif),
    ),
    spec(
      "SUMIF",
      Documented(["range", "criteria", "[sum_range]"]),
      by_name("SUMIF", impl_sumif),
    ),
    spec(
      "AVERAGEIF",
      Documented(["range", "criteria", "[average_range]"]),
      by_name("AVERAGEIF", impl_sumif),
    ),
    spec(
      "SUMIFS",
      Documented([
        "sum_range", "criteria_range1", "criteria1", "[criteria_range2]", "[criteria2]",
        "...",
      ]),
      by_name("SUMIFS", impl_sumifs),
    ),
    spec(
      "AVERAGEIFS",
      Documented([
        "average_range", "criteria_range1", "criteria1", "[criteria_range2]", "[criteria2]",
        "...",
      ]),
      by_name("AVERAGEIFS", impl_sumifs),
    ),
    spec(
      "MAXIFS",
      Documented([
        "max_range", "criteria_range1", "criteria1", "[criteria_range2]", "[criteria2]",
        "...",
      ]),
      by_name("MAXIFS", impl_maxifs),
      prefix=Xlfn,
    ),
    spec(
      "MINIFS",
      Documented([
        "min_range", "criteria_range1", "criteria1", "[criteria_range2]", "[criteria2]",
        "...",
      ]),
      by_name("MINIFS", impl_maxifs),
      prefix=Xlfn,
    ),
    spec(
      "MEDIAN",
      Documented(["number1", "[number2]", "..."]),
      Native((args, ctx) => fn_median(args, ctx)),
    ),
    spec(
      "SEQUENCE",
      Documented(["rows", "[columns]", "[start]", "[step]"]),
      Native((args, ctx) => fn_sequence(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "UNIQUE",
      Documented(["array", "[by_col]", "[exactly_once]"]),
      Native((args, ctx) => fn_unique(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "FILTER",
      Documented(["array", "include", "[if_empty]"]),
      Native((args, ctx) => fn_filter(args, ctx)),
      prefix=Xlws,
    ),
    spec(
      "SORT",
      Documented(["array", "[sort_index]", "[sort_order]", "[by_col]"]),
      Native((args, ctx) => fn_sort(args, ctx)),
      prefix=Xlws,
    ),
    spec(
      "SORTBY",
      Documented([
        "array", "by_array1", "[sort_order1]", "[by_array2]", "[sort_order2]", "...",
      ]),
      Native((args, ctx) => fn_sortby(args, ctx)),
      prefix=Xlfn,
    ),
    spec("LARGE", Documented(["array", "k"]), by_name("LARGE", impl_large)),
    spec("SMALL", Documented(["array", "k"]), by_name("SMALL", impl_large)),
    spec(
      "RANK.EQ",
      Documented(["number", "ref", "[order]"]),
      Native((args, ctx) => fn_rank(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "PRODUCT",
      Documented(["number1", "[number2]", "..."]),
      Native((args, ctx) => fn_product(args, ctx)),
      accepts_3d=true,
    ),
    spec(
      "SUMPRODUCT",
      Documented(["array1", "[array2]", "[array3]", "..."]),
      Native((args, ctx) => fn_sumproduct(args, ctx)),
    ),
    // 数
    spec(
      "ABS",
      Documented(["number"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        num(num_arg(args, 0, ctx).abs())
      }),
    ),
    spec(
      "INT",
      Documented(["number"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        num(num_arg(args, 0, ctx).floor())
      }),
    ),
    spec(
      "MOD",
      Documented(["number", "divisor"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let n = num_arg(args, 0, ctx)
        let d = num_arg(args, 1, ctx)
        if d == 0.0 {
          raise Fail(Div0)
        }
        // 結果の符号は除数に合わせる
        num(n - d * (n / d).floor())
      }),
    ),
    spec(
      "SQRT",
      Documented(["number"]),
      Native((args, ctx) => {
        // 根拠: SQRT の文書「負の数なら #NUM!」
        // （https://support.microsoft.com/en-us/office/sqrt-function-654975c2-05c4-4831-9a24-2c65e4040fdf）
        check_argc(args, 1, 1)
        let x = num_arg(args, 0, ctx)
        if x < 0.0 {
          raise Fail(Num)
        }
        num(x.sqrt())
      }),
    ),
    spec(
      "POWER",
      Documented(["number", "power"]),
      Native((args, ctx) => {
        // ^ の演算子と同じ（0 の 0 乗は #NUM!、0 の負の乗は #DIV/0!）
        check_argc(args, 2, 2)
        num(power(num_arg(args, 0, ctx), num_arg(args, 1, ctx)))
      }),
    ),
    spec(
      "CEILING.MATH",
      Documented(["number", "[significance]", "[mode]"]),
      by_name("CEILING.MATH", impl_ceiling_math),
      prefix=Xlfn,
    ),
    spec(
      "FLOOR.MATH",
      Documented(["number", "[significance]", "[mode]"]),
      by_name("FLOOR.MATH", impl_ceiling_math),
      prefix=Xlfn,
    ),
    spec(
      "MROUND",
      Documented(["number", "multiple"]),
      Native((args, ctx) => fn_mround(args, ctx)),
      toolpak=true,
    ),
    spec(
      "ISEVEN",
      Documented(["value"]),
      by_name("ISEVEN", impl_iseven),
      toolpak=true,
    ),
    spec(
      "ISODD",
      Documented(["value"]),
      by_name("ISODD", impl_iseven),
      toolpak=true,
    ),
    spec(
      "ROUND",
      Documented(["number", "num_digits"]),
      by_name("ROUND", impl_round),
    ),
    spec(
      "ROUNDUP",
      Documented(["number", "num_digits"]),
      by_name("ROUNDUP", impl_round),
    ),
    spec(
      "ROUNDDOWN",
      Documented(["number", "num_digits"]),
      by_name("ROUNDDOWN", impl_round),
    ),
    // 文字列
    spec(
      "LEN",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        num(text_arg(args, 0, ctx).length().to_double())
      }),
    ),
    spec(
      "LEFT",
      Documented(["text", "[num_chars]"]),
      by_name("LEFT", impl_left),
    ),
    spec(
      "RIGHT",
      Documented(["text", "[num_chars]"]),
      by_name("RIGHT", impl_left),
    ),
    spec(
      "MID",
      Documented(["text", "start_num", "num_chars"]),
      Native(impl_mid),
    ),
    spec(
      "UPPER",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        Scalar(Text(text_arg(args, 0, ctx).to_upper()))
      }),
    ),
    spec(
      "LOWER",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        Scalar(Text(text_arg(args, 0, ctx).to_lower()))
      }),
    ),
    spec(
      "TRIM",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let words = text_arg(args, 0, ctx)
          .split(" ")
          .filter(w => w.length() > 0)
          .map(w => w.to_owned())
          .collect()
        Scalar(Text(words.join(" ")))
      }),
    ),
    spec(
      "CONCATENATE",
      Documented(["text1", "[text2]", "..."]),
      by_name("CONCATENATE", impl_concatenate),
    ),
    spec(
      "CONCAT",
      Documented(["text1", "[text2]", "..."]),
      by_name("CONCAT", impl_concatenate),
      prefix=Xlfn,
    ),
    spec(
      "TEXTJOIN",
      Documented(["delimiter", "ignore_empty", "text1", "[text2]", "..."]),
      Native((args, ctx) => fn_textjoin(args, ctx)),
      prefix=Xlfn,
    ),
    spec("FIND", Unchecked, by_name("FIND", impl_find)),
    spec(
      "SEARCH",
      Documented(["find_text", "within_text", "[start_num]"]),
      by_name("SEARCH", impl_find),
    ),
    spec(
      "SUBSTITUTE",
      Documented(["text", "old_text", "new_text", "[instance_num]"]),
      Native((args, ctx) => fn_substitute(args, ctx)),
    ),
    spec(
      "TEXT",
      Documented(["value", "format_text"]),
      Native((args, ctx) => fn_text(args, ctx)),
    ),
    spec(
      "PROPER",
      Documented(["text"]),
      Native((args, ctx) => fn_proper(args, ctx)),
    ),
    spec(
      "REPT",
      Documented(["text", "number_times"]),
      Native((args, ctx) => fn_rept(args, ctx)),
    ),
    spec(
      "EXACT",
      Documented(["text1", "text2"]),
      Native((args, ctx) => fn_exact(args, ctx)),
    ),
    spec(
      "VALUE",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        match value_arg(args, 0, ctx) {
          Text(s) =>
            match text_to_number(s, ctx.env) {
              Some(n) => num(n)
              None => raise Fail(Value)
            }
          // 論理値は #VALUE!。根拠は Excel が保存した値（TRUE と FALSE のセルを渡した VALUE が #VALUE!）。
          // FIXME: 直に TRUE と書いたときも同じにした。直の引数の保存値は確かめていない
          Bool(_) => raise Fail(Value)
          v => num(to_number(v, ctx))
        }
      }),
    ),
    // 日付
    spec(
      "TODAY",
      Documented([]),
      Native((args, ctx) => {
        check_argc(args, 0, 0)
        date_result(ctx.env.today.to_double(), ctx)
      }),
      volatility=Always,
    ),
    spec(
      "NOW",
      Documented([]),
      Native((args, ctx) => {
        // 根拠: NOW の文書「今の日付と時刻のシリアル値を返す。小数部が時刻」
        // （https://support.microsoft.com/en-us/office/now-function-3337fd29-145a-4347-b2e6-20c904739c46）
        check_argc(args, 0, 0)
        date_result(ctx.env.now, ctx)
      }),
      volatility=Always,
    ),
    spec(
      "DATE",
      Documented(["year", "month", "day"]),
      Native((args, ctx) => fn_date(args, ctx)),
    ),
    spec("YEAR", Documented(["serial_number"]), by_name("YEAR", impl_year)),
    spec("MONTH", Documented(["serial_number"]), by_name("MONTH", impl_year)),
    spec("DAY", Documented(["serial_number"]), by_name("DAY", impl_year)),
    spec(
      "WEEKDAY",
      Documented(["serial_number", "[return_type]"]),
      Native((args, ctx) => fn_weekday(args, ctx)),
    ),
    spec(
      "EOMONTH",
      Documented(["start_date", "months"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let s = date_serial_arg(args, 0, ctx)
        let m = int_trunc(num_arg(args, 1, ctx))
        match @core.end_of_month(s, m) {
          Some(r) => date_result(r.to_double(), ctx)
          None => raise Fail(Num)
        }
      }),
      toolpak=true,
    ),
    spec(
      "EDATE",
      Documented(["start_date", "months"]),
      Native((args, ctx) => {
        // 根拠: EDATE の文書「months が整数でなければ切り捨てる」
        // （https://support.microsoft.com/en-us/office/edate-function-3c920eb2-6e66-44e7-a1f5-753ae47ee4f5）
        check_argc(args, 2, 2)
        let s = date_serial_arg(args, 0, ctx)
        let m = int_trunc(num_arg(args, 1, ctx))
        match @core.add_months(s, m) {
          Some(r) => date_result(r.to_double(), ctx)
          None => raise Fail(Num)
        }
      }),
      toolpak=true,
    ),
    spec(
      "DATEDIF",
      Documented(["start_date", "end_date", "unit"]),
      Native((args, ctx) => fn_datedif(args, ctx)),
    ),
    spec(
      "DAYS",
      Documented(["end_date", "start_date"]),
      Native((args, ctx) => fn_days(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "TIME",
      Documented(["hour", "minute", "second"]),
      Native((args, ctx) => fn_time(args, ctx)),
    ),
    spec("HOUR", Documented(["serial_number"]), by_name("HOUR", impl_hour)),
    spec("MINUTE", Documented(["serial_number"]), by_name("MINUTE", impl_hour)),
    spec("SECOND", Documented(["serial_number"]), by_name("SECOND", impl_hour)),
    spec(
      "NETWORKDAYS",
      Documented(["start_date", "end_date", "[holidays]"]),
      Native((args, ctx) => {
        check_argc(args, 2, 3)
        networkdays(args, ctx, weekend_mask(None), 2)
      }),
      toolpak=true,
    ),
    spec(
      "NETWORKDAYS.INTL",
      Documented(["start_date", "end_date", "[weekend]", "[holidays]"]),
      Native((args, ctx) => {
        check_argc(args, 2, 4)
        networkdays(args, ctx, weekend_arg(args, 2, ctx, on_error=Value), 3)
      }),
      prefix=Xlfn,
    ),
    spec(
      "WORKDAY",
      Documented(["start_date", "days", "[holidays]"]),
      Native((args, ctx) => {
        check_argc(args, 2, 3)
        workday(args, ctx, weekend_mask(None), 2)
      }),
      toolpak=true,
    ),
    spec(
      "WORKDAY.INTL",
      Documented(["start_date", "days", "[weekend]", "[holidays]"]),
      Native((args, ctx) => {
        check_argc(args, 2, 4)
        workday(args, ctx, weekend_arg(args, 2, ctx, on_error=Num), 3)
      }),
      prefix=Xlfn,
    ),
    spec(
      "DATEVALUE",
      Documented(["date_text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        match value_arg(args, 0, ctx) {
          Text(s) =>
            match parse_datetime_text(s.trim(chars=" ").to_owned(), ctx.env) {
              Some(x) if x >= 1.0 => num(x.floor())
              _ => raise Fail(Value)
            }
          _ => raise Fail(Value)
        }
      }),
    ),
    // 参照と検索
    spec(
      "ROW",
      Documented(["[reference]"]),
      by_name("ROW", impl_row),
      position_args=All,
      varies_by_cell=true,
    ),
    spec(
      "COLUMN",
      Documented(["[reference]"]),
      by_name("COLUMN", impl_row),
      position_args=All,
      varies_by_cell=true,
    ),
    spec(
      "ROWS",
      Documented(["array"]),
      by_name("ROWS", impl_rows),
      position_args=All,
    ),
    spec(
      "COLUMNS",
      Documented(["array"]),
      by_name("COLUMNS", impl_rows),
      position_args=All,
    ),
    spec(
      "OFFSET",
      Documented(["reference", "rows", "cols", "[height]", "[width]"]),
      Native((args, ctx) => fn_offset(args, ctx)),
      volatility=ExcelOnly,
      returns_ref=true,
      position_args=First,
    ),
    spec(
      "ANCHORARRAY",
      Unchecked,
      Native((args, ctx) => fn_anchorarray(args, ctx)),
      prefix=Xlfn,
      returns_ref=true,
    ),
    // Google スプレッドシートの書き出しは、Excel に無い関数の式を IFERROR(__xludf.DUMMYFUNCTION("元の式"), 値) で包む。
    // Excel はこの関数を知らないので #NAME? になり、IFERROR が書き出した値を返す。引数は読まない
    spec(
      "DUMMYFUNCTION",
      Unchecked,
      Native((_, _) => raise Fail(Name)),
      prefix=Xludf,
    ),
    spec(
      "LET",
      Documented([
        "name1", "name_value1", "calculation_or_name2", "[name_value2]", "[calculation_or_name3]",
        "...",
      ]),
      Native((args, ctx) => fn_let(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "LAMBDA",
      Unchecked,
      Native((args, ctx) => fn_lambda(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "ISOMITTED",
      Documented(["argument"]),
      Native((args, ctx) => fn_isomitted(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "BYROW",
      // 文書の Syntax は lambda(row) を省けると書かないが、同じ頁が「LAMBDA を渡さなければ #CALC」と書くので、省けるとする
      // （https://support.microsoft.com/en-us/excel/functions/byrow-function、2026-12-07 に読んだ）
      Documented(["array", "[lambda(row)]"]),
      by_name("BYROW", impl_byrow),
      prefix=Xlfn,
    ),
    spec(
      "BYCOL",
      // 文書の Syntax は lambda(column) を省けると書かないが、同じ頁が「LAMBDA を渡さなければ #CALC」と書くので、省けるとする
      // （https://support.microsoft.com/en-us/excel/functions/bycol-function、2026-12-07 に読んだ）
      Documented(["array", "[lambda(column)]"]),
      by_name("BYCOL", impl_byrow),
      prefix=Xlfn,
    ),
    spec(
      "MAP",
      Documented(["array1", "lambda_or_array<#>", "..."]),
      Native((args, ctx) => fn_map(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "REDUCE",
      Documented(["[initial_value]", "array", "lambda"]),
      Native((args, ctx) => fn_reduce(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "SCAN",
      Documented([
        "[initial_value]", "array", "lambda(accumulator, value, body)",
      ]),
      Native((args, ctx) => fn_scan(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "MAKEARRAY",
      Documented(["rows", "cols", "lambda(row, col)"]),
      Native((args, ctx) => fn_makearray(args, ctx)),
      prefix=Xlfn,
    ),
    // 配列の形を変える
    spec(
      "VSTACK",
      Documented(["array1", "[array2]", "..."]),
      by_name("VSTACK", impl_vstack),
      prefix=Xlfn,
      accepts_3d=true,
    ),
    spec(
      "HSTACK",
      Documented(["array1", "[array2]", "..."]),
      by_name("HSTACK", impl_vstack),
      prefix=Xlfn,
      accepts_3d=true,
    ),
    spec(
      "TAKE",
      Documented(["array", "rows", "[columns]"]),
      by_name("TAKE", impl_take),
      prefix=Xlfn,
    ),
    spec(
      "DROP",
      Documented(["array", "rows", "[columns]"]),
      by_name("DROP", impl_take),
      prefix=Xlfn,
    ),
    spec(
      "CHOOSEROWS",
      Documented(["array", "row_num1", "[row_num2]", "..."]),
      by_name("CHOOSEROWS", impl_chooserows),
      prefix=Xlfn,
    ),
    spec(
      "CHOOSECOLS",
      Documented(["array", "col_num1", "[col_num2]", "..."]),
      by_name("CHOOSECOLS", impl_chooserows),
      prefix=Xlfn,
    ),
    spec(
      "TOCOL",
      Documented(["array", "[ignore]", "[scan_by_column]"]),
      by_name("TOCOL", impl_tocol),
      prefix=Xlfn,
    ),
    spec(
      "TOROW",
      Documented(["array", "[ignore]", "[scan_by_column]"]),
      by_name("TOROW", impl_tocol),
      prefix=Xlfn,
    ),
    spec(
      "WRAPROWS",
      Documented(["vector", "wrap_count", "[pad_with]"]),
      by_name("WRAPROWS", impl_wraprows),
      prefix=Xlfn,
    ),
    spec(
      "WRAPCOLS",
      Documented(["vector", "wrap_count", "[pad_with]"]),
      by_name("WRAPCOLS", impl_wraprows),
      prefix=Xlfn,
    ),
    spec(
      "EXPAND",
      Documented(["array", "rows", "[columns]", "[pad_with]"]),
      Native((args, ctx) => fn_expand(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "TEXTSPLIT",
      Documented([
        "text", "col_delimiter", "[row_delimiter]", "[ignore_empty]", "[match_mode]",
        "[pad_with]",
      ]),
      Native((args, ctx) => fn_textsplit(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "TEXTBEFORE",
      Documented([
        "text", "delimiter", "[instance_num]", "[match_mode]", "[match_end]", "[if_not_found]",
      ]),
      by_name("TEXTBEFORE", impl_textbefore),
      prefix=Xlfn,
    ),
    spec(
      "TEXTAFTER",
      Documented([
        "text", "delimiter", "[instance_num]", "[match_mode]", "[match_end]", "[if_not_found]",
      ]),
      by_name("TEXTAFTER", impl_textbefore),
      prefix=Xlfn,
    ),
    spec(
      "INDEX",
      Documented(["array", "row_num", "[column_num]", "[area_num]"]),
      Native((args, ctx) => fn_index(args, ctx)),
      returns_ref=true,
      position_args=First,
    ),
    spec(
      "MATCH",
      Documented(["lookup_value", "lookup_array", "[match_type]"]),
      Native((args, ctx) => fn_match(args, ctx)),
    ),
    spec(
      "VLOOKUP",
      Documented([
        "lookup_value", "table_array", "col_index_num", "[range_lookup]",
      ]),
      by_name("VLOOKUP", impl_vlookup),
    ),
    spec(
      "HLOOKUP",
      Documented([
        "lookup_value", "table_array", "row_index_num", "[range_lookup]",
      ]),
      by_name("HLOOKUP", impl_vlookup),
    ),
    spec(
      "XLOOKUP",
      Documented([
        "lookup_value", "lookup_array", "return_array", "[if_not_found]", "[match_mode]",
        "[search_mode]",
      ]),
      Native((args, ctx) => fn_xlookup(args, ctx)),
      prefix=Xlfn,
      returns_ref=true,
    ),
    spec(
      "XMATCH",
      Documented([
        "lookup_value", "lookup_array", "[match_mode]", "[search_mode]",
      ]),
      Native((args, ctx) => fn_xmatch(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "CHOOSE",
      Documented(["index_num", "value1", "[value2]", "..."]),
      Native((args, ctx) => fn_choose(args, ctx)),
      returns_ref=true,
    ),
    spec(
      "LOOKUP",
      Documented(["lookup_value", "lookup_vector", "[result_vector]"]),
      Native((args, ctx) => fn_lookup(args, ctx)),
    ),
    spec(
      "INDIRECT",
      Documented(["ref_text", "[a1]"]),
      Native((args, ctx) => fn_indirect(args, ctx)),
      volatility=Always,
      returns_ref=true,
    ),
  ]
}

///|
/// MIN、MAX。
fn impl_min(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let is_min = name == "MIN"
  let mut acc : Double? = None
  each_number(args, ctx, x => {
    acc = match acc {
      None => Some(x)
      Some(a) =>
        Some(if is_min { @cmp.minimum(a, x) } else { @cmp.maximum(a, x) })
    }
  })
  num(acc.unwrap_or(0.0))
}

///|
/// COUNTIF、COUNTIFS。
fn impl_countif(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_countifs(name == "COUNTIF", args, ctx)
}

///|
/// SUMIF、AVERAGEIF。
fn impl_sumif(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_sumif(name == "AVERAGEIF", args, ctx)
}

///|
/// SUMIFS、AVERAGEIFS。
fn impl_sumifs(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_sumifs(name == "AVERAGEIFS", args, ctx)
}

///|
/// MAXIFS、MINIFS。
fn impl_maxifs(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_maxifs(name == "MAXIFS", args, ctx)
}

///|
/// LARGE、SMALL。
fn impl_large(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_large_small(name == "LARGE", args, ctx)
}

///|
/// CEILING.MATH、FLOOR.MATH。
fn impl_ceiling_math(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  fn_ceiling_floor(name == "CEILING.MATH", args, ctx)
}

///|
/// ISEVEN、ISODD。
fn impl_iseven(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_is_even_odd(name == "ISEVEN", args, ctx)
}

///|
/// ROUND、ROUNDUP、ROUNDDOWN。
fn impl_round(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 2)
  num(round_digits(name, num_arg(args, 0, ctx), int_arg(args, 1, ctx)))
}

///|
/// LEFT、RIGHT。
fn impl_left(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let s = text_arg(args, 0, ctx)
  let n = to_int(opt_num(args, 1, 1.0, ctx))
  if n < 0 {
    raise Fail(Value)
  }
  let n = @cmp.minimum(n, s.length())
  Scalar(
    Text(
      if name == "LEFT" {
        s[:n].to_owned()
      } else {
        s[s.length() - n:].to_owned()
      },
    ),
  )
}

///|
/// MID。
fn impl_mid(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 3)
  let s = text_arg(args, 0, ctx)
  let start = int_arg(args, 1, ctx)
  let n = int_arg(args, 2, ctx)
  // 根拠: MID の文書「start_num が 1 より小さいか num_chars が負なら #VALUE!、長さより大きければ ""」
  // （https://support.microsoft.com/office/mid-midb-functions-d5f9e25c-d7d6-472e-b568-4ecb12433028）
  if start < 1 || n < 0 {
    raise Fail(Value)
  }
  if start > s.length() {
    return Scalar(Text(""))
  }
  let end = @cmp.minimum(s.length(), start - 1 + n)
  Scalar(Text(s[start - 1:end].to_owned()))
}

///|
/// CONCATENATE、CONCAT。
fn impl_concatenate(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let buf = StringBuilder()
  if name == "CONCAT" {
    each_item(args, 0, ctx, (v, _) => buf.write_string(to_text(v)))
  } else {
    for i in 0..<args.length() {
      buf.write_string(text_arg(args, i, ctx))
    }
  }
  Scalar(Text(buf.to_string()))
}

///|
/// FIND、SEARCH。
fn impl_find(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_find(name == "SEARCH", args, ctx)
}

///|
/// YEAR、MONTH、DAY。
fn impl_year(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  let d = date_of(date_serial_arg(args, 0, ctx))
  num(
    (match name {
      "YEAR" => d.year
      "MONTH" => d.month
      _ => d.day
    }).to_double(),
  )
}

///|
/// HOUR、MINUTE、SECOND。
fn impl_hour(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_time_part(name, args, ctx)
}

///|
/// ROW、COLUMN。
fn impl_row(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_row_col(name == "ROW", args, ctx)
}

///|
/// ROWS、COLUMNS。
fn impl_rows(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  let (h, w) = match eval(args[0], ctx) {
    Ref(_, r) => (r.end.row - r.start.row + 1, r.end.col - r.start.col + 1)
    Arr(rows) => (rows.length(), rows[0].length())
    Scalar(Error(e)) => raise Fail(e)
    Scalar(_) => (1, 1)
    // FIXME: ROWS((A1:A3,B1:B2)) の値を文書で確かめていない
    Lambda(_) | Refs(_, _) | Ref3d(_, _) as v => raise Fail(v.unvalued_error())
  }
  num((if name == "ROWS" { h } else { w }).to_double())
}

///|
/// BYROW、BYCOL。
fn impl_byrow(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_by_line(name == "BYROW", args, ctx)
}

///|
/// VSTACK、HSTACK。
fn impl_vstack(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_stack(name == "VSTACK", args, ctx)
}

///|
/// TAKE、DROP。
fn impl_take(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_take_drop(name == "TAKE", args, ctx)
}

///|
/// CHOOSEROWS、CHOOSECOLS。
fn impl_chooserows(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  fn_choose_lines(name == "CHOOSEROWS", args, ctx)
}

///|
/// TOCOL、TOROW。
fn impl_tocol(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_to_line(name == "TOCOL", args, ctx)
}

///|
/// WRAPROWS、WRAPCOLS。
fn impl_wraprows(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  fn_wrap(name == "WRAPROWS", args, ctx)
}

///|
/// TEXTBEFORE、TEXTAFTER。
fn impl_textbefore(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  fn_text_around(name == "TEXTBEFORE", args, ctx)
}

///|
/// VLOOKUP、HLOOKUP。
fn impl_vlookup(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_lookup_table(name == "VLOOKUP", args, ctx)
}

///|
/// IF。配列の評価で条件が範囲か配列なら、持ち上げ（call_lifted）で要素ごとに枝を選ぶ。
fn fn_if(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 3)
  let c = bool_arg(args, 0, ctx)
  if c {
    if args.length() < 2 {
      Scalar(Bool(true))
    } else if args[1] is Missing {
      // 省略した枝は 0 になる（IF(TRUE,,2) は 0）
      Scalar(Number(0.0))
    } else {
      eval(args[1], ctx)
    }
  } else if args.length() < 3 {
    Scalar(Bool(false))
  } else if args[2] is Missing {
    Scalar(Number(0.0))
  } else {
    eval(args[2], ctx)
  }
}

///|
priv enum Logical {
  And
  Or
  Xor
}

///|
/// AND、OR、XOR。XOR は TRUE の数が奇数なら TRUE。
/// 根拠: AND の文書「配列と参照の中の文字列と空のセルは無視し、論理値が無ければ #VALUE!」
/// （https://support.microsoft.com/office/and-function-5f19b2e8-e1df-4408-897a-ce285a19e9d9）、
/// XOR の文書（https://support.microsoft.com/en-us/office/xor-function-1548d4c2-5e47-4f77-9a92-0533bba14f37）。
/// 参照の中の数値は、0 を FALSE、それ以外を TRUE として数える（文書に記載なし）。
fn fn_logical(op : Logical, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let mut seen = false
  let mut acc = op is And
  each_item(args, 0, ctx, (v, from_ref) => {
    let b = match v {
      Bool(b) => Some(b)
      Number(n) => Some(n != 0.0)
      Error(e) => raise Fail(e)
      Empty => None
      Text(_) if from_ref => None
      // 直接の文字は、TRUE か FALSE に読めなければ #VALUE!。根拠: Excel（Windows）が保存した値。POI の
      // FormulaEvalTestData の AND("1",1) は #VALUE!。AND の文書は参照と配列の中の文字を無視するとだけ書き、
      // 直接の文字には触れていない。Mac の Excel が保存した formulas のコーパスは AND(TRUE,"0") を TRUE とし、
      // こちらと食い違うので合わせていない
      Text(_) => Some(to_bool(v))
    }
    if b is Some(b) {
      seen = true
      acc = match op {
        And => acc && b
        Or => acc || b
        Xor => acc != b
      }
    }
  })
  if !seen {
    raise Fail(Value)
  }
  Scalar(Bool(acc))
}

///|
/// IFS(test1, value1, ...)。最初に TRUE になった条件の値。どれも TRUE でなければ #N/A。
/// 根拠: IFS の文書「TRUE の条件が無ければ #N/A、条件が TRUE と FALSE 以外になれば #VALUE!」
/// （https://support.microsoft.com/en-us/office/ifs-function-36329a26-37b2-467c-972b-4a39bd951d45）。
/// FIXME: 条件の数値を IF と同じく 0 以外を TRUE にしている。文書の「TRUE と FALSE 以外」に数値が入るかは実機で確かめていない。
fn fn_ifs(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  if args.length() < 2 || args.length() % 2 != 0 {
    raise Fail(Value)
  }
  for i = 0; i < args.length(); i = i + 2 {
    if bool_arg(args, i, ctx) {
      return eval(args[i + 1], ctx)
    }
  }
  raise Fail(NA)
}

///|
/// SWITCH(expression, value1, result1, ..., [default])。expression と等しい最初の value の result。
/// 等しさは = の演算子と同じ（文字列は大文字小文字を区別しない、型が違えば等しくない）。
/// 根拠: SWITCH の文書「一致が無く default も無ければ #N/A。default は対になる result の無い最後の引数」
/// （https://support.microsoft.com/en-us/office/switch-function-47ab33c0-28ce-4530-8a45-d532ec4aa25e）。
fn fn_switch(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  if args.length() < 3 {
    raise Fail(Value)
  }
  let x = empty_as_zero(value_arg(args, 0, ctx))
  let pairs_end = if args.length() % 2 == 0 {
    args.length() - 1
  } else {
    args.length()
  }
  for i = 1; i < pairs_end; i = i + 2 {
    // 空のセルは 0 として比べる。0 とは一致し、FALSE とも "" とも一致しない。根拠: Excel が保存した値。公開のテストの
    // ブック（pycel の tests/fixtures/logical.xlsx の Switch のシート）で、空のセルと 0 の SWITCH は一致し、FALSE と
    // 空のセル、空のセルと "" は #N/A だった（2026-12-06 に確かめた）
    let v = empty_as_zero(value_arg(args, i, ctx))
    if type_rank(x) == type_rank(v) && compare(x, v) == 0 {
      return eval(args[i + 1], ctx)
    }
  }
  if pairs_end < args.length() {
    eval(args[pairs_end], ctx)
  } else {
    raise Fail(NA)
  }
}

///|
/// 配列の評価で v が複数の値なら、要素ごとに呼び直す（持ち上げ）。IFERROR と IFNA は、値の引数の要素ごとにエラーを
/// 確かめる。根拠: Excel が保存した値。公開のテストのブック（pycel の tests/fixtures/logical.xlsx）で、エラー値を含む範囲の
/// IFERROR と IFNA の配列数式は、エラーの要素だけを置き換えた（2026-12-06 に確かめた）
fn lift_many(v : Val, arg : Expr, ctx : Ctx) -> Unit raise Fail {
  if ctx.array && v.has_many_values() {
    ignore(scalar(v, ctx, arg~))
  }
}

///|
fn empty_as_zero(v : @core.Value) -> @core.Value {
  if v is Empty {
    Number(0.0)
  } else {
    v
  }
}

///|
/// IS の関数。引数を変換せずに型を見る。エラーでも投げない。
/// 配列の評価では、範囲と配列を要素ごとに見る（持ち上げ）。
fn is_fn(
  args : Array[Expr],
  ctx : Ctx,
  f : (@core.Value) -> Bool,
) -> Val raise Fail {
  check_argc(args, 1, 1)
  Scalar(Bool(f(arg_value(args[0], ctx))))
}

///|
/// 引数は配列として評価する。数値でない要素は 0 として掛ける。
fn fn_sumproduct(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  if args.length() == 0 {
    raise Fail(Value)
  }
  let actx = { ..ctx, array: true, }
  let grids = args.map(a => grid(eval(a, actx), actx))
  let h = grids[0].length()
  let w = grids[0][0].length()
  for g in grids {
    if g.length() != h || g[0].length() != w {
      raise Fail(Value)
    }
  }
  let mut total = 0.0
  for i in 0..<h {
    for j in 0..<w {
      let mut p = 1.0
      for g in grids {
        match g[i][j] {
          Number(n) => p *= n
          Error(e) => raise Fail(e)
          _ => p = 0.0
        }
      }
      total += p
    }
  }
  num(total)
}

///|
/// ROUND は 0 から遠い方へ、ROUNDUP は 0 から遠い方へ切り上げ、ROUNDDOWN は 0 の方へ切り捨てる。
/// 丸める前に 15 桁に揃え、2 進の誤差で 1.005 が 1.00 に落ちないようにする。
/// 根拠: ROUND の文書の例 ROUND(2.15,1)=2.2、ROUND(-1.475,2)=-1.48、ROUND(-50.55,-2)=-100
/// （https://support.microsoft.com/en-us/office/round-function-c018c5d8-40fb-4053-90b1-b3e7f61a213c）。
fn round_digits(name : String, x : Double, digits : Int32) -> Double {
  if digits > 15 {
    return x
  }
  if digits < -308 {
    return 0.0
  }
  let p = @math.pow(10.0, digits.abs().to_double())
  let scaled = @core.round15(if digits >= 0 { x * p } else { x / p })
  let a = scaled.abs()
  let r = match name {
    "ROUND" => (a + 0.5).floor()
    "ROUNDUP" => a.ceil()
    _ => a.floor()
  }
  let r = if scaled < 0.0 { -r } else { r }
  if digits >= 0 {
    r / p
  } else {
    r * p
  }
}

///|
/// 根拠: TEXTJOIN の文書「ignore_empty が TRUE なら空のセルを無視する。結果が 32767 文字を超えると #VALUE!」
/// （https://support.microsoft.com/en-us/office/textjoin-function-357b449a-ec91-49d0-80c3-0e8fc845691c）。
fn fn_textjoin(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  if args.length() < 3 {
    raise Fail(Value)
  }
  // 区切りは範囲でもよく、順に繰り返して使う
  let delims : Array[String] = []
  each_item([args[0]], 0, ctx, (v, _) => delims.push(to_text(v)))
  let ignore_empty = bool_arg(args, 1, ctx)
  let parts : Array[String] = []
  each_item(args, 2, ctx, (v, _) => {
    let s = to_text(v)
    if !(ignore_empty && s == "") {
      parts.push(s)
    }
  })
  let buf = StringBuilder()
  for i, p in parts {
    if i > 0 && delims.length() > 0 {
      buf.write_string(delims[(i - 1) % delims.length()])
    }
    buf.write_string(p)
  }
  let s = buf.to_string()
  if s.length() > 32767 {
    raise Fail(Value)
  }
  Scalar(Text(s))
}

///|
fn int_trunc(x : Double) -> Int32 raise Fail {
  to_int(if x < 0.0 { x.ceil() } else { x.floor() })
}

///|
/// 日付の引数。小数部（時刻）を捨てた、1900 年基準のシリアル値（core の日付の関数が読む形）。
/// セルの値はブックの基準（Env の date_system）なので、ここでずらす。負と範囲の外は #NUM!。
/// 日付を返す関数は、1900 年基準で求めた値を date_result で基準に戻す。
fn date_serial_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Int32 raise Fail {
  let x = num_arg(args, i, ctx)
  if x < 0.0 || x >= (@core.MAX_DATE_SERIAL + 1).to_double() {
    raise Fail(Num)
  }
  ctx.env.date_system.to_1900(x.floor()).to_int()
}

///|
/// 1900 年基準で求めた日付（小数部は時刻）を、ブックの基準のシリアル値にして返す。
fn date_result(serial_1900 : Double, ctx : Ctx) -> Val raise Fail {
  num(ctx.env.date_system.from_1900(serial_1900))
}

///|
fn date_of(serial : Int32) -> @core.Date raise Fail {
  match @core.serial_to_date(serial) {
    Some(d) => d
    None => raise Fail(Num)
  }
}

///|
/// 年の 0〜1899 は 1900 を足す。根拠: DATE の文書
/// （https://support.microsoft.com/en-us/office/date-function-e36c0c8c-4104-49da-ab83-82328b832349）。
fn fn_date(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 3)
  let y = int_trunc(num_arg(args, 0, ctx))
  let m = int_trunc(num_arg(args, 1, ctx))
  let d = int_trunc(num_arg(args, 2, ctx))
  if y < 0 || y >= 10000 {
    raise Fail(Num)
  }
  let y = if y < 1900 { y + 1900 } else { y }
  match @core.date_to_serial(y, m, d) {
    Some(s) => date_result(s.to_double(), ctx)
    None => raise Fail(Num)
  }
}

///|
/// DATEDIF(start_date, end_date, unit)。根拠: DATEDIF の文書の unit の表と「start_date が end_date より後なら #NUM!」
/// （https://support.microsoft.com/en-us/office/datedif-function-25dba1a4-2812-480b-84dd-8b32a451b35c）。
/// FIXME: 次の 3 つは文書に無く、実機で確かめていない。
/// - 表に無い unit を #NUM! にしている
/// - "MD" は文書に「負の数、0、不正確な結果になりうる」とあるだけなので、終わりの日が始まりの日より小さければ
///   終わりの前の月の日数を足す形にした
/// - "YD" で始まりが 2 月 29 日、終わりの年が平年なら、DATE と同じく 3 月 1 日として数えている
fn fn_datedif(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 3)
  let s = date_serial_arg(args, 0, ctx)
  let e = date_serial_arg(args, 1, ctx)
  let unit = text_arg(args, 2, ctx).to_upper()
  if s > e {
    raise Fail(Num)
  }
  let a = date_of(s)
  let b = date_of(e)
  // 満了した月の数
  let months = (b.year - a.year) * 12 +
    (b.month - a.month) -
    (if b.day < a.day { 1 } else { 0 })
  let r = match unit {
    "D" => e - s
    "M" => months
    "Y" => months / 12
    "YM" => months % 12
    "MD" =>
      if b.day >= a.day {
        b.day - a.day
      } else {
        let (py, pm) = if b.month == 1 {
          (b.year - 1, 12)
        } else {
          (b.year, b.month - 1)
        }
        @core.days_in_month(py, pm) - a.day + b.day
      }
    "YD" => {
      // 始まりの月日を、終わりの日以前で最も近い年に置き直して日数を数える
      let same_year = @core.date_to_serial(b.year, a.month, a.day)
      let start = match same_year {
        Some(x) if x <= e => Some(x)
        _ => @core.date_to_serial(b.year - 1, a.month, a.day)
      }
      match start {
        Some(x) => e - x
        None => raise Fail(Num)
      }
    }
    _ => raise Fail(Num)
  }
  num(r.to_double())
}

///|
/// 根拠: WEEKDAY の文書の return_type の表（1、2、3、11〜17）。表に無い値は #NUM!
/// （https://support.microsoft.com/en-us/office/weekday-function-60e44483-2ed1-439f-8bd0-e404c190949a）。
fn fn_weekday(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let s = date_serial_arg(args, 0, ctx)
  let t = to_int(opt_num(args, 1, 1.0, ctx))
  let w = match @core.weekday(s) {
    Some(w) => w.index() // 日曜 0
    None => raise Fail(Num)
  }
  // 週の始まりの曜日（日曜 0）と、始まりの日の番号
  let (first, base) = match t {
    1 | 17 => (0, 1)
    2 | 11 => (1, 1)
    3 => (1, 0)
    12 => (2, 1)
    13 => (3, 1)
    14 => (4, 1)
    15 => (5, 1)
    16 => (6, 1)
    _ => raise Fail(Num)
  }
  num(((w - first + 7) % 7 + base).to_double())
}

///|
/// 週末の曜日。日曜を 0 とする曜日の番号（core の Weekday::index）ごとに、休みなら true。
/// None は土曜と日曜。
fn weekend_mask(days : Array[Int32]?) -> Array[Bool] {
  let mask = Array::make(7, false)
  for d in days.unwrap_or([0, 6]) {
    mask[d] = true
  }
  mask
}

///|
/// NETWORKDAYS.INTL と WORKDAY.INTL の週末の引数。根拠: NETWORKDAYS.INTL の文書。
/// - 省くと土曜と日曜
/// - 1〜7 は続く 2 日（1 は土日、2 は日月、…、7 は金土）、11〜17 は 1 日（11 は日、12 は月、…、17 は土）。ほかの数は #NUM!
/// - 月曜から日曜の順の 7 文字の "0" と "1"（1 が休み）。長さか文字が違うか、"1111111" なら #VALUE!
/// - エラー値なら、そのエラーでなく on_error（NETWORKDAYS.INTL は #VALUE!、WORKDAY.INTL は #NUM!）。
///   根拠: Excel が保存した値（formulas のコーパス。週末が #N/A や #DIV/0! のセルの 2 つの関数）
fn weekend_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
  on_error~ : @core.ErrorValue,
) -> Array[Bool] raise Fail {
  if absent(args, i) {
    return weekend_mask(None)
  }
  let v = value_arg(args, i, ctx) catch {
    Fail(_) => raise Fail(on_error)
    e => raise e
  }
  match v {
    Text(s) => {
      let cs = s.to_array()
      guard cs.length() == 7 &&
        cs.iter().all(c => c == '0' || c == '1') &&
        s != "1111111" else {
        raise Fail(Value)
      }
      // 文字は月曜から。日曜を 0 とする番号に直す
      let mask = Array::make(7, false)
      for k, c in cs {
        mask[(k + 1) % 7] = c == '1'
      }
      mask
    }
    v => {
      let n = to_number(v, ctx).floor().to_int()
      if n >= 1 && n <= 7 {
        // 1 は土（6）と日（0）。n が 1 増えるごとに 1 日ずつ前へずれる
        let first = (6 + n - 1) % 7
        weekend_mask(Some([first, (first + 1) % 7]))
      } else if n >= 11 && n <= 17 {
        weekend_mask(Some([n - 11]))
      } else {
        raise Fail(Num)
      }
    }
  }
}

///|
/// 休日の引数（i 番目）。範囲、配列、1 つの値。空のセルは飛ばし、負の値は #NUM!。
fn holidays_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> @hashset.HashSet[Int32] raise Fail {
  let holidays : @hashset.HashSet[Int32] = @hashset.HashSet([])
  if !absent(args, i) {
    each_item([args[i]], 0, ctx, (v, _) => {
      match v {
        Empty => ()
        _ => {
          let x = to_number(v, ctx)
          if x < 0.0 {
            raise Fail(Num)
          }
          holidays.insert(ctx.env.date_system.to_1900(x.floor()).to_int())
        }
      }
    })
  }
  holidays
}

///|
fn is_workday(serial : Int32, weekend : Array[Bool]) -> Bool {
  match @core.weekday(serial) {
    Some(w) => !weekend[w.index()]
    None => false
  }
}

///|
/// NETWORKDAYS と NETWORKDAYS.INTL。開始日から終了日まで（両端を含む）の稼働日の数から休日を引く。
/// 開始日が終了日より後なら負の数にする。
/// FIXME: 負の数になることは公式の文書に無く、実機で確かめていない。
fn networkdays(
  args : Array[Expr],
  ctx : Ctx,
  weekend : Array[Bool],
  holidays_at : Int32,
) -> Val raise Fail {
  let a = date_serial_arg(args, 0, ctx)
  let b = date_serial_arg(args, 1, ctx)
  let (lo, hi, sign) = if a <= b { (a, b, 1) } else { (b, a, -1) }
  let holidays = holidays_arg(args, holidays_at, ctx)
  let mut n = count_workdays(lo, hi, weekend)
  for h in holidays {
    if h >= lo && h <= hi && is_workday(h, weekend) {
      n -= 1
    }
  }
  num((n * sign).to_double())
}

///|
/// WORKDAY と WORKDAY.INTL。開始日から days 日（負なら前へ）進んだ稼働日。開始日は数えない。
/// days の小数は 0 の側へ切り捨てる。根拠: WORKDAY の文書。
fn workday(
  args : Array[Expr],
  ctx : Ctx,
  weekend : Array[Bool],
  holidays_at : Int32,
) -> Val raise Fail {
  let start = date_serial_arg(args, 0, ctx)
  let days = num_arg(args, 1, ctx)
  let holidays = holidays_arg(args, holidays_at, ctx)
  let days = if days < 0.0 { days.ceil() } else { days.floor() }
  if days.abs() > @core.MAX_DATE_SERIAL.to_double() {
    raise Fail(Num)
  }
  let step = if days < 0.0 { -1 } else { 1 }
  let mut left = days.abs().to_int()
  let mut d = start
  while left > 0 {
    d += step
    if d < 0 || d > @core.MAX_DATE_SERIAL {
      raise Fail(Num)
    }
    if is_workday(d, weekend) && !holidays.contains(d) {
      left -= 1
    }
  }
  date_result(d.to_double(), ctx)
}

///|
/// lo から hi まで（両端を含む）の、週末でない日の日数。
fn count_workdays(lo : Int32, hi : Int32, weekend : Array[Bool]) -> Int32 {
  let per_week = weekend.iter().filter(w => !w).count()
  let days = hi - lo + 1
  let mut n = days / 7 * per_week
  for d = lo + days / 7 * 7; d <= hi; d = d + 1 {
    if is_workday(d, weekend) {
      n += 1
    }
  }
  n
}

///|
fn fn_row_col(is_row : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 0, 1)
  if absent(args, 0) {
    let c = ctx.cell
    return num(((if is_row { c.row } else { c.col }) + 1).to_double())
  }
  let (_, r) = ref_arg(args, 0, ctx)
  if ctx.array {
    // 配列数式では、範囲の行（列）の番号の並びを返す
    if is_row {
      let rows = []
      for i = r.start.row; i <= r.end.row; i = i + 1 {
        rows.push([@core.Value::Number((i + 1).to_double())])
      }
      return Arr(rows)
    } else {
      let row = []
      for j = r.start.col; j <= r.end.col; j = j + 1 {
        row.push(@core.Value::Number((j + 1).to_double()))
      }
      return Arr([row])
    }
  }
  num(((if is_row { r.start.row } else { r.start.col }) + 1).to_double())
}

///|
/// 範囲を返す。height と width を省くと元の範囲の大きさ。シートの外へ出れば #REF!。
/// 根拠: OFFSET の文書（https://support.microsoft.com/en-us/office/offset-function-c8de19ae-dd79-4b9b-a14e-b4d906d11b66）。
/// FIXME: height と width の 0 と負の値は、文書に「正の数」とあるだけなので #REF! にしている。実機で確かめていない。
fn fn_offset(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 5)
  let (s, r) = ref_arg(args, 0, ctx)
  let dr = int_trunc(num_arg(args, 1, ctx))
  let dc = int_trunc(num_arg(args, 2, ctx))
  let h = if absent(args, 3) {
    r.end.row - r.start.row + 1
  } else {
    int_trunc(num_arg(args, 3, ctx))
  }
  let w = if absent(args, 4) {
    r.end.col - r.start.col + 1
  } else {
    int_trunc(num_arg(args, 4, ctx))
  }
  if h < 1 || w < 1 {
    raise Fail(Ref)
  }
  let top = r.start.row + dr
  let left = r.start.col + dc
  let bottom = top + h - 1
  let right = left + w - 1
  if top < 0 || left < 0 || bottom >= @core.MAX_ROWS || right >= @core.MAX_COLS {
    raise Fail(Ref)
  }
  let out : @core.Range = {
    start: { row: top, col: left, },
    end: { row: bottom, col: right, },
  }
  (ctx.env.dynamic_ref)(s, out)
  Ref(s, out)
}

///|
/// こぼれた範囲の参照（`A1#`、xlsx では `_xlfn.ANCHORARRAY(A1)`）。持ち主のセルが今こぼしている範囲を返す。
/// 結果が 1 つの値のこぼれる式は、持ち主のセルだけの範囲になる。範囲は評価のたびに決め直すので、
/// dynamic_ref で知らせ、再計算は次の評価までの依存として覚える。
/// 根拠: "Dynamic array formulas and spilled array behavior" の "Spilled range operator"
/// （https://support.microsoft.com/en-us/office/dynamic-array-formulas-and-spilled-array-behavior-205c6b06-03ba-4151-89a1-87a7eb36e531）。
/// FIXME: 持ち主がこぼれる式でないときと、#SPILL! で塞がれているときの #REF! は、実機で確かめていない。
/// 範囲（`A1:B2`）を渡したときの #VALUE! も同じ。
fn fn_anchorarray(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  let (s, r) = ref_arg(args, 0, ctx)
  if r.start != r.end {
    raise Fail(Value)
  }
  match (ctx.env.spill_range)(s, r.start) {
    Some(out) => {
      (ctx.env.dynamic_ref)(s, out)
      Ref(s, out)
    }
    None => raise Fail(Ref)
  }
}

///|
/// 参照に使えば参照を、配列に使えば値を返す。row か col の 0 は、列全体か行全体。
/// 根拠: INDEX の文書（https://support.microsoft.com/en-gb/office/index-function-a5dcf0dd-996d-40a4-a822-b56b061328bd）。
/// area_num は範囲の和の何番目の範囲か（1 から、省けば 1）。文書「row_num、column_num、area_num は reference の中を
/// 指さなければ #REF!」。
/// FIXME: 範囲の和でない参照と配列で area_num が 1 のほかなら #REF! にした（文書に無い）
fn fn_index(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 4)
  // array は配列として評価する（`INDEX(ROW(A1:A3),2)` は 2）。根拠: 文書の構文「array: A range of cells or an array
  // constant」と、Excel が保存した値（pycel の tests/fixtures の ArrayForm のシート、2026-12-06 に確かめた）
  let first = eval(args[0], array_ctx(ctx))
  if first is Scalar(Error(e)) {
    raise Fail(e)
  }
  let area = to_int(opt_num(args, 3, 1.0, ctx))
  let v = match first {
    Refs(s, rs) if area >= 1 && area <= rs.length() => Ref(s, rs[area - 1])
    Refs(_, _) => raise Fail(Ref)
    _ if area != 1 => raise Fail(Ref)
    v => v
  }
  let (h, w) = match v {
    Ref(_, r) => (r.end.row - r.start.row + 1, r.end.col - r.start.col + 1)
    Arr(rows) => (rows.length(), rows[0].length())
    Scalar(Error(e)) => raise Fail(e)
    Scalar(_) => (1, 1)
    // Refs は上の area で 1 つの範囲にしたので来ない
    Lambda(_) | Refs(_, _) | Ref3d(_, _) => raise Fail(v.unvalued_error())
  }
  let mut row = to_int(opt_num(args, 1, 0.0, ctx))
  let mut col = to_int(opt_num(args, 2, 0.0, ctx))
  // 1 行か 1 列の範囲は、番号を 1 つだけ書けばその向きに数える
  if absent(args, 2) && h == 1 && w > 1 {
    col = row
    row = 1
  } else if absent(args, 2) && w == 1 {
    col = 1
  }
  // 負の番号は #VALUE!、大きすぎる番号は #REF!。根拠: Excel が保存した値。公開のテストのブック（pycel の
  // tests/fixtures/lookup.xlsx の Index のシート）で、row_num か column_num が -1 の式は #VALUE!、範囲の外の正の番号は
  // #REF! だった（2026-12-06 に確かめた）。文書は #REF! しか書いていない
  if row < 0 || col < 0 {
    raise Fail(Value)
  }
  if row > h || col > w {
    raise Fail(Ref)
  }
  let (r0, r1) = if row == 0 { (0, h - 1) } else { (row - 1, row - 1) }
  let (c0, c1) = if col == 0 { (0, w - 1) } else { (col - 1, col - 1) }
  sub_val(v, r0, r1, c0, c1)
}

///|
/// 範囲か配列の、行 r0〜r1、列 c0〜c1（左上から 0 で数え、両端を含む）の部分。参照は参照のまま返し、
/// 配列は切り出して、1 つの要素になれば単一の値にする。INDEX と XLOOKUP が使う。
fn sub_val(v : Val, r0 : Int32, r1 : Int32, c0 : Int32, c1 : Int32) -> Val {
  match v {
    Ref(s, r) =>
      Ref(s, {
        start: offset_ref(r.start, r0, c0),
        end: offset_ref(r.start, r1, c1),
      })
    Arr(rows) => {
      let out = []
      for i = r0; i <= r1; i = i + 1 {
        out.push(rows[i][c0:c1 + 1].to_owned())
      }
      if out.length() == 1 && out[0].length() == 1 {
        Scalar(out[0][0])
      } else {
        Arr(out)
      }
    }
    Scalar(_) | Lambda(_) => v
    Refs(_, _) | Ref3d(_, _) => Scalar(Error(v.unvalued_error()))
  }
}

///|
/// 並びの中で lookup の位置（0 から）を探す。mode は 0 が完全一致（文字列はワイルドカード）、
/// 1 が lookup 以下で最大、-1 が lookup 以上で最小。1 と -1 は並びが整列している前提で探す。
/// 根拠: MATCH の文書（https://support.microsoft.com/office/match-function-e8dffd45-c762-47d6-bf89-533f4a37673a）。
/// 整列していない並びでの探し方は、Excel が保存した値に合わせた（下の 2 つの関数の説明）。
fn lookup_index(
  lookup : @core.Value,
  items : Array[@core.Value],
  mode : Int32,
) -> Int32? {
  if mode == 0 {
    for i, v in items {
      let hit = match (lookup, v) {
        (Text(p), Text(t)) => wildcard_match(p, t)
        (Error(_), _) | (_, Error(_)) | (_, Empty) => false
        _ => type_rank(lookup) == type_rank(v) && compare(lookup, v) == 0
      }
      if hit {
        return Some(i)
      }
    }
    return None
  }
  // 近似の探し方では、空の検索の値を 0 として探す。根拠: Excel が保存した値。公開のテストのブック（pycel の
  // tests/fixtures/lookup.xlsx）で、空のセルを検索の値にした近似の VLOOKUP、HLOOKUP、LOOKUP、MATCH は、0 の行か列を
  // 返した（2026-12-06 に確かめた）。FIXME: 完全一致（mode 0）で空の検索の値をどう扱うかは確かめていない
  let lookup = if lookup is Empty { @core.Value::Number(0.0) } else { lookup }
  if mode > 0 {
    approx_ascending(lookup, items)
  } else {
    approx_descending(lookup, items)
  }
}

///|
/// 昇順の近似一致（lookup 以下で最大）を二分探索で探す。真ん中の値が lookup 以下なら右の半分へ、大きければ左の半分へ
/// 進み、最後に lookup 以下だった位置を返す。lookup と等しい値に出会っていれば、そのうち最後の位置を返す。
/// 真ん中が lookup と違う型（空のセルとエラー値も）なら、範囲の中で右、次に左の順にいちばん近い同じ型の値と比べ、
/// 無ければ探すのをやめる。
/// 根拠は Excel が保存した値（formulas のコーパスの LOOKUP、MATCH の 68 の組み合わせ）。LOOKUP(3,{4.1,2.1,3.1,1.1}) が 2.1、
/// LOOKUP(4.1,{"b",4.1,"a",1.1}) が 4.1、LOOKUP(20,{"b",4.1,"a",1.1}) が 1.1、LOOKUP("b",{TRUE,4.1,FALSE,"b"}) が "b"。
fn approx_ascending(lookup : @core.Value, items : Array[@core.Value]) -> Int32? {
  let rank = type_rank(lookup)
  let mut lo = 0
  let mut hi = items.length() - 1
  let mut found : Int32? = None
  let mut exact : Int32? = None
  while lo <= hi {
    let mid = (lo + hi) / 2
    let mut m = mid
    if type_rank(items[mid]) != rank {
      let mut near : Int32? = None
      for i = mid + 1; i <= hi && near is None; i = i + 1 {
        if type_rank(items[i]) == rank {
          near = Some(i)
        }
      }
      for i = mid - 1; i >= lo && near is None; i = i - 1 {
        if type_rank(items[i]) == rank {
          near = Some(i)
        }
      }
      guard near is Some(i) else { break }
      m = i
    }
    let c = compare(items[m], lookup)
    if c == 0 {
      exact = Some(m)
    }
    if c <= 0 {
      found = Some(m)
      lo = m + 1
    } else {
      hi = m - 1
    }
  }
  match exact {
    Some(_) => exact
    None => found
  }
}

///|
/// 降順の近似一致（lookup 以上で最小）。前から見て、lookup と同じ型の値だけを比べ、等しい値があればその位置を返し、
/// lookup より小さい値で止まる。止まる前に最後に見た lookup 以上の値の位置を返す。
/// 根拠は Excel が保存した値（pycel のテストのブック）。昇順の並び {0,1,2,3,4} で、MATCH は -1 なら 5、0.5 なら #N/A、
/// 空のセル（0 として探す）なら 1 だった。二分探索では 0.5 と空のセルが合わない。
fn approx_descending(
  lookup : @core.Value,
  items : Array[@core.Value],
) -> Int32? {
  let mut found : Int32? = None
  for i, v in items {
    if v is (Empty | Error(_)) || type_rank(v) != type_rank(lookup) {
      continue
    }
    let c = compare(v, lookup)
    if c == 0 {
      return Some(i)
    } else if c > 0 {
      found = Some(i)
    } else {
      break
    }
  }
  found
}

///|
fn fn_match(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let lookup = value_arg(args, 0, ctx)
  let table = table_arg(args, 1, ctx)
  guard table.orientation() is Some(vertical) else { raise Fail(NA) }
  let t = to_int(opt_num(args, 2, 1.0, ctx))
  let mode = if t > 0 { 1 } else if t < 0 { -1 } else { 0 }
  match table.find_key(vertical, lookup, mode) {
    Some(i) => num((i + 1).to_double())
    None => raise Fail(NA)
  }
}

///|
/// VLOOKUP と HLOOKUP。VLOOKUP は表の 1 列目を探して col 列目を、HLOOKUP は 1 行目を探して row 行目を返す。
/// 根拠: VLOOKUP の文書「col_index_num が列数より大きければ #REF!、1 より小さければ #VALUE!」
/// （https://support.microsoft.com/en-us/office/vlookup-function-0bbc8083-26fe-4963-8ab8-93a18ad188a1）、
/// HLOOKUP の文書の row_index_num の同じ決まり
/// （https://support.microsoft.com/en-us/office/hlookup-function-a3034eec-b719-4ba3-bb65-e1ad662ed95f）。
fn fn_lookup_table(
  vertical : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  check_argc(args, 3, 4)
  let lookup = value_arg(args, 0, ctx)
  let table = table_arg(args, 1, ctx)
  let k = int_trunc(num_arg(args, 2, ctx))
  let approx = if absent(args, 3) { true } else { bool_arg(args, 3, ctx) }
  let size = if vertical { table.width() } else { table.height() }
  if k < 1 {
    raise Fail(Value)
  }
  if k > size {
    raise Fail(Ref)
  }
  match table.find_key(vertical, lookup, if approx { 1 } else { 0 }) {
    Some(i) =>
      Scalar(if vertical { table.at(i, k - 1) } else { table.at(k - 1, i) })
    None => raise Fail(NA)
  }
}

///|
/// CELL(info_type, [reference])。reference を省くと式のあるセル。
/// Excel は省いたとき、計算した時点で選んでいたセルを使う。選んでいるセルは画面の状態で
/// CLI とサーバーには無く、計算の結果が画面の操作で変わるのを避けるため、式のあるセルにした。
/// 根拠: CELL の文書（https://support.microsoft.com/en-us/office/cell-function-51bd39a5-f338-4dbe-a33f-955d67c2b2cf）。
/// FIXME: filename、width、color、parentheses、prefix、protect は、Env にその情報が無いので #VALUE! にしている。
/// address は別のシートでもシート名を付けない（Excel はブックとシートの名前を付ける）。
fn fn_cell(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let info = text_arg(args, 0, ctx).to_lower()
  let (sheet, at) = if absent(args, 1) {
    (ctx.env.sheet, ctx.cell)
  } else {
    let (s, r) = ref_arg(args, 1, ctx)
    (s, r.start)
  }
  match info {
    "address" =>
      Scalar(
        Text(
          "$" + @core.col_to_letters(at.col) + "$" + (at.row + 1).to_string(),
        ),
      )
    "row" => num((at.row + 1).to_double())
    "col" => num((at.col + 1).to_double())
    "contents" => Scalar(cell_value(ctx, sheet, at))
    "type" =>
      Scalar(
        Text(
          match cell_value(ctx, sheet, at) {
            Empty => "b"
            Text(_) => "l"
            _ => "v"
          },
        ),
      )
    "format" =>
      match (ctx.env.number_format)(sheet, at) {
        Ok(f) => Scalar(Text(cell_format_code(f)))
        // FIXME: 読めない書式（東アジアの組み込みの形式など）を G にしている。実機で確かめていない
        Err(Unsupported(_)) => Scalar(Text("G"))
        // 壊れた書式は Excel が保存したブックでは起きないので、分類を作らずにエラーにする
        Err(Invalid(_)) => raise Fail(Value)
      }
    _ => raise Fail(Value)
  }
}
