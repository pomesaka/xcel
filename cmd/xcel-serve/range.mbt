///|
/// GET /api/range の返事。base（クエリの文字。無ければ ""）を付けると、書き込みの base と同じく（Edits::admit）、その版の後に番地のずれる編集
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
  // 読む口なので、確かめた証（版を上げるのに要る）は使わない
  if edits.admit(b) is Err(r) {
    return (r.status, r.to_json())
  }
  range_input_json(state, sheet, range)
}

///|
/// GET /api/region の返事。at（A1 の形）を含み空の行と列で囲まれた範囲（@view.current_region）と、1 行目を見出しと
/// 推すか（@view.guess_header）、シートのセルを含む最小の範囲（used。セルが無ければ null）。画面が 1 つのセルから
/// 並べ替えるときに並べる範囲を、⌘A で選ぶ範囲を、フィルターを付ける範囲を決めるのに使う。
fn region_reply(sheet : @core.Sheet, at : String) -> (Int32, Json) {
  guard parse_at(at) is Some(cell) else { return bad_at() }
  let r = @view.current_region(sheet, cell)
  (
    200,
    {
      "range": Json::string(r.to_a1()),
      "header": Json::boolean(@view.guess_header(sheet, r)),
      "used": match sheet.used_range() {
        Some(u) => Json::string(u.to_a1())
        None => Json::null()
      },
    },
  )
}

///|
/// クエリの at（A1 の形。小文字も読む）。
fn parse_at(at : String) -> @core.CellRef? {
  @core.CellRef::parse(at.to_upper())
}

///|
/// at を読めなかったときの返事。
fn bad_at() -> (Int32, Json) {
  (400, error_json("at にセルの番地（B3 など）を渡す"))
}

///|
/// GET /api/edge の返事。at（A1 の形）から dir（up、down、left、right）の向きへ、値の端まで動いた先（@view.edge）。
/// 画面の ⌘矢印が、読み込んでいない塊のセルも見て動く先を決めるのに使う。
fn edge_reply(sheet : @core.Sheet, at : String, dir : String) -> (Int32, Json) {
  guard parse_at(at) is Some(cell) else { return bad_at() }
  guard @view.EdgeDir::parse(dir) is Some(d) else {
    return (
      400,
      error_json("dir に up、down、left、right のどれかを渡す"),
    )
  }
  (200, { "at": Json::string(@view.edge(sheet, cell, d).to_a1()) })
}

///|
/// GET /api/fill-down の返事。range（A1 の形）のフィルのハンドルをダブルクリックしたときに下へ埋める範囲
/// （@view.fill_down_target）。埋めなければ null。画面が、読み込んでいない塊のセルも見て決めるのに使う。
fn fill_down_reply(sheet : @core.Sheet, range : String) -> (Int32, Json) {
  guard @core.Range::parse(range.to_upper()) is Some(r) else {
    return (400, error_json("range に範囲（B2:D4 か B2）を渡す"))
  }
  let target : Json = match @view.fill_down_target(sheet, r) {
    Some(t) => Json::string(t.to_a1())
    None => Json::null()
  }
  (200, { "range": target })
}
