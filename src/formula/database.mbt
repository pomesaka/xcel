///|
/// データベースの関数（DSUM などの D で始まる 12 件）。DFUNC(database, field, criteria)。
/// database は 1 行目が見出しの表、field は見出しの文字（大文字小文字を区別しない）か 1 から数えた列の番号、
/// criteria は 1 行目が見出しの条件の表。条件の表の 2 行目からの 1 行が 1 つの条件で、行と行は「または」、
/// 1 行の中の空でないセルは「かつ」で組む。空のセルは条件を付けない（どのセルも空の行は全部の行に当たる）。
/// 条件のセルの値は COUNTIFS と同じに読む（criteria.mbt の parse_criteria）。ただし、演算子の無い文字は、
/// その文字で始まる値に当たる（"=文字" は一致するものだけ）。
/// 根拠: DSUM の文書「field は見出しの文字か、1 から数えた列の番号」「一致で比べるには ="=entry" と書く」
/// 「文字の比較は大文字小文字を区別しない」（https://learn.microsoft.com/en-us/office/vba/api/excel.worksheetfunction.dsum、
/// 2026-12-06 に読んだ。support.microsoft.com の頁は 403 で読めなかった）。
/// FIXME: 演算子の無い文字を前方一致にすること、行と列の組み方、次のエラーの条件は、文書に無く、覚えに頼った。
/// 実機で確かめていない。field が見つからなければ #VALUE!、DGET は当たる行が無ければ #VALUE!、2 行以上なら #NUM!。
/// FIXME: 見出しが database のどの列にも無い条件（計算した条件。式で 1 行目のデータを指して真偽を返す）は扱えず、
/// 空でない条件のセルがあれば #VALUE! にする。セルの式を見られないため。

///|
/// database.mbt の関数を呼ぶ。名前が無ければ None。
fn dispatch_database(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val? raise Fail {
  let code = match name {
    "DAVERAGE" => 1
    "DCOUNT" => 2
    "DCOUNTA" => 3
    "DMAX" => 4
    "DMIN" => 5
    "DPRODUCT" => 6
    "DSTDEV" => 7
    "DSTDEVP" => 8
    "DSUM" => 9
    "DVAR" => 10
    "DVARP" => 11
    "DGET" => 0
    _ => return None
  }
  check_argc(args, 3, 3)
  let db = grid_arg(args, 0, ctx)
  let crit = grid_arg(args, 2, ctx)
  let matched = db_matches(db, crit, ctx)
  // DCOUNT と DCOUNTA は field を省ける。省けば当たった行を数える
  if absent(args, 1) {
    if code == 2 || code == 3 {
      return Some(num(matched.length().to_double()))
    }
    raise Fail(Value)
  }
  let col = db_field(db, value_arg(args, 1, ctx))
  let vals = matched.map(i => db[i][col])
  if code == 0 {
    return Some(
      match vals {
        [] => raise Fail(Value)
        [v] => Scalar(v)
        _ => raise Fail(Num)
      },
    )
  }
  Some(num(aggregate_values(code, vals, false, None)))
}

///|
/// field の列（0 から）。数なら 1 から数えた番号、文字なら見出しの名前。見つからなければ #VALUE!。
fn db_field(
  db : Array[Array[@core.Value]],
  f : @core.Value,
) -> Int32 raise Fail {
  let w = db[0].length()
  match f {
    Number(x) => {
      let i = x.floor()
      if i < 1.0 || i > w.to_double() {
        raise Fail(Value)
      }
      i.to_int() - 1
    }
    Text(s) =>
      match db_column(db, s) {
        Some(i) => i
        None => raise Fail(Value)
      }
    _ => raise Fail(Value)
  }
}

///|
/// 見出しが label の列（0 から）。大文字小文字を区別しない。
fn db_column(db : Array[Array[@core.Value]], label : String) -> Int32? {
  for j, h in db[0] {
    if h is Text(t) && text_compare(t, label) == 0 {
      return Some(j)
    }
  }
  None
}

///|
/// 条件に当たる database の行（0 から。見出しの行は除く）。
fn db_matches(
  db : Array[Array[@core.Value]],
  crit : Array[Array[@core.Value]],
  ctx : Ctx,
) -> Array[Int32] raise Fail {
  // 条件の各行を、(列, 条件) の組の並びにする
  let rules : Array[Array[(Int32, Criteria)]] = []
  for r in 1..<crit.length() {
    let row = []
    for j, c in crit[r] {
      if c is Empty {
        continue
      }
      let label = match crit[0][j] {
        Text(s) => s
        Number(_) | Bool(_) as v => to_text(v)
        Error(e) => raise Fail(e)
        Empty => raise Fail(Value)
      }
      guard db_column(db, label) is Some(col) else { raise Fail(Value) }
      row.push((col, db_criteria(c, ctx.env.today)))
    }
    rules.push(row)
  }
  let out = []
  for i in 1..<db.length() {
    if rules
      .iter()
      .any(row => row.iter().all(rc => rc.1.matches(db[i][rc.0], ctx.env.today))) {
      out.push(i)
    }
  }
  out
}

///|
/// 条件のセルの値を読む。演算子の無い文字は、その文字で始まる値に当たる。
fn db_criteria(c : @core.Value, today : Int32) -> Criteria {
  let crit = parse_criteria(c, today)
  match (c, crit) {
    (Text(s), Str(Eq, p)) if !s.has_prefix("=") => Str(Eq, p + "*")
    _ => crit
  }
}
