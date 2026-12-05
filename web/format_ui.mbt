///|
/// 書式の帯の操作。選んだ範囲の全部のセルに、POST /api/format で 1 つの項目を当てる。元に戻すは書式の 1 歩（Step::Format）。

///|
/// 帯の 1 つの操作。
#derive(Eq, Debug)
priv enum FormatAction {
  /// 太字を切り替える（⌘B）。打つ先のセルが太字なら外し、そうでなければ付ける（Excel と同じ）
  ToggleBold
  /// 塗り。`#RRGGBB` か `none`（塗りを外す）
  Fill(String)
  /// 横の揃え。`general` `left` `center` `right`
  Align(String)
  /// 表示の形式の文字（`0.00`、`yyyy/mm/dd`）
  NumFmt(String)
}

///|
/// 操作を、範囲に当てる書式の差分にする。cursor_bold は打つ先のセルが太字か。読めない塗りか揃えの綴りは None。
fn format_patch(
  action : FormatAction,
  cursor_bold : Bool,
) -> @core.FormatPatch? {
  let none : @core.FormatPatch = {
    num_fmt: None,
    bold: None,
    fill: None,
    horizontal: None,
  }
  match action {
    ToggleBold => Some({ ..none, bold: Some(!cursor_bold), })
    Fill(s) => @view.parse_fill(s).map(f => { ..none, fill: Some(f), })
    Align(s) => @view.parse_align(s).map(a => { ..none, horizontal: Some(a), })
    NumFmt(code) => Some({ ..none, num_fmt: Some(code), })
  }
}

///|
/// 打つ先のセルが太字か。塊がまだ届いていなければ太字でないと見る（付ける側に倒れても、もう一度押せば外せる）。
fn cursor_bold(sv : SheetView, sel : Selection) -> Bool {
  match sv.cell(sel.cursor.0, sel.cursor.1) {
    Some(d) => (d.flags & flag_bold) != 0
    None => false
  }
}

///|
/// 選んだ範囲に書式を当てる。広すぎる範囲は送らず帯に断りを出す（サーバーも断るが、送る前に分かる）。
fn format_selection(app : App, action : FormatAction) -> Unit {
  guard app.sheet is Some(sv) else { return }
  if app.editing {
    return
  }
  let m = app.range(sv)
  let area = (m.r1 - m.r0 + 1).to_int64() * (m.c1 - m.c0 + 1).to_int64()
  if area > @view.format_cell_limit.to_int64() {
    app.edit_error = "書式を変えられるのは \{@view.format_cell_limit} セルまで。範囲を狭めて当て直す"
    show_errors(app)
    return
  }
  guard format_patch(action, cursor_bold(sv, app.sel)) is Some(patch) else {
    return
  }
  let body = @view.FormatBody::Apply(
    sheet=sv.name,
    range={ start: { row: m.r0, col: m.c0, }, end: { row: m.r1, col: m.c1, }, },
    patch~,
    client=app.client,
    base=Some(app.version),
  )
  send_step(
    app,
    "/api/format",
    body.to_json(),
    fn(step) { app.history.wrote(step) },
    fn() { () },
  )
}
