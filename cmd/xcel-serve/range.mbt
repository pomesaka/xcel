///|
/// GET /api/range の返事。base（クエリの文字。無ければ ""）を付けると、check_base と同じく、その版の後に番地のずれる編集
/// （行と列の挿入と削除、移動、並べ替え、シートの編集）があれば 409、今の版より新しければ 400 で断る。
/// 画面のコピーが、コピーしたときの版を付けて読み、ずれた後の別のセルを貼らないようにする（断られたら文字で貼る）。
fn range_reply(
  state : State,
  edits : Edits,
  sheet : @core.Sheet,
  range : String,
  base : String,
) -> (Int32, Json) {
  let b = if base == "" {
    None
  } else {
    match (@string.parse_int(base, radix=10) catch { _ => -1 }) {
      n if n >= 0 => Some(n)
      _ =>
        return (
          400,
          error_json("base に読んだ版（0 以上の整数）を渡す"),
        )
    }
  }
  if check_base(edits, b) is Some(r) {
    return (r.status, error_json(r.message))
  }
  range_input_json(state, sheet, range)
}

///|
/// GET /api/region の返事。at（A1 の形）を含み空の行と列で囲まれた範囲（@view.current_region）と、1 行目を見出しと
/// 推すか（@view.guess_header）。画面が 1 つのセルから並べ替えるときに、並べる範囲を決めるのに使う。
fn region_reply(sheet : @core.Sheet, at : String) -> (Int32, Json) {
  guard @core.CellRef::parse(at.to_upper()) is Some(cell) else {
    return (400, error_json("at にセルの番地（B3 など）を渡す"))
  }
  let r = @view.current_region(sheet, cell)
  (
    200,
    {
      "range": Json::string(r.to_a1()),
      "header": Json::boolean(@view.guess_header(sheet, r)),
    },
  )
}
