///|
/// 書式の帯の「結合」と「解除」。選んだ範囲を POST /api/merge か /api/unmerge に送る。
/// 通った後の形は、届いた event: merge で取り直す（main.mbt の on_layout_event）。

///|
/// 範囲 m で「結合」と「解除」を押せるか。結合は 2 セル以上で、既にある結合に掛からない範囲（サーバーは重なる結合を断る）。
/// 解除は、範囲に結合が 1 つでも掛かっているとき。
fn merge_buttons(merges : Array[Merge], m : Merge) -> (Bool, Bool) {
  // サーバー（cmd/xcel-serve/merge.mbt）と同じ @core.Range::overlaps で重なりを決める
  let range = core_range(m)
  let touches = merges.iter().any(x => core_range(x).overlaps(range))
  let many = m.r0 != m.r1 || m.c0 != m.c1
  (many && !touches, touches)
}

///|
fn core_range(m : Merge) -> @core.Range {
  { start: m.top_left(), end: m.bottom_right(), }
}

///|
/// 範囲の左上のセル。
fn Merge::top_left(self : Merge) -> @core.CellRef {
  { row: self.r0, col: self.c0, }
}

///|
/// 範囲の右下のセル。
fn Merge::bottom_right(self : Merge) -> @core.CellRef {
  { row: self.r1, col: self.c1, }
}

///|
/// 帯の「結合」と「解除」を、今の選んだ範囲で押せるかに合わせる。シートを開いていなければ両方とも押せない。
fn render_merge(app : App) -> Unit {
  match app.sheet {
    Some(sv) => {
      let m = app.range(sv)
      let (can_merge, can_unmerge) = merge_buttons(sv.merges, m)
      render_merge_buttons(can_merge, can_unmerge, merge_title(m, can_unmerge))
    }
    None => render_merge_buttons(false, false, merge_title_default)
  }
}

///|
let merge_title_default = "選んだ範囲を結合"

///|
/// 「結合」の title。押せないときは理由と、どうすれば押せるかを出す。
fn merge_title(m : Merge, touches : Bool) -> String {
  if touches {
    "結合したセルを含む範囲は結合できない。先に「解除」を押す"
  } else if m.r0 == m.r1 && m.c0 == m.c1 {
    "結合するには 2 つ以上のセルを選ぶ"
  } else {
    merge_title_default
  }
}

///|
/// 断られたときに帯に出す文。blocking は塞いでいるセルの番地（サーバーが先頭の 20 個まで返す）。
fn merge_fail_text(
  op : @view.MergeOp,
  status : Int32,
  why : String,
  blocking : Array[String],
) -> String {
  let what = if op is Merge { "結合" } else { "解除" }
  let cells = if blocking.is_empty() {
    ""
  } else {
    "（" + blocking.join("、") + "）"
  }
  "\{what}できなかった（\{status}）: " + why + cells
}

///|
/// 選んだ範囲を結合するか、範囲に掛かる結合を外す。
fn merge_selection(app : App, op : @view.MergeOp) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let m = app.range(sv)
  let (can_merge, can_unmerge) = merge_buttons(sv.merges, m)
  if (op is Merge && !can_merge) || (op is Unmerge && !can_unmerge) {
    return
  }
  let body : @view.MergeBody = {
    sheet: sv.name,
    range: core_range(m),
    base: Some(app.version),
  }
  let label = sheet_address(sv, m)
  post_json(
    @view.Route::Merge(op).path(),
    app.token,
    app.client,
    body.to_json().stringify(),
    fn(status, text) {
      let reply = @json.parse(text) catch { _ => Json::null() }
      if status != 200 {
        let blocking = match field(reply, "blocking") {
          Some(Array(list)) => list.filter_map(b => str(Some(b)))
          _ => []
        }
        app.edit_error = merge_fail_text(
          op,
          status,
          str(field(reply, "error")).unwrap_or(text),
          blocking,
        )
        show_errors(app)
        return
      }
      note_version(app, reply)
      if app.edit_error != "" {
        app.edit_error = ""
        show_errors(app)
      }
      announce(
        if op is Merge {
          "\{label} を結合した"
        } else {
          "\{label} の結合を解除した"
        },
        false,
      )
    },
  )
}

///|
/// セル at を代表するセル。結合の中は、どこでも左上のセル（メモも印も、選んだときの打つ先も左上）。
fn merge_origin(ms : Array[Merge], at : @core.CellRef) -> @core.CellRef {
  match merge_at(ms, at.row, at.col) {
    Some(m) => m.top_left()
    None => at
  }
}
