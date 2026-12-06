///|
/// 1 回に情報（大きさ、隠れ）を替えられる行か列の数。列は全部（16,384 本）が収まる。
pub let line_limit : Int32 = 65536

///|
/// 行か列の情報を替える口（大きさ、隠れ）の本文に共通の欄。
priv struct LineSpan {
  sheet : String
  at : Int32
  count : Int32
  base : Int32?
}

///|
/// 本文の sheet、at、count（既定 1）、base を読む。行か列の数は 1 回に line_limit 本まで。
fn parse_line_span(
  j : Json,
  axis : @core.Axis,
) -> Result[(Map[String, Json], LineSpan), String] {
  let (o, sheet, base) = match parse_line_head(j) {
    Ok(r) => r
    Err(m) => return Err(m)
  }
  let (at, count) = match parse_line_range(o, axis) {
    Ok(r) => r
    Err(m) => return Err(m)
  }
  match check_line_limit(axis, count) {
    Some(m) => Err(m)
    None => Ok((o, { sheet, at, count, base, }))
  }
}

///|
/// 本文の sheet と base を読む。
fn parse_line_head(
  j : Json,
) -> Result[(Map[String, Json], String, Int32?), String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  let base = match o.get("base") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "base") {
        Some(b) => Some(b)
        None =>
          return Err("base に読んだ版（0 以上の整数）を書く")
      }
  }
  Ok((o, sheet, base))
}

///|
/// o の at と count（既定 1）を読み、シートの中に収まるかを確かめる。
fn parse_line_range(
  o : Map[String, Json],
  axis : @core.Axis,
) -> Result[(Int32, Int32), String] {
  let count = match o.get("count") {
    None => Some(1)
    Some(_) => int_field(o, "count")
  }
  guard int_field(o, "at") is Some(at) && count is Some(count) && count >= 1 else {
    return Err(
      "at に 0 以上の整数、count に 1 以上の整数を書く",
    )
  }
  let (lines, label) = match axis {
    Rows => (@core.MAX_ROWS, "行")
    Cols => (@core.MAX_COLS, "列")
  }
  guard at.to_int64() + count.to_int64() <= lines.to_int64() else {
    return Err(
      "範囲がシートの外に出る（\{label}は \{lines} 本まで）",
    )
  }
  Ok((at, count))
}

///|
/// 1 回に替える行か列の数 count が line_limit を超えれば、断る文。
fn check_line_limit(axis : @core.Axis, count : Int32) -> String? {
  // 行ごとに行の情報を作るので、シート全体の行（約 100 万本）を 1 回で替えさせない
  guard count > line_limit else { return None }
  let label = match axis {
    Rows => "行"
    Cols => "列"
  }
  Some("\{label}は 1 回に \{line_limit} 本まで（\{count} 本ある）")
}
