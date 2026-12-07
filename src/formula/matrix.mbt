///|
/// 乱数（RAND、RANDBETWEEN、RANDARRAY）と行列の関数（MMULT、MDETERM、MINVERSE、MUNIT）。
/// 乱数の関数は揮発性で、仕様の volatility が Always。
/// 根拠: RAND の文書「0 以上 1 未満の一様な乱数」（https://support.microsoft.com/en-us/office/rand-function-4cbfa695-8869-4788-8d90-021ea9f5be73、
/// 2026-12-06 に読んだ）。行列の関数は VBA の WorksheetFunction の文書（https://learn.microsoft.com/en-us/office/vba/api/excel.worksheetfunction.mmult
/// など、2026-12-06 に読んだ）の Remarks による。RANDARRAY の文書は読めなかった（support.microsoft.com が 403 を返した）。

///|
/// 乱数の元。起動ごとに環境のエントロピーで種を決める。
let rand_source : @random.Rand = @random.Rand()

///|
/// matrix.mbt の関数の仕様。
fn matrix_specs() -> Array[FnSpec] {
  [
    spec(
      "RAND",
      Documented([]),
      Native((args, _) => {
        check_argc(args, 0, 0)
        num(rand_source.double())
      }),
      volatility=Always,
      varies_by_cell=true,
    ),
    spec(
      "RANDBETWEEN",
      Documented(["bottom", "top"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let (lo, hi) = int_bounds(num_arg(args, 0, ctx), num_arg(args, 1, ctx))
        num(rand_between(lo, hi))
      }),
      volatility=Always,
      toolpak=true,
      varies_by_cell=true,
    ),
    spec(
      "RANDARRAY",
      Documented(["[rows]", "[columns]", "[min]", "[max]", "[whole_number]"]),
      Native((args, ctx) => fn_randarray(args, ctx)),
      prefix=Xlfn,
      volatility=Always,
      varies_by_cell=true,
    ),
    spec(
      "MMULT",
      Documented(["array1", "array2"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let a = matrix_arg(args, 0, ctx)
        let b = matrix_arg(args, 1, ctx)
        if a[0].length() != b.length() {
          raise Fail(Value)
        }
        let out = Array::makei(a.length(), i => {
          Array::makei(b[0].length(), j => {
            let mut s = 0.0
            for k in 0..<b.length() {
              s += a[i][k] * b[k][j]
            }
            @core.Value::Number(s)
          })
        })
        array_result(out)
      }),
    ),
    spec(
      "MDETERM",
      Documented(["array"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        num(determinant(square_arg(args, 0, ctx)))
      }),
    ),
    spec(
      "MINVERSE",
      Documented(["array"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let inv = inverse(square_arg(args, 0, ctx))
        array_result(inv.map(row => row.map(x => @core.Value::Number(x))))
      }),
    ),
    spec(
      "MUNIT",
      Documented(["dimension"]),
      Native((args, ctx) => {
        // FIXME: dimension が 0 以下の #VALUE! は、文書が読めず、実機で確かめていない
        check_argc(args, 1, 1)
        let d = int_arg(args, 0, ctx)
        if d <= 0 || d > @core.MAX_COLS {
          raise Fail(Value)
        }
        array_result(
          Array::makei(d, i => {
            Array::makei(d, j => {
              @core.Value::Number(if i == j { 1.0 } else { 0.0 })
            })
          }),
        )
      }),
      prefix=Xlfn,
    ),
  ]
}

///|
/// RANDBETWEEN の下端と上端。下端は切り上げ、上端は切り捨てて、下端が上端より大きければ #NUM!。
/// FIXME: 整数でない端の丸め方と #NUM! は、文書が読めず、実機で確かめていない。
fn int_bounds(lo : Double, hi : Double) -> (Double, Double) raise Fail {
  let lo = lo.ceil()
  let hi = hi.floor()
  if lo > hi {
    raise Fail(Num)
  }
  (lo, hi)
}

///|
/// lo 以上 hi 以下の整数の乱数（lo と hi は整数）。
fn rand_between(lo : Double, hi : Double) -> Double {
  @cmp.minimum(hi, lo + (rand_source.double() * (hi - lo + 1.0)).floor())
}

///|
/// RANDARRAY([rows], [columns], [min], [max], [integer])。省けば 1 行 1 列、0 以上 1 未満、小数。
/// FIXME: 次のエラーの条件は、文書が読めず、実機で確かめていない。rows か columns が負なら #VALUE!、0 なら #CALC!
/// （SEQUENCE と同じにした）、min が max より大きければ #VALUE!、integer が真で min か max が整数でなければ #VALUE!。
fn fn_randarray(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 0, 5)
  let h = opt_num(args, 0, 1.0, ctx).floor()
  let w = opt_num(args, 1, 1.0, ctx).floor()
  let lo = opt_num(args, 2, 0.0, ctx)
  let hi = opt_num(args, 3, 1.0, ctx)
  let integer = if absent(args, 4) { false } else { bool_arg(args, 4, ctx) }
  if h < 0.0 || w < 0.0 || lo > hi {
    raise Fail(Value)
  }
  if h == 0.0 || w == 0.0 {
    raise Fail(Calc)
  }
  if h > @core.MAX_ROWS.to_double() || w > @core.MAX_COLS.to_double() {
    raise Fail(Value)
  }
  if integer && (lo != lo.floor() || hi != hi.floor()) {
    raise Fail(Value)
  }
  array_result(
    Array::makei(h.to_int(), _ => {
      Array::makei(w.to_int(), _ => {
        @core.Value::Number(
          if integer {
            rand_between(lo, hi)
          } else {
            lo + rand_source.double() * (hi - lo)
          },
        )
      })
    }),
  )
}

///|
/// 数の行列として読む引数。空のセル、文字列、論理値があれば #VALUE!、エラー値はそのエラー。
/// 根拠: MMULT、MDETERM、MINVERSE の文書「空のセルか文字列があれば #VALUE!」「行と列の数が合わなければ #VALUE!」。
/// 文書にある大きさの限り（MMULT の結果が 5,461 セル以上、MDETERM が 73 行 73 列、MINVERSE が 52 行 52 列を超えると
/// #VALUE!）は、古い版の限りと考えられるので入れていない。
/// FIXME: 論理値の #VALUE! と、大きさの限りが今の版に無いことは、実機で確かめていない。
fn matrix_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Array[Array[Double]] raise Fail {
  grid_arg(args, i, ctx).map(row => {
    row.map(v => {
      match v {
        Number(x) => x
        Error(e) => raise Fail(e)
        _ => raise Fail(Value)
      }
    })
  })
}

///|
/// 正方の行列の引数。行と列の数が違えば #VALUE!。
fn square_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Array[Array[Double]] raise Fail {
  let m = matrix_arg(args, i, ctx)
  if m.length() != m[0].length() {
    raise Fail(Value)
  }
  m
}

///|
/// 行列式。部分ピボットのガウスの消去法。
fn determinant(m : Array[Array[Double]]) -> Double raise Fail {
  let a = m.map(row => row.copy())
  let n = a.length()
  let mut det = 1.0
  for c in 0..<n {
    let mut p = c
    for r in (c + 1)..<n {
      if a[r][c].abs() > a[p][c].abs() {
        p = r
      }
    }
    if a[p][c] == 0.0 {
      return 0.0
    }
    if p != c {
      let t = a[p]
      a[p] = a[c]
      a[c] = t
      det = -det
    }
    det *= a[c][c]
    for r in (c + 1)..<n {
      let f = a[r][c] / a[c][c]
      for k in c..<n {
        a[r][k] -= f * a[c][k]
      }
    }
  }
  finite(det)
}

///|
/// 逆行列。ガウス・ジョルダンの消去法（部分ピボット）。逆行列が無ければ #NUM!。
/// 根拠: MINVERSE の文書「逆行列の無い正方の行列は #NUM!」。
/// FIXME: 逆行列の無い行列を、ピボットがちょうど 0 になったときだけ #NUM! にしている。丸めの誤差で 0 にならない
/// 行列（Excel は #NUM! にするかもしれない）は、大きな値の逆行列を返す。実機で確かめていない。
fn inverse(m : Array[Array[Double]]) -> Array[Array[Double]] raise Fail {
  let n = m.length()
  let a = Array::makei(n, i => {
    Array::makei(2 * n, j => {
      if j < n {
        m[i][j]
      } else if j - n == i {
        1.0
      } else {
        0.0
      }
    })
  })
  for c in 0..<n {
    let mut p = c
    for r in (c + 1)..<n {
      if a[r][c].abs() > a[p][c].abs() {
        p = r
      }
    }
    if a[p][c] == 0.0 {
      raise Fail(Num)
    }
    let t = a[p]
    a[p] = a[c]
    a[c] = t
    let d = a[c][c]
    for k in 0..<(2 * n) {
      a[c][k] /= d
    }
    for r in 0..<n {
      if r != c {
        let f = a[r][c]
        if f != 0.0 {
          for k in 0..<(2 * n) {
            a[r][k] -= f * a[c][k]
          }
        }
      }
    }
  }
  Array::makei(n, i => Array::makei(n, j => a[i][n + j])).map(row => {
    row.map(x => finite(x))
  })
}
