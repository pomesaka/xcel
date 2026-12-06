///|
/// セルを選んで直す操作を DOM に当てる。キーから何をするかは edit.mbt の key_action が決める。

///|
/// 番地（B3 など）。
fn address(r : Int32, c : Int32) -> String {
  col_letters(c) + (r + 1).to_string()
}

///|
/// シート sv の範囲 m の番地。結合と、行か列を丸ごと選んだかを、sv の今の形で決める。
fn sheet_address(sv : SheetView, m : Merge) -> String {
  range_address(sv.merges, m, sv.rows.count(), sv.cols.count())
}

///|
/// セル (r, c) を描く位置（格子の左上からの CSS ピクセル。x, y, 幅, 高さ）。結合したセルは結合の全体。
fn cell_rect(
  sv : SheetView,
  r : Int32,
  c : Int32,
) -> (Double, Double, Double, Double) {
  let (r0, c0, r1, c1) = match merge_at(sv.merges, r, c) {
    Some(m) => (m.r0, m.c0, m.r1, m.c1)
    None => (r, c, r, c)
  }
  let pos = scroll_pos()
  (
    col_x(sv, c0, pos[0]),
    row_y(sv, r0, pos[1]),
    sv.cols.start(c1 + 1) - sv.cols.start(c0),
    sv.rows.start(r1 + 1) - sv.rows.start(r0),
  )
}

///|
/// 格子の左上からの、列 c の左端（行 r の上端）の位置。固定していない列（行）はスクロールした分だけずらす。
fn col_x(sv : SheetView, c : Int32, scroll : Double) -> Double {
  gutter_w + sv.cols.start(c) - (if c >= sv.freeze_cols { scroll } else { 0.0 })
}

///|
fn row_y(sv : SheetView, r : Int32, scroll : Double) -> Double {
  gutter_h + sv.rows.start(r) - (if r >= sv.freeze_rows { scroll } else { 0.0 })
}

///|
/// 今の選んだ範囲。
fn App::range(self : App, sv : SheetView) -> Merge {
  self.sel.range(sv.merges)
}

///|
/// 打つ先のセル。
fn App::cursor(self : App) -> @core.CellRef {
  { row: self.sel.cursor.0, col: self.sel.cursor.1, }
}

///|
/// 選んだ範囲を薄く塗り（選んだセルは塗らない）、範囲と選んだセルの枠を描き、editor を選んだセルの上に置く。draw の最後に呼ぶ。
/// FIXME: 固定した行か列をまたぐ範囲は、スクロールすると固定の側とずれた 1 つの長方形で描く
fn draw_selection(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let (x, y, w, h) = cell_rect(sv, app.sel.cursor.0, app.sel.cursor.1)
  let m = app.range(sv)
  let pos = scroll_pos()
  let (cx, cy) = clip_origin(sv, m.r0, m.c0)
  clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
  let rx = col_x(sv, m.c0, pos[0])
  let ry = row_y(sv, m.r0, pos[1])
  let rw = col_x(sv, m.c1 + 1, pos[0]) - rx
  let rh = row_y(sv, m.r1 + 1, pos[1]) - ry
  let single = rw <= w && rh <= h
  if !single {
    // 選んだセルの周りの 4 つの帯を塗る（選んだセルは白のまま、どこに打つかが分かる）
    let ctx = app.ctx
    fill_rect(ctx, rx, ry, rw, y - ry, range_fill)
    fill_rect(ctx, rx, y + h, rw, ry + rh - y - h, range_fill)
    fill_rect(ctx, rx, y, x - rx, h, range_fill)
    fill_rect(ctx, x + w, y, rx + rw - x - w, h, range_fill)
    stroke_rect(
      ctx,
      rx + 1.0,
      ry + 1.0,
      rw - 1.0,
      rh - 1.0,
      selection_color,
      2.0,
    )
    stroke_rect(ctx, x + 0.5, y + 0.5, w - 1.0, h - 1.0, selection_color, 1.0)
  } else {
    stroke_rect(
      app.ctx,
      x + 1.0,
      y + 1.0,
      w - 1.0,
      h - 1.0,
      selection_color,
      2.0,
    )
  }
  draw_fill_handle(app, sv)
  clip_end(app.ctx)
  place_editor(
    x,
    y,
    w,
    h,
    app.editing,
    "セル " + address(app.sel.cursor.0, app.sel.cursor.1),
  )
  // ▼ は格子の見える所（見出しと固定した行と列の外、画面の内）に収まるときだけ出す。DOM なので canvas の切り抜きが効かない
  let (ox, oy) = clip_origin(sv, app.sel.cursor.0, app.sel.cursor.1)
  let fits = x + w >= ox && y >= oy && x + w + dropdown_w <= vw && y + h <= vh
  place_dropdown(x + w, y, h, fits && app.dropdown_choices() is Some(_), () => {
    open_dropdown(app)
  })
}

///|
/// ▼ の幅（CSS ピクセル）。dom_validation.mbt の place_dropdown が同じ幅で置く。
let dropdown_w : Double = 16.0

///|
/// 選んだ範囲の塗り（selection_color を薄くしたもの）。
let range_fill = "rgba(31, 122, 77, 0.12)"

///|
let selection_color = "#1f7a4d"

///|
/// 次の選択を画面に当てる。shown のセルが見えるようスクロールし、番地の欄を範囲の番地にする。
/// load なら数式バーに打つ先の中身を取り直す（範囲を広げるだけの操作は打つ先が変わらないので取らない）。
/// 番地の右のコメントの印は打つ先に、パネルは範囲に合わせて描き直す。前の選ぶ操作の断り（move_error）は消す。
/// 人の操作（押す、キー）で選択を変えるときは、selection.mbt の関数で次の Selection を作ってから、ここを通す。
/// 行と列の編集とつなぎ直しは人の操作でないので、スクロールせずに app.sel を入れ替え、番地の欄は reload_layout が出す。
fn apply_selection(
  app : App,
  sv : SheetView,
  next : Selection,
  shown : (Int32, Int32),
  load~ : Bool,
) -> Unit {
  app.sel = next
  if app.move_error != "" {
    app.move_error = ""
    show_errors(app)
  }
  show_cell(app, sv, shown.0, shown.1)
  set_address(sheet_address(sv, app.range(sv)))
  render_merge(app)
  if load {
    load_input(app)
  }
  render_comments(app, "")
  schedule(app)
}

///|
/// セルを選ぶ。見えない所ならスクロールして見せ、数式バーに中身を出す。
fn select_cell(app : App, r : Int32, c : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let next = Selection::at(sv.merges, r, c)
  apply_selection(app, sv, next, next.cursor, load=true)
}

///|
/// 範囲を選ぶ。選んだセルは左上、動く角は右下。
fn select_range(
  app : App,
  r0 : Int32,
  c0 : Int32,
  r1 : Int32,
  c1 : Int32,
) -> Unit {
  select_cell(app, r0, c0)
  if r1 != r0 || c1 != c0 {
    extend_selection(app, r1, c1)
  }
}

///|
/// 打つ先を残して、範囲の動く角を (r, c) にする（Shift を押しながら押す、ドラッグ）。
fn extend_selection(app : App, r : Int32, c : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  apply_selection(app, sv, app.sel.widen_to(r, c), (r, c), load=false)
}

///|
/// セル (r, c) が見えるようにスクロールする。
fn show_cell(app : App, sv : SheetView, r : Int32, c : Int32) -> Unit {
  let size = fit_canvas(app.ctx)
  let pos = scroll_pos()
  let nx = scroll_to_show(
    sv.cols,
    sv.freeze_cols,
    c,
    size[0] - gutter_w,
    pos[0],
  )
  let ny = scroll_to_show(
    sv.rows,
    sv.freeze_rows,
    r,
    size[1] - gutter_h,
    pos[1],
  )
  if nx != pos[0] || ny != pos[1] {
    set_scroll(nx, ny)
  }
}

///|
/// 帯の高さが delta 変わり、格子の縦の長さが逆に delta 変わった後、その前に見えていた打つ先のセルを見えるままにする。
fn keep_cursor(app : App, delta : Double) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let size = fit_canvas(app.ctx)
  let pos = scroll_pos()
  let ny = scroll_to_keep(
    sv.rows,
    sv.freeze_rows,
    app.sel.cursor.0,
    size[1] - gutter_h,
    delta,
    pos[1],
  )
  if ny != pos[1] {
    set_scroll(pos[0], ny)
  }
}

///|
/// セル (r, c) を、格子の縦の中央に来るようにスクロールする。横は見えるだけ動かす（show_cell と同じ）。
fn center_cell(app : App, sv : SheetView, r : Int32, c : Int32) -> Unit {
  let size = fit_canvas(app.ctx)
  let pos = scroll_pos()
  let nx = scroll_to_show(
    sv.cols,
    sv.freeze_cols,
    c,
    size[0] - gutter_w,
    pos[0],
  )
  let ny = scroll_to_center(
    sv.rows,
    sv.freeze_rows,
    r,
    size[1] - gutter_h,
    pos[1],
  )
  if nx != pos[0] || ny != pos[1] {
    set_scroll(nx, ny)
  }
}

///|
/// 選んだセルの中身（数式バーの文字）を取る。編集していなければ数式バーに出す。
/// 届くまでは input_ready が偽で、数式バーは空にしておく（前のセルの中身を出したまま打たせない）。
/// 届く前に今の中身からの編集（F2、ダブルクリック、数式バーに打つ）を始めていたら、届いた中身の後ろに、
/// その間に打った文字を足す（edit_when_ready）。
fn load_input(app : App) -> Unit {
  guard app.sheet is Some(sv) else { return }
  app.select_seq += 1
  app.input_ready = false
  app.format_now = None
  app.rule = None
  app.rule_stale = false
  if !app.editing {
    set_bar_text("")
  }
  set_google_source("")
  app.note_sel = None
  let seq = app.select_seq
  let url = "/api/cell?name=" +
    encode_component(sv.name) +
    "&at=" +
    address(app.sel.cursor.0, app.sel.cursor.1)
  fetch_text(url, app.token, fn(status, body) {
    if seq != app.select_seq {
      return
    }
    let j = @json.parse(body) catch { _ => Json::null() }
    app.input = if status == 200 {
      str(field(j, "input")).unwrap_or("")
    } else {
      ""
    }
    app.input_ready = true
    if status == 200 {
      app.note_sel = field(j, "note").map(n => {
        at: (app.sel.cursor.0, app.sel.cursor.1),
        note: n,
      })
      set_google_source(google_label(field(j, "google")))
      app.format_now = FormatState::of_reply(j)
      render_format(app)
      app.rule = CellRule::of_json(
        field(j, "validation"),
        if app.date1904 {
          Date1904
        } else {
          Date1900
        },
        today=app.today,
      )
      // ▼ を出し直す
      schedule(app)
    }
    if app.edit_when_ready {
      app.edit_when_ready = false
      set_input_text(app.input + input_text_now())
      // 打っていた欄（セルか数式バー）にカーソルを残す
      if app.edit_in_bar {
        caret_to_end_in_bar()
      } else {
        caret_to_end()
      }
    } else if !app.editing {
      set_bar_text(app.input)
    }
    // ⌘-クリックで選んだセルのリンクを開く。ブックの中の行き先は選び直すので、このセルの中身を出し終えてから
    if status == 200 && seq == app.follow_seq {
      follow_link(app, j)
    }
  })
}

///|
/// 編集を始める。keep なら今の中身から（F2、ダブルクリック）、そうでなければ空から。
/// 中身がまだ届いていなければ、空で始めて、届いたときに前へ足す（load_input）。
fn start_edit(app : App, keep : Bool) -> Unit {
  if app.checking {
    return
  }
  app.editing = true
  app.edit_in_bar = false
  app.point_keys = false
  if keep && !app.input_ready {
    app.edit_when_ready = true
    set_input_text("")
  } else {
    set_input_text(if keep { app.input } else { "" })
  }
  caret_to_end()
  show_cursor(app)
  schedule(app)
}

///|
/// 打つ先のセルが見えるようスクロールする（Excel と同じく、セルで打ち始めると打つ先まで戻る）。選んだ後に格子をスクロールして
/// 打つ先が画面の外にあると、打った文字が見えないため。
fn show_cursor(app : App) -> Unit {
  guard app.sheet is Some(sv) else { return }
  show_cell(app, sv, app.sel.cursor.0, app.sel.cursor.1)
}

///|
/// 編集を終える（確定でも取り消しでも）。editor は空に、数式バーは選んだセルの中身に戻す。
fn end_edit(app : App) -> Unit {
  app.editing = false
  app.point = None
  app.point_drag = false
  app.point_keys = false
  app.suggest = None
  app.suggest_hidden = false
  app.edit_when_ready = false
  set_input_text("")
  set_bar_text(if app.input_ready { app.input } else { "" })
  // 数式バーを書いた後に取り直す（取り直しの返事が数式バーを今の中身にする）
  clear_clash(app)
  focus_editor()
  schedule(app)
}

///|
/// 打った文字で選んだセルを書き、(dr, dc) だけ動く。
fn commit(app : App, dr : Int32, dc : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  // 中身が届く前の確定は待つ（届いた中身の前に足す前に書くと、打った文字だけが書かれる）。
  // Enter、Tab、別のセルを押す、のどの道もここを通る
  if app.edit_when_ready {
    return
  }
  let text = input_text_now()
  let at = app.cursor()
  // 規則が掛かっているか、まだ分からない（/api/cell が届く前に打った）なら、書く前にサーバーで確かめる
  let check = !app.input_ready || app.rule is Some(_) || app.rule_stale
  // 打っている間にほかの書き手がこのセルを書いていれば、打ち始めた中身を expect に付けて送る
  let clash = match app.clash {
    Some(c) if c.sheet == sv.name && c.at == at =>
      Some({ clash: c, typed: text, })
    _ => None
  }
  // 打ったものを先に数式バーの中身にしておく（返事が来て取り直すまでの間）
  app.input = text
  end_edit(app)
  let input = @view.parse_input(
    text,
    date_system=if app.date1904 { Date1904 } else { Date1900 },
    today=app.today,
  )
  if check {
    check_then_write(app, sv.name, at, text, input, clash?)
  } else {
    write_entry(app, sv.name, at, input, clash?)
  }
  advance(app, dr, dc)
}

///|
/// Enter と Tab。範囲を選んでいれば、範囲を残して打つ先だけを範囲の中で送る。1 つのセルなら move_selection と同じ。
fn advance(app : App, dr : Int32, dc : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let next = app.sel.advance(sv.rows, sv.cols, sv.merges, dr, dc)
  apply_selection(app, sv, next, next.cursor, load=true)
}

///|
fn move_selection(app : App, dr : Int32, dc : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let next = app.sel.move_by(sv.rows, sv.cols, sv.merges, dr, dc)
  apply_selection(app, sv, next, next.cursor, load=true)
}

///|
/// 選んだ範囲のセルを全部消す。1 つの書き込みにまとめるので、元に戻すも 1 回で全部戻る。
/// 空のセルはサーバーが書かずに飛ばす。広すぎる範囲は送らず、帯に断りを出す。
fn clear_range(app : App, sv : SheetView) -> Unit {
  let m = app.range(sv)
  let area = (m.r1 - m.r0 + 1).to_int64() * (m.c1 - m.c0 + 1).to_int64()
  if area > clear_max.to_int64() {
    app.edit_error = "消せるのは \{clear_max} セルまで。範囲を狭めて消し直す"
    show_errors(app)
    return
  }
  let cells : Array[@view.CellWrite] = []
  for r in m.r0..<=m.r1 {
    for c in m.c0..<=m.c1 {
      cells.push({
        at: { row: r, col: c, },
        entry: Value(Empty),
        expect: None,
        style: None,
        kind: None,
      })
    }
  }
  let body : @view.SetBody = {
    sheet: sv.name,
    cells,
    client: app.client,
    base: Some(app.version),
    undoes: None,
  }
  send_set(app, body.to_json(), fn(step) { app.history.wrote(step) }, fn() {
    ()
  })
}

///|
/// 一度に消せるセルの数。全部の行や列を選んで消すと、本文が何 MB にもなるため。
let clear_max : Int32 = 10000

///|
/// 1 つのセルを書く。書く文字が改行を含むか折り返して、今の行に収まらなければ、書いた後に行を伸ばす（send_fit）。
/// 画面から確定した書き込みだけがここを通る。SSE で届いたほかの書き込み（エージェントの xcel set など）では伸ばさない
/// （サーバーは文字から大きさを見積もらず、画面の無い書き込みの高さは決められないため）。
/// clash があれば（打っている間にほかの書き手がこのセルを書いた）、expect を付けて送り、断られたら打った文で編集に戻る。
fn write_entry(
  app : App,
  sheet : String,
  at : @core.CellRef,
  input : @view.Input,
  note? : String,
  clash? : ClashCommit,
) -> Unit {
  let fit = fit_of_entry(app, sheet, at, input.entry)
  let body = entry_body(
    sheet,
    at,
    input,
    app.client,
    app.version,
    clash.map(c => c.clash.commit_expect()),
  )
  send_set(
    app,
    body.to_json(),
    fn(step) {
      match fit {
        Some(h) => send_fit(app, sheet, at.row, h, step)
        None => app.history.wrote(step)
      }
    },
    fn() { () },
    note?,
    on_reply=reply => {
      // 編集に戻れたら、断りは札が伝えるので、帯の断りの文（send_step が出した）は消す
      if clash is Some(c) &&
        clash_refused(reply, at) is Some(now) &&
        clash_refused_back(app, c.clash, now, c.typed) {
        app.edit_error = note.unwrap_or("")
        show_errors(app)
      }
    },
  )
}

///|
/// at に文字の値 entry を書いた後に要る行の高さ（ポイント）。今の行に収まるか、伸ばさないセル（式、数、結合の中、隠した行）なら None。
/// 折り返すかは、今のセルの書式か、改行を含む文字（サーバーが折り返しを当てる。書式を足せないブックでは当てない）で決める。
fn fit_of_entry(
  app : App,
  sheet : String,
  at : @core.CellRef,
  entry : @view.Entry,
) -> Double? {
  guard app.sheet is Some(sv) && sv.name == sheet else { return None }
  let current = sv.rows.size(at.row)
  let flags = sv.cell(at.row, at.col).map(d => d.flags).unwrap_or(0)
  guard fit_text(
      entry,
      flags,
      app.can_format,
      merge_at(sv.merges, at.row, at.col) is Some(_),
      current,
    )
    is Some((t, wrap)) else {
    return None
  }
  let font = font_of(flags)
  fit_row_height(
    t,
    wrap,
    sv.cols.size(at.col) - 2.0 * pad,
    s => measure_text(app.ctx, s, font),
    current,
  )
}

///|
/// 値を書いた歩 step の後に、行 row を高さ height（ポイント）へ中身に合わせて伸ばし（POST /api/rows/height の fit）、
/// 値と高さを 1 歩にして積む。手で決めた高さの行はサーバーが変えず、そのときは値だけの歩を積む。
/// 送っている間は writing を上げ、その間の元に戻すは返事の後に回す（値だけの歩を戻してしまわないため）。
fn send_fit(
  app : App,
  sheet : String,
  row : Int32,
  height : Double,
  step : Step,
) -> Unit {
  let body = @view.SizeBody::single(
    sheet,
    Rows,
    { ..size_span(row, Some(height)), fit: true, },
    // send_step が値の返事の版を note_version で覚えてから on_step（ここ）を呼ぶので、書いた後の版
    Some(app.version),
  )
  let path = @view.size_path(Rows)
  let json = body.to_json()
  // 本文の行の番号が指す並びの版。送った後に行が動けば、この歩の高さは pop_sendable が外す
  let layout = app.layout
  // 値の歩は先に積み、高さの返事で同じ歩を差し替える（返事を待つ間に次の書き込みの歩が積まれても、順が入れ替わらない）
  app.history.wrote(step)
  app.writing += 1
  post_json(path, app.token, app.client, json.stringify(), fn(status, text) {
    app.writing -= 1
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status == 200 {
      note_version(app, reply)
      app.history.replace(step, with_fit(step, path, json, reply, layout~))
    } else {
      app.edit_error = "書いた文字に合わせて行の高さを変えられなかった（\{status}）: " +
        str(field(reply, "error")).unwrap_or(text)
      show_errors(app)
    }
    if app.writing == 0 && !app.queued_reverts.is_empty() {
      revert(app, app.queued_reverts.remove(0))
    }
  })
}

///|
/// POST /api/set を送る。send_step の書き込みの口。
fn send_set(
  app : App,
  body : Json,
  on_step : (Step) -> Unit,
  on_fail : () -> Unit,
  note? : String,
  on_reply? : (Json) -> Unit,
) -> Unit {
  send_step(app, SetApi, body, on_step, on_fail, note?, on_reply?)
}

///|
/// 書き込みか書式の口（api）へ送り、変えた分を 1 歩にして on_step に渡す。失敗したら on_fail を呼ぶ。
/// 失敗と、ほかで変わって変えなかったセルは帯に出す。通ったら note も帯に足し、on_reply に返事を渡す。
/// 送っている間は writing が正で、その間の元に戻すとやり直すは受けない（返事の前に戻すと、1 つ前の 1 歩を戻すため）。
fn send_step(
  app : App,
  api : Api,
  body : Json,
  on_step : (Step) -> Unit,
  on_fail : () -> Unit,
  note? : String,
  on_reply? : (Json) -> Unit,
) -> Unit {
  app.writing += 1
  post_json(api.path(), app.token, app.client, body.stringify(), fn(
    status,
    text,
  ) {
    app.writing -= 1
    // 待たせていた元に戻すとやり直すを、この返事を列に積んだ後で 1 つずつ流す
    defer (if app.writing == 0 && !app.queued_reverts.is_empty() {
      revert(app, app.queued_reverts.remove(0))
    })
    // 列が変わった（積んだか、断られて戻した）。通ったときは event でも描き直すが、断られたときは描かない
    defer render_band(app)
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      app.edit_error = api.fail_text(
        status,
        str(field(reply, "error")).unwrap_or(text),
      )
      show_errors(app)
      on_fail()
      return
    }
    note_version(app, reply)
    if step_of_reply(api, reply) is Some(step) {
      on_step(step)
    }
    app.edit_error = [skipped_text(reply), note.unwrap_or("")]
      .filter(t => t != "")
      .join("。")
    show_errors(app)
    load_input(app)
    if on_reply is Some(f) {
      f(reply)
    }
  })
}

///|
/// 返事か change の version を覚える。
fn note_version(app : App, j : Json) -> Unit {
  let v = num(field(j, "version")).to_int()
  if v > app.version {
    app.version = v
    render_save(app)
  }
}

///|
/// 番地のずれる編集の event（rows、move、sort、sheets）の版と same_rows（番地が今と同じ並びだった版）を覚える。
/// same_rows の無い event（古いサーバー）は、版だけを今の並びとする。前の event より古い event は覚えない。
fn shift_event(app : App, j : Json) -> Unit {
  guard field(j, "version") is Some(Number(v, ..)) else { return }
  let v = v.to_int()
  if v < app.layout {
    return
  }
  app.layout = v
  app.same_rows = match field(j, "same_rows") {
    Some(Array(list)) =>
      list.filter_map(x => {
        if x is Number(n, ..) {
          Some(n.to_int())
        } else {
          None
        }
      })
    _ => [v]
  }
}

///|
/// 元に戻す（undo）かやり直す（redo）。列の先頭の書き込みを、書く前の中身に戻す。
/// 手順はシートを持つので、別のシートを開いていても、書いたシートで戻す（Excel と同じくブック全体の列）。
/// 書き込みの返事を待っている間は、押した順に控えて、返事の後に戻す（返事の前に戻すと、1 つ前の書き込みを戻すため）。
/// 送れなかったときは列に戻す。ほかで変わって書かなかったセルは、列に戻さない（次も同じく断られるため）。
fn revert(app : App, undo : Bool) -> Unit {
  if app.writing > 0 {
    app.queued_reverts.push(undo)
    return
  }
  let list = if undo { app.history.undo } else { app.history.redo }
  let (step, dropped) = app.history.pop_sendable(
    undo,
    same=app.same_rows,
    layout=app.layout,
  )
  if dropped_steps_text(dropped) is Some(text) {
    app.edit_error = text
    show_errors(app)
  }
  // 捨てた歩で列が変わったので、送らないときも帯を合わせる
  render_band(app)
  guard step is Some(step) else {
    if no_undo_hint(undo, dropped, app.agent.writes) is Some(text) {
      app.edit_error = text
      show_errors(app)
    }
    return
  }
  let push = fn(back : Step) {
    if undo {
      app.history.undone(back)
    } else {
      app.history.redone(back)
    }
  }
  if step is Write({ fit: Some(l), .. }) {
    revert_fitted(app, step, l, undo, push, s => list.push(s))
    return
  }
  if step is Lines(l) {
    send_lines(
      app,
      if undo {
        l.undo
      } else {
        l.redo
      },
      fn(v, last) {
        match next_line_step(l, undo, v, last) {
          Some(next) => push(Lines(next))
          // やり直した削除が、今度は戻せない（その間に表などが掛かった）
          None => app.edit_error = delete_blocked(last).unwrap_or("")
        }
        let note = restore_skipped_text(last)
        if note != "" {
          app.edit_error = note
        }
        show_errors(app)
      },
      fn() { list.push(step) },
    )
    return
  }
  send_step(app, step.api(), revert_request(step, app.client), push, fn() {
    list.push(step)
  })
}

///|
/// 値と高さの 1 歩 step（l はその高さの歩）を戻すかやり直す。元に戻すは高さを戻してから値を、やり直すは値を書いてから
/// 高さを送る。戻した歩を push（反対の列）に、戻せなかった歩を keep（元の列）に渡す。初めの送りが断られたら step を keep に戻す。
/// 元に戻すで値だけが断られたら、値の歩を keep に、戻した高さの歩を push に分ける。やり直すで高さだけが断られたら、値の歩だけを push に渡す。
fn revert_fitted(
  app : App,
  step : Step,
  l : LineStep,
  undo : Bool,
  push : (Step) -> Unit,
  keep : (Step) -> Unit,
) -> Unit {
  let plain = step.without_fit()
  let attach = (back : Step, fit : LineStep?) => {
    match back {
      Write(w) => Write({ ..w, fit, })
      _ => back
    }
  }
  if undo {
    send_lines(
      app,
      l.undo,
      fn(v, last) {
        let next = next_line_step(l, true, v, last)
        send_step(
          app,
          SetApi,
          revert_request(plain, app.client),
          back => push(attach(back, next)),
          fn() {
            keep(plain)
            if next is Some(n) {
              push(Lines(n))
            }
          },
        )
      },
      fn() { keep(step) },
    )
  } else {
    send_step(
      app,
      SetApi,
      revert_request(plain, app.client),
      back => {
        send_lines(
          app,
          l.redo,
          fn(v, last) { push(attach(back, next_line_step(l, false, v, last))) },
          fn() { push(back) },
        )
      },
      fn() { keep(step) },
    )
  }
}

///|
/// editor か数式バーのキー。true を返すと、ブラウザの既定の動きを止める。
fn on_key(
  app : App,
  key : String,
  shift : Bool,
  cmd : Bool,
  alt : Bool,
  from_bar : Bool,
) -> Bool {
  guard app.sheet is Some(sv) else { return false }
  // 衝突の札が出た後に打ったキーは、札を見たことにする（clash_ui.mbt の EditClash::on_key）
  if app.editing {
    app.clash = app.clash.map(c => c.on_key(key))
  }
  if key == "Escape" && cancel_fill(app) {
    return true
  }
  if key == "Escape" && !from_bar && cancel_clip(app) {
    return true
  }
  // 関数の名前の候補を出している間は、↑↓、Tab、Esc を候補に使う
  if app.editing && !cmd && !shift && suggest_key(app, key) {
    return true
  }
  // 式を打っている途中の矢印と F4 は、参照の差し込みと $ の切り替えに使う（差し込めない位置なら caret を動かす）
  if app.editing && !cmd && point_key(app, sv, key, shift) {
    return true
  }
  let action = key_action(key, shift, cmd, app.editing, alt~)
  // 編集していない数式バーのキーはブラウザに任せる（Tab で格子へ出る。セルは動かさない）。
  // ⌘B、⌘F、⌘S は、どこからでも効く
  if from_bar && !app.editing && !(action is (Bold | Find(_) | Save)) {
    return false
  }
  match action {
    Move(_)
    | Advance(_)
    | Extend(_)
    | Edge(_)
    | RowStart(_)
    | SheetStart(_)
    | Page(_) => {
      // ⌘矢印の端を聞いている間に押した、選択を動かすキーは控え、返事の後に押した順に当てる（Excel と同じく押した順）
      if app.edge_waiting {
        app.queued_moves.push(action)
      } else {
        move_by_key(app, sv, action)
      }
      true
    }
    Commit(dr, dc) => {
      commit(app, dr, dc)
      true
    }
    NewLine => {
      // 差し込みは input の知らせを出すので、数式バーへの写しと参照の色は on_input が合わせる
      insert_newline()
      true
    }
    Cancel => {
      end_edit(app)
      true
    }
    Edit => {
      start_edit(app, true)
      true
    }
    Clear => {
      clear_range(app, sv)
      true
    }
    Undo => {
      revert(app, true)
      true
    }
    Redo => {
      revert(app, false)
      true
    }
    Bold => {
      format_selection(app, ToggleBold)
      true
    }
    FocusBand => {
      focus_active_tab()
      true
    }
    Find(replace) => {
      open_find(app, replace)
      true
    }
    Save => {
      save_book(app)
      true
    }
    ToggleFilter => {
      toggle_filter(app)
      true
    }
    SelectAll => {
      select_all(app)
      true
    }
    Pass => false
  }
}

///|
/// 選択を動かすキーの動き（Move、Advance、Extend、Edge、RowStart、SheetStart、Page）を当てる。ほかの動きは何もしない。
fn move_by_key(app : App, sv : SheetView, action : KeyAction) -> Unit {
  match action {
    Move(dr, dc) => move_selection(app, dr, dc)
    Advance(dr, dc) => advance(app, dr, dc)
    Extend(dr, dc) => {
      let next = app.sel.widen_by(sv.rows, sv.cols, sv.merges, dr, dc)
      apply_selection(app, sv, next, next.corner, load=false)
    }
    Edge(dir, wide) => jump_to_edge(app, dir, wide)
    RowStart(wide) => {
      let from = if wide { app.sel.corner } else { app.sel.cursor }
      go_to(app, (from.0, first_visible(sv.cols, 0)), wide)
    }
    SheetStart(wide) =>
      go_to(
        app,
        sheet_start(sv.rows, sv.cols, sv.freeze_rows, sv.freeze_cols),
        wide,
      )
    Page(dr, dc, wide) => page(app, sv, dr, dc, wide)
    _ => ()
  }
}

///|
/// キーで p へ動く。wide なら打つ先を残して範囲の動く角を p にし、そうでなければ p を選ぶ。
fn go_to(app : App, p : (Int32, Int32), wide : Bool) -> Unit {
  if wide {
    extend_selection(app, p.0, p.1)
  } else {
    select_cell(app, p.0, p.1)
  }
}

///|
/// PageUp と PageDown（dc が 0）、⌥ を押しながらなら列（dr が 0）。打つ先（wide なら動く角）を 1 画面分動かし、
/// 画面も同じだけスクロールする（Excel と同じく、選んだセルが画面の同じ所に残る）。
fn page(app : App, sv : SheetView, dr : Int32, dc : Int32, wide : Bool) -> Unit {
  let from = if wide { app.sel.corner } else { app.sel.cursor }
  let size = fit_canvas(app.ctx)
  let pos = scroll_pos()
  let to = if dr != 0 {
    let view = size[1] - gutter_h - sv.rows.start(sv.freeze_rows)
    let r = page_index(sv.rows, sv.freeze_rows, from.0, view, dr)
    let y = pos[1] + sv.rows.start(r) - sv.rows.start(from.0)
    set_scroll(pos[0], @cmp.maximum(0.0, y))
    (r, from.1)
  } else {
    let view = size[0] - gutter_w - sv.cols.start(sv.freeze_cols)
    let c = page_index(sv.cols, sv.freeze_cols, from.1, view, dc)
    let x = pos[0] + sv.cols.start(c) - sv.cols.start(from.1)
    set_scroll(@cmp.maximum(0.0, x), pos[1])
    (from.0, c)
  }
  go_to(app, to, wide)
}

///|
/// ⌘矢印（wide なら ⌘⇧矢印）。打つ先（wide なら動く角）から (dr, dc) の向きの値の端をサーバーに聞いて動く。
/// 画面は読み込んだ塊のセルしか持たないので、端は GET /api/edge が決める。
/// 聞いている間に押した選択を動かすキー（矢印、⌘矢印、Enter、Home など）は on_key が控え（queued_moves）、
/// 返事で動いた後に押した順に当てる。控えの中の ⌘矢印は新しい位置から聞き、その返事の後に残りを当てる。
/// 聞いている間に選択が変わる（押す）、別のシートを開く、文字を打って編集を始める、のどれかをしたら、返事と控えを捨てる
/// （後からした操作の結果を上書きしない。打っている editor を行き先へ動かして、別のセルに書かせない）。
/// FIXME: Excel は、待つ間に打った文字も ⌘矢印の行き先のセルに入る（押した順）。控えるのは選択を動かすキーだけで、
/// 打った文字、Delete、⌘C などは控えず、⌘矢印の前の位置に当たる
fn jump_to_edge(app : App, dir : @view.EdgeDir, wide : Bool) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let from = if wide { app.sel.corner } else { app.sel.cursor }
  let url = "/api/edge?name=" +
    encode_component(sv.name) +
    "&at=" +
    address(from.0, from.1) +
    "&dir=" +
    dir.name()
  let sel = app.sel
  let seq = app.open_seq
  app.edge_waiting = true
  fetch_text(url, app.token, fn(status, body) {
    app.edge_waiting = false
    guard app.open_seq == seq &&
      app.sheet is Some(now) &&
      now.name == sv.name &&
      app.sel == sel &&
      !app.editing else {
      app.queued_moves.clear()
      return
    }
    let j = @json.parse(body) catch { _ => Json::null() }
    guard status == 200 &&
      str(field(j, "at")) is Some(a1) &&
      @core.CellRef::parse(a1) is Some(to) else {
      app.queued_moves.clear()
      app.move_error = "端へ動けなかった（\{status}）: " +
        str(field(j, "error")).unwrap_or(body)
      show_errors(app)
      return
    }
    let (next, shown) = edge_landing(
      app.sel,
      now.rows,
      now.cols,
      now.merges,
      (to.row, to.col),
      wide,
    )
    apply_selection(app, now, next, shown, load=!wide)
    // 控えを押した順に当てる。⌘矢印でまた聞き始めたら、残りはその返事の後に当てる
    while !app.edge_waiting && !app.queued_moves.is_empty() {
      move_by_key(app, now, app.queued_moves.remove(0))
    }
  })
}

///|
/// editor か数式バーの文字が変わった。編集していなければ、打った文字から編集を始める。
/// 数式バーは focus しただけでは編集にしない（Tab で通り抜けたときに、確定して選んだセルを動かさないため）。
fn on_input(app : App, from_bar : Bool) -> Unit {
  // 前に打った値を確かめている間は、打った文字を捨てる（start_edit と同じ理由）
  if app.checking && !app.editing {
    set_input_text("")
    return
  }
  // 打った文字で、差し込んでいた参照は終わる（続けて矢印を押すと、caret を動かすか新しく差し込む）
  app.point = None
  app.suggest_hidden = false
  if !app.editing {
    app.editing = true
    app.point_keys = !from_bar
    // セルに打つのは中身を置き換える。数式バーに打つのは中身を直すので、届いていなければ届いた中身の後ろへ足す
    app.edit_in_bar = from_bar
    if from_bar && !app.input_ready {
      app.edit_when_ready = true
    }
    // 数式バーに打つときは格子を動かさない（Excel と同じ）
    if !from_bar {
      show_cursor(app)
    }
  }
  // 式の参照の色と枠（refs_ui.mbt）を、打った文字に合わせて描き直す
  schedule(app)
}

///|
/// 格子の押し方。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum PointerKind {
  Press
  Double
  /// Shift を押しながら押した
  ShiftPress
  /// 押したまま動かした
  Drag
  /// 押していたボタンを離した
  Release
  /// 押さずに動かした（見出しの境の上でカーソルを変える）
  Hover
  /// ⌘ を押しながら押した。Press と同じに選び、選んだセルのリンクを開く（link_ui.mbt）
  LinkPress
}

///|
/// setup_editing が渡す押し方の番号（0 押した、1 ダブルクリック、2 Shift、3 ドラッグ、4 離した、5 押さずに動かした、
/// 6 ⌘ を押しながら押した）。知らない番号は None。
fn PointerKind::of_code(code : Int32) -> PointerKind? {
  match code {
    0 => Some(Press)
    1 => Some(Double)
    2 => Some(ShiftPress)
    3 => Some(Drag)
    4 => Some(Release)
    5 => Some(Hover)
    6 => Some(LinkPress)
    _ => None
  }
}

///|
/// 格子を押した。編集中なら確定してから選ぶ。ダブルクリックは今の中身から編集を始める。
/// 見出しの境は、押してドラッグすると大きさを変え（resize.mbt）、ダブルクリックすると中身に合わせる。
fn on_pointer(app : App, x : Double, y : Double, kind : PointerKind) -> Unit {
  guard app.sheet is Some(sv) else { return }
  // ⌘ を押しながらの押しは、ふつうの押しとして選んでから、選んだセルのリンクを開く
  let link = kind is LinkPress
  let kind = if link { Press } else { kind }
  let pos = scroll_pos()
  if app.resizing is Some(rz) {
    match kind {
      Drag => drag_resize(app, sv, rz, x, y)
      Release => {
        app.resizing = None
        finish_resize(app, sv, rz)
      }
      _ => ()
    }
    return
  }
  if app.filling is Some(f) {
    match kind {
      Drag =>
        match
          (
            hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], y),
            hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], x),
          ) {
          (Some(r), Some(c)) => drag_fill(app, f, r, c)
          _ => ()
        }
      Release => finish_fill(app, f)
      _ => ()
    }
    return
  }
  if app.header_drag is Some(axis) {
    match kind {
      Drag => {
        let i = match axis {
          Rows =>
            hit_index(
              sv.rows,
              sv.freeze_rows,
              gutter_h,
              pos[1],
              @cmp.maximum(y, gutter_h),
            )
          Cols =>
            hit_index(
              sv.cols,
              sv.freeze_cols,
              gutter_w,
              pos[0],
              @cmp.maximum(x, gutter_w),
            )
        }
        if i is Some(i) {
          select_lines(app, sv, axis, line_anchor(app, axis), i)
        }
      }
      Release => app.header_drag = None
      _ => ()
    }
    return
  }
  let border = header_border(sv, x, y, (pos[0], pos[1]))
  if kind is (Press | Double) && border is None {
    if filter_button_at(sv, x, y) is Some(i) {
      press_filter_button(app, sv, i)
      return
    }
  }
  if kind is Double &&
    border is None &&
    !app.editing &&
    on_fill_handle(app, sv, x, y) {
    autofill(app, sv)
    return
  }
  if kind is Press && border is None && on_fill_handle(app, sv, x, y) {
    start_fill(app, sv)
    return
  }
  match (kind, border) {
    (Hover, _) => {
      hover_note(app, sv, x, y)
      set_grid_cursor(
        match border {
          Some((Cols, _)) => "col-resize"
          Some((Rows, _)) => "row-resize"
          None => if on_fill_handle(app, sv, x, y) { "crosshair" } else { "" }
        },
      )
      return
    }
    (Release, _) => {
      app.point_drag = false
      return
    }
    (Press | ShiftPress, Some((axis, i))) => {
      if app.editing {
        commit(app, 0, 0)
        if app.editing {
          return
        }
      }
      start_resize(app, sv, axis, i, x, y)
      return
    }
    (Double, Some((axis, i))) => {
      // 最初の押しで編集を確定しているが、確定を待っている間（中身が届く前）は大きさを変えない
      if app.editing {
        return
      }
      fit_line(app, sv, axis, i)
      return
    }
    _ => ()
  }
  // 左上の角（行と列の見出しが交わる所）を押すと、シートの全部を選ぶ（Excel と同じ）
  if kind is (Press | ShiftPress) && x < gutter_w && y < gutter_h {
    if app.editing {
      commit(app, 0, 0)
      if app.editing {
        return
      }
    }
    select_sheet(app, sv)
    return
  }
  // 行か列の見出しを押すと丸ごと選び、Shift を押しながらかドラッグで広げる（Excel と同じ）
  if kind is (Press | ShiftPress) && header_at(sv, x, y) is Some((axis, i)) {
    if app.editing {
      commit(app, 0, 0)
      if app.editing {
        return
      }
    }
    // Shift なら、今の範囲の起点の行（列）から広げる（1 つのセルを選んでいても、その行から）
    let from = if kind is ShiftPress { line_anchor(app, axis) } else { i }
    select_lines(app, sv, axis, from, i)
    app.header_drag = Some(axis)
    return
  }
  match
    (
      hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], y),
      hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], x),
    ) {
    (Some(r), Some(c)) => {
      match kind {
        Double => {
          // 式に参照を差し込んだ押しの 2 回目は、打っている式を中身で上書きしない
          if !(app.editing && app.point is Some(_)) {
            start_edit(app, true)
          }
          return
        }
        // 編集中は、差し込んでいる参照の範囲を広げる（Shift か、押して差し込んだままのドラッグ）
        ShiftPress | Drag => {
          if app.editing {
            if kind is ShiftPress || app.point_drag {
              point_press(app, sv, r, c, widen=true) |> ignore
            }
            return
          }
          if (r, c) != app.sel.corner {
            extend_selection(app, r, c)
          }
          return
        }
        Press => ()
        // LinkPress は冒頭で Press に読み替えたので来ない
        Release | Hover | LinkPress => return
      }
      // 式の参照を差し込める位置で押したら、確定せずに押したセルを差し込む
      if app.editing && point_press(app, sv, r, c, widen=false) {
        app.point_drag = true
        // 数式バーで打っていれば、数式バーに focus を残す（差し込んだ参照の後ろの caret で続けるため）
        keep_focus_once()
        return
      }
      if app.editing {
        commit(app, 0, 0)
        // 確定を待っている間（中身が届く前）は、選ぶセルも変えない
        if app.editing {
          return
        }
      }
      select_cell(app, r, c)
      if link {
        app.follow_seq = app.select_seq
      }
    }
    _ => ()
  }
}

///|
/// 見える格子の端より内側で、ドラッグがスクロールを始める幅（右と下）。窓を広げた画面では、格子の外へ指を出せないため。
let drag_edge = 16.0

///|
/// 押したまま動かしている間、毎フレーム呼ぶ。x、y は格子の左上からの位置（格子の外なら負か幅より大きい）、
/// w、h は見える格子の幅と高さ。指が端の外（左と上は固定した行と列の手前、右と下は drag_edge の内側）にあれば
/// スクロールし、端の行か列まで範囲を広げる。スクロールしたら true（呼ぶ側は次のフレームも呼ぶ）。
/// 大きさを変えている間と、編集中（範囲を広げない）はスクロールしない。行の見出しのドラッグは縦だけ、列は横だけ動かす。
fn drag_tick(app : App, x : Double, y : Double, w : Double, h : Double) -> Bool {
  guard app.sheet is Some(sv) && app.resizing is None && !app.editing else {
    return false
  }
  let left = gutter_w + sv.cols.start(sv.freeze_cols)
  let top = gutter_h + sv.rows.start(sv.freeze_rows)
  let dx = if app.header_drag is Some(Rows) {
    0.0
  } else {
    edge_step(x, left, w - drag_edge)
  }
  let dy = if app.header_drag is Some(Cols) {
    0.0
  } else {
    edge_step(y, top, h - drag_edge)
  }
  if dx == 0.0 && dy == 0.0 {
    return false
  }
  let before = scroll_pos()
  set_scroll(before[0] + dx, before[1] + dy)
  let after = scroll_pos()
  // 端まで来て動かなかった
  if after[0] == before[0] && after[1] == before[1] {
    return false
  }
  // スクロールした向きだけ、固定した行と列の手前を除いた端へ寄せる。動かなかった向きは指の位置のまま
  // （固定した列の上で縦にドラッグしても、その列を選ぶ）
  let clamp = fn(v : Double, lo : Double, hi : Double, moved : Bool) {
    @cmp.maximum(if moved { lo } else { 0.0 }, @cmp.minimum(v, hi))
  }
  on_pointer(
    app,
    clamp(x, left, w - 1.0, after[0] != before[0]),
    clamp(y, top, h - 1.0, after[1] != before[1]),
    Drag,
  )
  true
}

///|
/// 行と列の 1 歩の本文を順に送る。全部通ったら最後の返事の版と最後の返事で on_done、どれかが断られたら帯に出して止め、on_fail。
/// 通った後の形は、届いた event（rows、hidden、size）で取り直す。
fn send_lines(
  app : App,
  items : Array[(String, Json)],
  on_done : (Int32, Json) -> Unit,
  on_fail : () -> Unit,
) -> Unit {
  app.writing += 1
  fn go(i : Int32, v : Int32, last : Json) -> Unit {
    if i >= items.length() {
      app.writing -= 1
      on_done(v, last)
      if app.writing == 0 && !app.queued_reverts.is_empty() {
        revert(app, app.queued_reverts.remove(0))
      }
      return
    }
    let (path, body) = items[i]
    post_json(path, app.token, app.client, body.stringify(), fn(status, text) {
      let reply = @json.parse(text) catch { _ => Json::null() }
      if status != 200 {
        app.writing -= 1
        app.edit_error = "元に戻せなかった（\{status}）: " +
          str(field(reply, "error")).unwrap_or(text)
        show_errors(app)
        on_fail()
        render_band(app)
        return
      }
      note_version(app, reply)
      go(
        i + 1,
        match field(reply, "version") {
          Some(Number(n, ..)) => n.to_int()
          _ => v
        },
        reply,
      )
    })
  }
  go(0, app.version, Json::null())
}

///|
/// /api/cell の google（@view.GoogleOriginal::to_json の形）を、数式バーの右の端に重ねて出す文字にする。無ければ空。
/// 「Google の元の式: =…」の項目名と値の形にせず、出どころを文の中に入れる。
fn google_label(g : Json?) -> String {
  guard g is Some(g) else { return "" }
  if str(field(g, "formula")) is Some(f) {
    "Google では =" + f
  } else if field(g, "array_part") is Some(True) {
    "Google では配列の結果の一部"
  } else {
    ""
  }
}
