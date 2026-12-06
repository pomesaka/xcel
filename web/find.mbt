///|
/// 検索と置換の、DOM に触れない決まり。探す決まりそのもの（合うか、置き換えた文字）は @view.FindQuery が持ち、
/// サーバーの GET /api/find が開いているシートの合うセルを行の順に返す。ここは、返った一覧の中で次と前を選ぶこと、
/// 数の文、全部の置換の本文を決める。find_ui.mbt がこれを呼んで DOM と口に当てる。

///|
/// GET /api/find が返した、合うセル 1 つ。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct FoundCell {
  row : Int32
  col : Int32
  /// 数式バーの文字。置換はこれを書き換える
  input : String
}

///|
/// 返事を読む。形が違えば None。
fn found_of_reply(j : Json) -> (Array[FoundCell], Bool)? {
  guard j is Object(o) &&
    o.get("hits") is Some(Array(list)) &&
    o.get("truncated") is Some(True | False as t) else {
    return None
  }
  let out = []
  for h in list {
    guard h is Object(c) &&
      c.get("row") is Some(Number(r, ..)) &&
      c.get("col") is Some(Number(k, ..)) &&
      c.get("input") is Some(String(input)) else {
      return None
    }
    out.push({ row: r.to_int(), col: k.to_int(), input, })
  }
  Some((out, t is True))
}

///|
/// from のセルから forward（前は false）の向きへ、行の順（行の中は列の順）で次に合うセルの番号。
/// from のセル自身は飛ばし、端を越えたら反対の端から回る。合うセルが無ければ None。
/// hits は行の順に並んでいる（サーバーがその順で返す）。
fn find_step(
  hits : Array[FoundCell],
  from : (Int32, Int32),
  forward : Bool,
) -> Int32? {
  guard !hits.is_empty() else { return None }
  let after = (h : FoundCell) => {
    h.row > from.0 || (h.row == from.0 && h.col > from.1)
  }
  let before = (h : FoundCell) => {
    h.row < from.0 || (h.row == from.0 && h.col < from.1)
  }
  if forward {
    match hits.search_by(after) {
      Some(i) => Some(i)
      None => Some(0)
    }
  } else {
    let mut i = hits.length() - 1
    while i >= 0 {
      if before(hits[i]) {
        return Some(i)
      }
      i -= 1
    }
    Some(hits.length() - 1)
  }
}

///|
/// 1 つの置換で書き換えるセル。選んでいるセル cursor が合うセルならその番号、そうでなければ None
/// （書かずに次に合うセルを選ぶだけにする。Excel と同じく、見ていないセルを書き換えない）。
fn replace_target(hits : Array[FoundCell], cursor : (Int32, Int32)) -> Int32? {
  hits.search_by(h => h.row == cursor.0 && h.col == cursor.1)
}

///|
/// 検索の欄の横に出す数。at は選んでいるセルが何番目の合うセルか。
fn find_count_text(count : Int32, truncated : Bool, at : Int32?) -> String {
  if count == 0 {
    return "見つからない"
  }
  let total = if truncated {
    "\{group_digits(count)} 件以上"
  } else {
    "\{group_digits(count)} 件"
  }
  match at {
    Some(i) => "\{group_digits(i + 1)} / \{total}"
    None => total
  }
}

///|
/// 全部の置換で送る書き込み。合うセルの数式バーの文字を q.replace で書き換え、探したときの中身を expect に付ける
/// （探した後にほかで変わったセルは、サーバーが書かずに skipped で返す）。結合の左上でないセルは書かない。
/// 上限（@view.cell_write_limit）を超えるか、一覧が途中で切れていれば、送らずに理由を返す。
fn replace_all_writes(
  hits : Array[FoundCell],
  truncated : Bool,
  q : @view.FindQuery,
  replacement : String,
  merges : Array[Merge],
  date_system : @core.DateSystem,
  today~ : Int32?,
) -> Result[Array[@view.CellWrite], String] {
  if truncated || hits.length() > @view.cell_write_limit {
    return Err(
      "置換できない。合うセルが \{group_digits(@view.cell_write_limit)} を超える。探す文字を長くするか、セル全体の一致で絞る",
    )
  }
  let out = []
  for h in hits {
    let at : @core.CellRef = { row: h.row, col: h.col, }
    if in_merge_body(merges, at) {
      continue
    }
    guard q.replace(h.input, replacement) is Some(next) else { continue }
    let input = @view.parse_input(next, date_system~, today~)
    out.push(@view.CellWrite::{
      at,
      entry: input.entry,
      expect: Some(@view.parse_entry(h.input, date_system~)),
      style: input.num_fmt.map(n => @view.StyleWrite::Typed(n)),
      kind: None,
    })
  }
  Ok(out)
}
