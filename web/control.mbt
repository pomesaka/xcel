///|
/// セルを選んで直す操作を DOM に当てる。キーから何をするかは keys.mbt の key_action が決める。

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
/// 選んだ範囲を薄く塗り（選んだセルは塗らない）、範囲と選んだセルの枠を描き、editor を選んだセルの上に置く。draw の最後に呼ぶ。
/// FIXME: 固定した行か列をまたぐ範囲は、スクロールすると固定の側とずれた 1 つの長方形で描く
fn draw_selection(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let (x, y, w, h) = cell_rect(sv, app.sel.cursor.row, app.sel.cursor.col)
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
  place_editor(x, y, w, h, app.is_editing(), "セル " + app.sel.cursor.to_a1())
  // ▼ は格子の見える所（見出しと固定した行と列の外、画面の内）に収まるときだけ出す。DOM なので canvas の切り抜きが効かない
  let (ox, oy) = clip_origin(sv, app.sel.cursor.row, app.sel.cursor.col)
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
/// 番地の右のコメントの印は打つ先に、パネルは範囲に合わせて描き直す。前の選ぶ操作の断り（Notices.selecting）は消す。
/// 人の操作（押す、キー）で選択を変えるときは、selection.mbt の関数で次の Selection を作ってから、ここを通す。
/// 行と列の編集とつなぎ直しは人の操作でないので、スクロールせずに app.sel を入れ替え、番地の欄は reload_layout が出す。
fn apply_selection(
  app : App,
  sv : SheetView,
  next : Selection,
  shown : @core.CellRef,
  load~ : Bool,
) -> Unit {
  app.sel = next
  app.notify(n => n.moved())
  show_cell(app, sv, shown)
  set_address(sheet_address(sv, app.range(sv)))
  render_merge(app)
  if load {
    load_input(app)
  }
  render_comments(app, "")
  schedule(app)
}

///|
/// セル at を選ぶ。見えない所ならスクロールして見せ、数式バーに中身を出す。
fn select_cell(app : App, at : @core.CellRef) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let next = Selection::at(sv.merges, at)
  apply_selection(app, sv, next, next.cursor, load=true)
}

///|
/// 範囲 m を選ぶ。選んだセルは左上、動く角は右下。
fn select_range(app : App, m : @core.Range) -> Unit {
  select_cell(app, m.start)
  if m.end != m.start {
    extend_selection(app, m.end)
  }
}

///|
/// 打つ先を残して、範囲の動く角を to にする（Shift を押しながら押す、ドラッグ）。
fn extend_selection(app : App, to : @core.CellRef) -> Unit {
  guard app.sheet is Some(sv) else { return }
  apply_selection(app, sv, app.sel.widen_to(to), to, load=false)
}

///|
/// セル at が見えるようにスクロールする。
fn show_cell(app : App, sv : SheetView, at : @core.CellRef) -> Unit {
  show_range(app, sv, { start: at, end: at, })
}

///|
/// 範囲 m が見えるようにスクロールする。入りきらなければ左上を見せる（scroll_to_show_span）。
fn show_range(app : App, sv : SheetView, m : @core.Range) -> Unit {
  let size = fit_canvas(app.ctx)
  let pos = scroll_pos()
  let nx = scroll_to_show_span(
    sv.cols,
    sv.freeze_cols,
    m.start.col,
    m.end.col,
    size[0] - gutter_w,
    pos[0],
  )
  let ny = scroll_to_show_span(
    sv.rows,
    sv.freeze_rows,
    m.start.row,
    m.end.row,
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
    app.sel.cursor.row,
    size[1] - gutter_h,
    delta,
    pos[1],
  )
  if ny != pos[1] {
    set_scroll(pos[0], ny)
  }
}

///|
/// セル at を、格子の縦の中央に来るようにスクロールする。横は見えるだけ動かす（show_cell と同じ）。
fn center_cell(app : App, sv : SheetView, at : @core.CellRef) -> Unit {
  let size = fit_canvas(app.ctx)
  let pos = scroll_pos()
  let nx = scroll_to_show(
    sv.cols,
    sv.freeze_cols,
    at.col,
    size[0] - gutter_w,
    pos[0],
  )
  let ny = scroll_to_center(
    sv.rows,
    sv.freeze_rows,
    at.row,
    size[1] - gutter_h,
    pos[1],
  )
  if nx != pos[0] || ny != pos[1] {
    set_scroll(nx, ny)
  }
}

///|
/// 選んだセルの中身（数式バーの文字）を取る。編集していなければ数式バーに出す。
/// 届くまでは app.cell が Loading で、数式バーは空にしておく（前のセルの中身を出したまま打たせない）。
/// 届く前に今の中身からの編集（F2、ダブルクリック、数式バーに打つ）を始めていたら、届いた中身の後ろに、
/// その間に打った文字を足す（edit_when_ready）。
fn load_input(app : App) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let seq = app.cell.start()
  if !app.is_editing() {
    set_bar_text("")
  }
  set_google_source("")
  let query = [("name", sv.name), ("at", app.sel.cursor.to_a1())]
  fetch_text(@view.Route::Cell, query, app.token, fn(status, body) {
    let j = @json.parse(body) catch { _ => Json::null() }
    let reply = if status == 200 {
      @view.CellReply::of_json(j)
    } else {
      Err("\{status}")
    }
    let r = match reply {
      Ok(r) => r
      Err(why) => {
        // 読めなかったセルを空のセルとして扱わない（F2 → Enter が中身を知らずに空を送って式を消す）
        guard app.cell.fail(seq) is Arrived else { return }
        let (next, stopped) = app.edit.unread()
        if stopped {
          end_edit(app)
          app.edit = next
          app.notify(n => {
            n.refused(
              "セルの中身を読めなかった（\{why}）ので、打った文字を書かずに編集をやめた",
            )
          })
        }
        schedule(app)
        return
      }
    }
    let info : CellInfo = {
      input: r.input,
      note: r.note.map(n => { at: app.sel.cursor, note: n, }),
      format: Some(r.format),
      rule: CellRule::of_json(
        r.validation,
        app.book.date_system(),
        today=app.book.today,
      ),
    }
    guard app.cell.arrive(seq, info) is Arrived else { return }
    set_google_source(google_label(r.google))
    render_format(app)
    // ▼ を出し直す
    schedule(app)
    let (edit, prepend) = app.edit.arrived()
    app.edit = edit
    if prepend is Some(place) {
      set_input_text(info.input + input_text_now())
      // 打っていた欄（セルか数式バー）にカーソルを残す
      match place {
        Bar => caret_to_end_in_bar()
        Cell(..) => caret_to_end()
      }
    } else if !app.is_editing() {
      set_bar_text(info.input)
    }
  })
}

///|
/// 中身を待つ編集（F2、数式バーに打つ）を始めたのに、打つ先の中身を読めていなければ読み直す。届いたら中身を前へ足し、
/// また読めなければ編集をやめる（load_input）。読み直さないと、届かない中身を待ったまま確定できない。
fn reload_if_unread(app : App) -> Unit {
  if app.typing() is Some({ waiting: true, .. }) && app.cell.is_unread() {
    load_input(app)
  }
}

///|
/// 編集を始める。keep なら今の中身から（F2、ダブルクリック）、そうでなければ空から。
/// 中身がまだ届いていなければ、空で始めて、届いたときに前へ足す（load_input）。
fn start_edit(app : App, keep : Bool) -> Unit {
  let ready = app.cell.info() is Some(_)
  guard app.edit.start(keep~, ready~) is Some(next) else { return }
  app.edit = next
  reload_if_unread(app)
  if keep && !ready {
    set_input_text("")
  } else {
    set_input_text(if keep { app.cell.input() } else { "" })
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
  show_cell(app, sv, app.sel.cursor)
}

///|
/// 編集を終える（確定でも取り消しでも）。editor は空に、数式バーは選んだセルの中身に戻す。
fn end_edit(app : App) -> Unit {
  // 衝突の札は clear_clash が消すので、Idle にする前に控える
  let clash = app.typing().bind(t => t.clash)
  app.edit = app.edit.ended()
  set_input_text("")
  set_bar_text(app.cell.input())
  // 数式バーを書いた後に取り直す（取り直しの返事が数式バーを今の中身にする）
  clear_clash(app, clash)
  focus_editor()
  schedule(app)
}

///|
/// 打った文字で選んだセルを書き、(dr, dc) だけ動く。
fn commit(app : App, dr : Int32, dc : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  // Enter、Tab、別のセルを押す、のどの道もここを通る
  let text = input_text_now()
  let at = app.sel.cursor
  // 規則が掛かっているか、まだ分からない（/api/cell が届く前に打った）なら、書く前にサーバーで確かめる
  let (next, step) = app.edit.commit(
    needs_check=app.cell.needs_check(),
    sheet=sv.name,
    at~,
    text~,
  )
  if step is Wait {
    return
  }
  // 打ったものを先に数式バーの中身にしておく（返事が来て取り直すまでの間）
  if app.cell.info() is Some(i) {
    i.input = text
  }
  end_edit(app)
  app.edit = next
  let input = @view.parse_input(
    text,
    date_system=app.book.date_system(),
    today=app.book.today,
  )
  let n = app.checks.committed(sv.name, at)
  match step {
    Check(clash) => check_then_write(app, sv.name, at, n, text, input, clash?)
    Send(clash) => write_entry(app, sv.name, at, input, clash?)
    Wait => ()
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
    app.notify(n => {
      n.refused(
        "消せるのは \{clear_max} セルまで。範囲を狭めて消し直す",
      )
    })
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
        app.notify(n => n.outcome(note))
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
      app.book.can_format,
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
    sv.cols.size(at.col) - 2.0 * @view.cell_pad,
    s => measure_text(app.ctx, s, font),
    current,
  )
}

///|
/// 値を書いた歩 step の後に、行 row を高さ height（ポイント）へ中身に合わせて伸ばし（POST /api/rows/height の fit）、
/// 値と高さを 1 歩にして積む。手で決めた高さの行はサーバーが変えず、そのときは値だけの歩を積む。
/// 送っている間の元に戻すは、返事の後に回す（値だけの歩を戻してしまわないため。write_started と write_done）。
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
    { at: row, count: 1, to: { size: Some(height), expect: None, fit: true, }, },
    // send_step が値の返事の版を note_version で覚えてから on_step（ここ）を呼ぶので、書いた後の版
    Some(app.version),
  )
  let route = @view.Route::Size(Rows)
  let json = body.to_json()
  // 値の歩は先に積み、高さの返事で同じ歩を差し替える（返事を待つ間に次の書き込みの歩が積まれても、順が入れ替わらない）
  app.history.wrote(step)
  write_started(app)
  app.post(route, json.stringify(), fn(status, text) {
    defer write_done(app)
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status == 200 {
      note_version(app, reply)
      app.history.replace(step, with_fit(step, body, reply))
    } else {
      app.notify(n => {
        n.refused(
          "書いた文字に合わせて行の高さを変えられなかった（\{status}）: " +
          @view.error_of_reply(reply).unwrap_or(text),
        )
      })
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
/// 送っている間の元に戻すとやり直すは、返事の後に流す（write_started と write_done）。
fn send_step(
  app : App,
  api : Api,
  body : Json,
  on_step : (Step) -> Unit,
  on_fail : () -> Unit,
  note? : String,
  on_reply? : (Json) -> Unit,
) -> Unit {
  write_started(app)
  app.post(api.route(), body.stringify(), fn(status, text) {
    // 待たせていた元に戻すとやり直すを、この返事を列に積んだ後で流す
    defer write_done(app)
    // 列が変わった（積んだか、断られて戻した）。通ったときは event でも描き直すが、断られたときは描かない
    defer render_band(app)
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      let fail = api.fail_text(
        status,
        @view.error_of_reply(reply).unwrap_or(text),
      )
      // 書いた側が足す知らせ（捨てた歩など）は、断られても結果として残す
      app.notify(n => n.outcome(join_notes([note, Some(fail)])))
      on_fail()
      return
    }
    note_version(app, reply)
    if step_of_reply(api, reply) is Some(step) {
      on_step(step)
    }
    app.notify(n => n.outcome(join_notes([note, skipped_text(api, reply)])))
    load_input(app)
    if on_reply is Some(f) {
      f(reply)
    }
  })
}

///|
/// 書き込みを送った。返事（通っても断られても）で write_done を 1 回だけ呼ぶ。
/// いくつも続けて送る書き込み（send_lines）は、全体で 1 回ずつ呼ぶ。
fn write_started(app : App) -> Unit {
  app.writes = app.writes.sent()
}

///|
/// 書き込みの返事が来た。待つ書き込みが無くなったら、待たせていた元に戻すとやり直すを押した順に流す。
/// 流した 1 つが書き込みを送れば、残りはその返事を待つ（Writes::flow）。
/// run の中の revert_now は同期では revert を呼ばない（返事は必ず後で届く）。呼ぶと、flow がまだ持っている
/// 列の残りより前に積まれ、押した順が入れ替わる。同期の write_done（send_lines に空の本文の並び）は、待たせた列の
/// 無い Busy を閉じるだけなので順を変えない。
fn write_done(app : App) -> Unit {
  let (w, queued) = app.writes.replied()
  app.writes = w.flow(queued, (w, r) => {
    app.writes = w
    revert_now(app, r)
    app.writes
  })
}

///|
/// 返事の version を覚える。
fn note_version(app : App, j : Json) -> Unit {
  take_version(app, num(field(j, "version")).to_int())
}

///|
/// 返事か event の版 v を覚える。今の版より古ければ覚えない。
fn take_version(app : App, v : Int32) -> Unit {
  if v > app.version {
    app.version = v
    render_save(app)
  }
}

///|
/// 番地のずれる編集の event（rows、move、sort、sheets）の後の番地の並び layout で、今の並びの版を替える。
fn shift_event(app : App, layout : @view.RowsLayout) -> Unit {
  app.layout = layout_after_event(app.layout, layout)
}

///|
/// 元に戻す（undo）かやり直す（redo）。列の先頭の書き込みを、書く前の中身に戻す。
/// 手順はシートを持つので、別のシートを開いていても、書いたシートで戻す（Excel と同じくブック全体の列）。
/// 書き込みの返事を待っている間は、押した順に控えて、返事の後に戻す（返事の前に戻すと、1 つ前の書き込みを戻すため）。
fn revert(app : App, r : Revert) -> Unit {
  let (w, now) = app.writes.ask(r)
  app.writes = w
  if now is Some(r) {
    revert_now(app, r)
  }
}

///|
/// 書き込みの返事を待っていないときの revert。送れなかったときは列に戻す。
/// ほかで変わって書かなかったセルは、列に戻さない（次も同じく断られるため）。
fn revert_now(app : App, r : Revert) -> Unit {
  // FIXME: next_line_step と no_undo_hint も Revert で受ける（今は Bool に戻している）
  let undo = r == Undo
  let list = if undo { app.history.undo } else { app.history.redo }
  let (step, dropped) = app.history.pop_sendable(r, app.layout)
  // 捨てた歩の知らせは、この元に戻すの結果に含める。送る前に出し、送った返事が通ったら（app.post が前の断りを
  // 消した後で）出し直す
  let dropped_note = dropped_steps_text(dropped)
  if dropped_note is Some(text) {
    app.notify(n => n.refused(text))
  }
  // 捨てた歩で列が変わったので、送らないときも帯を合わせる
  render_band(app)
  guard step is Some(step) else {
    if no_undo_hint(undo, dropped, app.agent.writes) is Some(text) {
      app.notify(n => n.refused(text))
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
  if step is Write(w) && !w.fit.is_empty() {
    revert_fitted(app, w, r, push, s => list.push(s), note?=dropped_note)
    return
  }
  if step is Lines(l) {
    let sent = if undo { l.undo } else { l.redo }
    send_lines(
      app,
      sent,
      fn(v, last) {
        // 最後の返事は、最後に送った本文の口で読む
        let read = LineReply::read(sent[sent.length() - 1].0, last)
        if read is Ok(r) && next_line_step(l, undo, v, r) is Some(next) {
          push(Lines(next))
        }
        app.notify(n => n.outcome(line_reply_note(dropped_note, read)))
      },
      fn() { list.push(step) },
      note?=dropped_note,
    )
    return
  }
  send_step(
    app,
    step.api(),
    revert_request(step),
    push,
    fn() { list.push(step) },
    note?=dropped_note,
  )
}

///|
/// 値と高さの 1 歩 w を戻す（Undo）かやり直す（Redo）。元に戻すは高さを戻してから値を、やり直すは値を書いてから
/// 高さを送る。高さの本文は、取り出したときの番地の並びの版で組む（fit の行は、列にある間に行の編集でずらしてある）。
/// 取り出した歩は列に無いので、送っている間に届いた行の event ではずれない。そのため送っている間だけは並びの版で守る。
/// 並びが変われば、サーバーが高さの本文を 409 で断り、戻した値の歩には高さを付けない。
/// 戻した歩を push（反対の列）に、戻せなかった歩を keep（元の列）に渡す。初めの送りが断られたら歩を keep に戻す。
/// 元に戻すで値だけが断られたら、値の歩を keep に、戻した高さだけの歩を push に分ける。やり直すで高さだけが断られたら、値の歩だけを push に渡す。
/// note は帯に足す知らせ（捨てた歩）。どちらの順でも、最後の返事の後に出す（返事が通ると app.post が前の断りを消すため）。
fn revert_fitted(
  app : App,
  w : WriteStep,
  r : Revert,
  push : (Step) -> Unit,
  keep : (Step) -> Unit,
  note? : String,
) -> Unit {
  let plain = Step::Write({ ..w, fit: [], })
  let layout = app.layout.version
  // どの列に積むかは FitReverted::lists が決める
  let settle = (o : FitReverted) => {
    let (pushed, kept) = o.lists(w, layout, same=app.layout.fits(layout))
    pushed.each(push)
    kept.each(keep)
  }
  let heights = fn(r : Revert) {
    [(@view.Route::Size(Rows), fit_body(w.sheet, w.fit, r, layout).to_json())]
  }
  match r {
    Undo =>
      send_lines(
        app,
        heights(Undo),
        fn(_, _) {
          send_step(
            app,
            SetApi,
            revert_request(plain),
            back => settle(Both(back)),
            fn() { settle(HeightsOnly) },
            note?,
          )
        },
        fn() { settle(Refused) },
        note?,
      )
    Redo => {
      // 値の返事の後に send_step が帯に出した知らせ（note と書かなかったセル）。高さの返事が通ると app.post が消すので、
      // 高さの返事の後に出し直し、高さが断られたら断りの文の前に足す。on_reply は on_step（高さを送る）の後、同じ返事の中で
      // 走るので、高さの返事より先に入る
      let shown : Ref[String?] = { val: None, }
      send_step(
        app,
        SetApi,
        revert_request(plain),
        back => {
          send_lines(
            app,
            heights(Redo),
            fn(_, _) {
              settle(Both(back))
              app.notify(n => n.outcome(shown.val))
            },
            fn() {
              settle(ValueOnly(back))
              app.notify(n => n.outcome(join_notes([shown.val, n.refusal])))
            },
          )
        },
        fn() { settle(Refused) },
        note?,
        on_reply=_ => shown.val = app.notices.refusal,
      )
    }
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
  if key == "Escape" && cancel_fill(app) {
    return true
  }
  if key == "Escape" && !from_bar && cancel_clip(app) {
    return true
  }
  // 関数の名前の候補を出している間は、↑↓、Tab、Esc を候補に使う
  if app.is_editing() && !cmd && !shift && suggest_key(app, key) {
    return true
  }
  // 式を打っている途中の矢印と F4 は、参照の差し込みと $ の切り替えに使う（差し込めない位置なら caret を動かす）
  if app.is_editing() && !cmd && point_key(app, sv, key, shift) {
    return true
  }
  let action = key_action(key, shift, cmd, app.is_editing(), alt~)
  // 編集していない数式バーのキーはブラウザに任せる（Tab で格子へ出る。セルは動かさない）。
  // ⌘B、⌘F、⌘S は、どこからでも効く
  if from_bar && !app.is_editing() && !(action is (Bold | Find(_) | Save)) {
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
      if app.edge_wait is Some(queued) {
        queued.push(action)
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
      revert(app, Undo)
      true
    }
    Redo => {
      revert(app, Redo)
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
      go_to(app, { row: from.row, col: first_visible(sv.cols, 0), }, wide)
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
fn go_to(app : App, p : @core.CellRef, wide : Bool) -> Unit {
  if wide {
    extend_selection(app, p)
  } else {
    select_cell(app, p)
  }
}

///|
/// PageUp と PageDown（dc が 0）、⌥ を押しながらなら列（dr が 0）。打つ先（wide なら動く角）を 1 画面分動かし、
/// 画面も同じだけスクロールする（Excel と同じく、選んだセルが画面の同じ所に残る）。
fn page(app : App, sv : SheetView, dr : Int32, dc : Int32, wide : Bool) -> Unit {
  let from = if wide { app.sel.corner } else { app.sel.cursor }
  let size = fit_canvas(app.ctx)
  let pos = scroll_pos()
  let to : @core.CellRef = if dr != 0 {
    let view = size[1] - gutter_h - sv.rows.start(sv.freeze_rows)
    let r = page_index(sv.rows, sv.freeze_rows, from.row, view, dr)
    let y = pos[1] + sv.rows.start(r) - sv.rows.start(from.row)
    set_scroll(pos[0], @cmp.maximum(0.0, y))
    { row: r, col: from.col, }
  } else {
    let view = size[0] - gutter_w - sv.cols.start(sv.freeze_cols)
    let c = page_index(sv.cols, sv.freeze_cols, from.col, view, dc)
    let x = pos[0] + sv.cols.start(c) - sv.cols.start(from.col)
    set_scroll(@cmp.maximum(0.0, x), pos[1])
    { row: from.row, col: c, }
  }
  go_to(app, to, wide)
}

///|
/// ⌘矢印（wide なら ⌘⇧矢印）。打つ先（wide なら動く角）から (dr, dc) の向きの値の端をサーバーに聞いて動く。
/// 画面は読み込んだ塊のセルしか持たないので、端は GET /api/edge が決める。
/// 聞いている間に押した選択を動かすキー（矢印、⌘矢印、Enter、Home など）は on_key が控え（edge_wait）、
/// 返事で動いた後に押した順に当てる。控えの中の ⌘矢印は新しい位置から聞き、その返事の後に残りを当てる。
/// 聞いている間に選択が変わる（押す）、別のシートを開く、文字を打って編集を始める、のどれかをしたら、返事と控えを捨てる
/// （後からした操作の結果を上書きしない。打っている editor を行き先へ動かして、別のセルに書かせない）。
/// FIXME: Excel は、待つ間に打った文字も ⌘矢印の行き先のセルに入る（押した順）。控えるのは選択を動かすキーだけで、
/// 打った文字、Delete、⌘C などは控えず、⌘矢印の前の位置に当たる
fn jump_to_edge(app : App, dir : @view.EdgeDir, wide : Bool) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let from = if wide { app.sel.corner } else { app.sel.cursor }
  let query = [("name", sv.name), ("at", from.to_a1()), ("dir", dir.name())]
  let sel = app.sel
  let mark = app.mark_open(sv)
  app.edge_wait = Some([])
  fetch_text(@view.Route::Edge, query, app.token, fn(status, body) {
    let queued = app.edge_wait.unwrap_or([])
    app.edge_wait = None
    guard app.still_open(mark) is Some(now) &&
      app.sel == sel &&
      !app.is_editing() else {
      return
    }
    let j = @json.parse(body) catch { _ => Json::null() }
    guard status == 200 &&
      str(field(j, "at")) is Some(a1) &&
      @core.CellRef::parse(a1) is Some(to) else {
      app.notify(n => {
        n.move_refused(
          "端へ動けなかった（\{status}）: " +
          @view.error_of_reply(j).unwrap_or(body),
        )
      })
      return
    }
    let (next, shown) = edge_landing(
      app.sel,
      now.rows,
      now.cols,
      now.merges,
      to,
      wide,
    )
    apply_selection(app, now, next, shown, load=!wide)
    // 控えを押した順に当てる。⌘矢印でまた聞き始めたら、残りはその返事の後に当てる
    while app.edge_wait is None && !queued.is_empty() {
      move_by_key(app, now, queued.remove(0))
    }
    if app.edge_wait is Some(waiting) {
      waiting.append(queued)
    }
  })
}

///|
/// editor か数式バーの文字が変わった。編集していなければ、打った文字から編集を始める。
/// 数式バーは focus しただけでは編集にしない（Tab で通り抜けたときに、確定して選んだセルを動かさないため）。
fn on_input(app : App, from_bar : Bool) -> Unit {
  let started = !app.edit.is_typing()
  app.edit = app.edit.typed(
    from_bar~,
    ready=app.cell.info() is Some(_),
    text=input_text_now(),
  )
  reload_if_unread(app)
  // 数式バーに打つときは格子を動かさない（Excel と同じ）
  if started && !from_bar {
    show_cursor(app)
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
  /// ⌘ を押しながら押さずに動かしたか、載せたまま ⌘ を押した。Hover と同じに扱い、リンクのセルの上なら指のカーソル
  LinkHover
}

///|
/// setup_editing が渡す押し方の番号（0 押した、1 ダブルクリック、2 Shift、3 ドラッグ、4 離した、5 押さずに動かした、
/// 6 ⌘ を押しながら押した、7 ⌘ を押しながら押さずに動かした）。知らない番号は None。
fn PointerKind::of_code(code : Int32) -> PointerKind? {
  match code {
    0 => Some(Press)
    1 => Some(Double)
    2 => Some(ShiftPress)
    3 => Some(Drag)
    4 => Some(Release)
    5 => Some(Hover)
    6 => Some(LinkPress)
    7 => Some(LinkHover)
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
  let link_held = kind is LinkHover
  let kind = match kind {
    LinkPress => Press
    LinkHover => Hover
    k => k
  }
  let pos = scroll_pos()
  // 掴んでいる間は、動きと離すを掴んでいる操作に渡し、選ぶ、参照を差すの扱いをしない
  match app.gesture {
    Sizing(rz) => {
      match kind {
        Drag => drag_resize(app, sv, rz, x, y)
        Release => finish_resize(app, sv, rz)
        _ => ()
      }
      return
    }
    Filling(f) => {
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
    Selecting(axis) => {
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
        Release => app.gesture = Free
        _ => ()
      }
      return
    }
    Free => ()
  }
  if kind is (Press | ShiftPress | Double) {
    app.popup = app.popup.grid_pressed()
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
    !app.is_editing() &&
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
      let at = pointed_cell(sv, x, y)
      hover_note(app, sv, at)
      hover_link(app, at)
      set_grid_cursor(
        grid_cursor(
          border.map(b => b.0),
          on_fill=border is None && on_fill_handle(app, sv, x, y),
          link_held~,
          over_link=link_at(sv, at) is Some(_),
        ),
      )
      return
    }
    (Release, _) => {
      app.update_typing(t => t.pressed(false))
      return
    }
    (Press | ShiftPress, Some((axis, i))) => {
      if app.is_editing() {
        commit(app, 0, 0)
        if app.is_editing() {
          return
        }
      }
      start_resize(app, sv, axis, i, x, y)
      return
    }
    (Double, Some((axis, i))) => {
      // 最初の押しで編集を確定しているが、確定を待っている間（中身が届く前）は大きさを変えない
      if app.is_editing() {
        return
      }
      fit_line(app, sv, axis, i)
      return
    }
    _ => ()
  }
  // 左上の角（行と列の見出しが交わる所）を押すと、シートの全部を選ぶ（Excel と同じ）
  if kind is (Press | ShiftPress) && x < gutter_w && y < gutter_h {
    if app.is_editing() {
      commit(app, 0, 0)
      if app.is_editing() {
        return
      }
    }
    select_sheet(app, sv)
    return
  }
  // 行か列の見出しを押すと丸ごと選び、Shift を押しながらかドラッグで広げる（Excel と同じ）
  if kind is (Press | ShiftPress) && header_at(sv, x, y) is Some((axis, i)) {
    if app.is_editing() {
      commit(app, 0, 0)
      if app.is_editing() {
        return
      }
    }
    // Shift なら、今の範囲の起点の行（列）から広げる（1 つのセルを選んでいても、その行から）
    let from = if kind is ShiftPress { line_anchor(app, axis) } else { i }
    select_lines(app, sv, axis, from, i)
    app.gesture = Selecting(axis)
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
          if !(app.typing() is Some({ point: Some(_), .. })) {
            start_edit(app, true)
          }
          return
        }
        // 編集中は、差し込んでいる参照の範囲を広げる（Shift か、押して差し込んだままのドラッグ）
        ShiftPress | Drag => {
          if app.is_editing() {
            if kind is ShiftPress || app.typing() is Some({ held: true, .. }) {
              point_press(app, sv, r, c, widen=true) |> ignore
            }
            return
          }
          let to : @core.CellRef = { row: r, col: c, }
          if to != app.sel.corner {
            extend_selection(app, to)
          }
          return
        }
        Press => ()
        // LinkPress と LinkHover は冒頭で Press と Hover に読み替えたので来ない
        Release | Hover | LinkPress | LinkHover => return
      }
      // 式の参照を差し込める位置で押したら、確定せずに押したセルを差し込む
      if app.is_editing() && point_press(app, sv, r, c, widen=false) {
        app.update_typing(t => t.pressed(true))
        // 数式バーで打っていれば、数式バーに focus を残す（差し込んだ参照の後ろの caret で続けるため）
        keep_focus_once()
        return
      }
      if app.is_editing() {
        commit(app, 0, 0)
        // 確定を待っている間（中身が届く前）は、選ぶセルも変えない
        if app.is_editing() {
          return
        }
      }
      select_cell(app, { row: r, col: c, })
      // 行き先は塊が持つので、押した操作の中で開く（返事を待ってから開くと、ブラウザがポップアップとして止めることがある）
      if link {
        follow_link(app, sv.link(r, c))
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
  guard app.sheet is Some(sv) && !app.is_editing() else { return false }
  // 動かせる向き（横, 縦）。行の見出しのドラッグは縦だけ、列は横だけ
  let (sideways, upright) = match app.gesture {
    Sizing(_) => return false
    Selecting(Rows) => (false, true)
    Selecting(Cols) => (true, false)
    Filling(_) | Free => (true, true)
  }
  let left = gutter_w + sv.cols.start(sv.freeze_cols)
  let top = gutter_h + sv.rows.start(sv.freeze_rows)
  let dx = if sideways { edge_step(x, left, w - drag_edge) } else { 0.0 }
  let dy = if upright { edge_step(y, top, h - drag_edge) } else { 0.0 }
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
  items : Array[(@view.Route, Json)],
  on_done : (Int32, Json) -> Unit,
  on_fail : () -> Unit,
  note? : String,
) -> Unit {
  write_started(app)
  fn go(i : Int32, v : Int32, last : Json) -> Unit {
    if i >= items.length() {
      on_done(v, last)
      write_done(app)
      return
    }
    let (route, body) = items[i]
    app.post(route, body.stringify(), fn(status, text) {
      let reply = @json.parse(text) catch { _ => Json::null() }
      if status != 200 {
        let fail = "元に戻せなかった（\{status}）: " +
          @view.error_of_reply(reply).unwrap_or(text)
        // 書いた側が足す知らせ（捨てた歩など）は、断られても結果として残す
        app.notify(n => n.outcome(join_notes([note, Some(fail)])))
        on_fail()
        render_band(app)
        write_done(app)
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
fn google_label(g : @view.GoogleOriginal?) -> String {
  match g {
    Some(Formula(f)) => "Google では =" + f
    Some(ArrayPart) => "Google では配列の結果の一部"
    None => ""
  }
}
