///|
/// セルを選んで直す操作を DOM に当てる。キーから何をするかは edit.mbt の key_action が決める。

///|
/// 番地（B3 など）。
fn address(r : Int32, c : Int32) -> String {
  col_letters(c) + (r + 1).to_string()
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
  let x = gutter_w +
    sv.cols.start(c0) -
    (if c0 >= sv.freeze_cols { pos[0] } else { 0.0 })
  let y = gutter_h +
    sv.rows.start(r0) -
    (if r0 >= sv.freeze_rows { pos[1] } else { 0.0 })
  (
    x,
    y,
    sv.cols.start(c1 + 1) - sv.cols.start(c0),
    sv.rows.start(r1 + 1) - sv.rows.start(r0),
  )
}

///|
/// 選んだセルの枠を描き、editor をその上に置く。draw の最後に呼ぶ。
fn draw_selection(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let (x, y, w, h) = cell_rect(sv, app.sel_r, app.sel_c)
  // スクロールする側のセルは、固定した行と列の下に隠れる所を描かない
  let cx = gutter_w +
    (if app.sel_c >= sv.freeze_cols {
      sv.cols.start(sv.freeze_cols)
    } else {
      0.0
    })
  let cy = gutter_h +
    (if app.sel_r >= sv.freeze_rows {
      sv.rows.start(sv.freeze_rows)
    } else {
      0.0
    })
  clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
  stroke_rect(app.ctx, x + 1.0, y + 1.0, w - 1.0, h - 1.0, selection_color, 2.0)
  clip_end(app.ctx)
  place_editor(
    x,
    y,
    w,
    h,
    app.editing,
    "セル " + address(app.sel_r, app.sel_c),
  )
}

///|
let selection_color = "#1f7a4d"

///|
/// セルを選ぶ。見えない所ならスクロールして見せ、数式バーに中身を出す。
fn select_cell(app : App, r : Int32, c : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let (r, c) = match merge_at(sv.merges, r, c) {
    Some(m) => (m.r0, m.c0)
    None => (r, c)
  }
  app.sel_r = r
  app.sel_c = c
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
  set_address(address(r, c))
  load_input(app)
  schedule(app)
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
  if !app.editing {
    set_bar_text("")
  }
  let seq = app.select_seq
  let url = "/api/cell?name=" +
    encode_component(sv.name) +
    "&at=" +
    address(app.sel_r, app.sel_c)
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
  })
}

///|
/// 編集を始める。keep なら今の中身から（F2、ダブルクリック）、そうでなければ空から。
/// 中身がまだ届いていなければ、空で始めて、届いたときに前へ足す（load_input）。
fn start_edit(app : App, keep : Bool) -> Unit {
  app.editing = true
  app.edit_in_bar = false
  if keep && !app.input_ready {
    app.edit_when_ready = true
    set_input_text("")
  } else {
    set_input_text(if keep { app.input } else { "" })
  }
  caret_to_end()
  schedule(app)
}

///|
/// 編集を終える（確定でも取り消しでも）。editor は空に、数式バーは選んだセルの中身に戻す。
fn end_edit(app : App) -> Unit {
  app.editing = false
  app.edit_when_ready = false
  set_input_text("")
  set_bar_text(if app.input_ready { app.input } else { "" })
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
  let at = @core.CellRef::{ row: app.sel_r, col: app.sel_c, }
  // 打ったものを先に数式バーの中身にしておく（返事が来て取り直すまでの間）
  app.input = text
  end_edit(app)
  write_entry(
    app,
    sv.name,
    at,
    @view.parse_input(
      text,
      date_system=if app.date1904 { Date1904 } else { Date1900 },
    ),
  )
  move_selection(app, dr, dc)
}

///|
fn move_selection(app : App, dr : Int32, dc : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  if dr == 0 && dc == 0 {
    return
  }
  let (r, c) = move_cell(
    sv.rows,
    sv.cols,
    sv.merges,
    app.sel_r,
    app.sel_c,
    dr,
    dc,
  )
  select_cell(app, r, c)
}

///|
/// 1 つのセルを書く。
fn write_entry(
  app : App,
  sheet : String,
  at : @core.CellRef,
  input : @view.Input,
) -> Unit {
  let body : @view.SetBody = {
    sheet,
    cells: [
      {
        at,
        entry: input.entry,
        expect: None,
        style: input.num_fmt.map(n => @view.StyleWrite::Typed(n)),
      },
    ],
    client: app.client,
    base: Some(app.version),
  }
  send_set(app, body.to_json(), fn(step) { app.history.wrote(step) }, fn() {
    ()
  })
}

///|
/// POST /api/set を送り、書けた分を on_step に渡す。失敗したら on_fail を呼ぶ。失敗と、書かなかったセルは帯に出す。
/// 送っている間は writing が正で、その間の元に戻すとやり直すは受けない（返事の前に戻すと、1 つ前の書き込みを戻すため）。
fn send_set(
  app : App,
  body : Json,
  on_step : (Step) -> Unit,
  on_fail : () -> Unit,
) -> Unit {
  app.writing += 1
  post_json("/api/set", app.token, body.stringify(), fn(status, text) {
    app.writing -= 1
    // 待たせていた元に戻すとやり直すを、この返事を列に積んだ後で 1 つずつ流す
    defer (if app.writing == 0 && !app.queued_reverts.is_empty() {
      revert(app, app.queued_reverts.remove(0))
    })
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      app.edit_error = "書けなかった（\{status}）: " +
        str(field(reply, "error")).unwrap_or(text) +
        "。F2 で打った文字から直して、Enter で打ち直す"
      show_errors(app)
      on_fail()
      return
    }
    note_version(app, reply)
    if step_of_reply(reply) is Some(step) {
      on_step(step)
    }
    let skipped = skipped_cells(reply)
    app.edit_error = if skipped.is_empty() {
      ""
    } else {
      "ほかで変わったので、書かなかったセル: " +
      skipped.join("、")
    }
    show_errors(app)
    load_input(app)
  })
}

///|
/// 返事か change の version を覚える。
fn note_version(app : App, j : Json) -> Unit {
  let v = num(field(j, "version")).to_int()
  if v > app.version {
    app.version = v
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
  guard list.pop() is Some(step) else { return }
  send_set(
    app,
    revert_request(step, app.client),
    fn(back) {
      if undo {
        app.history.undone(back)
      } else {
        app.history.redone(back)
      }
    },
    fn() { list.push(step) },
  )
}

///|
/// editor か数式バーのキー。true を返すと、ブラウザの既定の動きを止める。
fn on_key(
  app : App,
  key : String,
  shift : Bool,
  cmd : Bool,
  from_bar : Bool,
) -> Bool {
  guard app.sheet is Some(sv) else { return false }
  // 編集していない数式バーのキーはブラウザに任せる（Tab で格子へ出る。セルは動かさない）
  if from_bar && !app.editing {
    return false
  }
  match key_action(key, shift, cmd, app.editing) {
    Move(dr, dc) => {
      move_selection(app, dr, dc)
      true
    }
    Commit(dr, dc) => {
      commit(app, dr, dc)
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
      write_entry(
        app,
        sv.name,
        @core.CellRef::{ row: app.sel_r, col: app.sel_c, },
        { entry: Value(Empty), num_fmt: None, },
      )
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
    FocusBand => {
      focus_active_tab()
      true
    }
    Pass => false
  }
}

///|
/// editor か数式バーの文字が変わった。編集していなければ、打った文字から編集を始める。
/// 数式バーは focus しただけでは編集にしない（Tab で通り抜けたときに、確定して選んだセルを動かさないため）。
fn on_input(app : App, from_bar : Bool) -> Unit {
  if !app.editing {
    app.editing = true
    // セルに打つのは中身を置き換える。数式バーに打つのは中身を直すので、届いていなければ届いた中身の後ろへ足す
    app.edit_in_bar = from_bar
    if from_bar && !app.input_ready {
      app.edit_when_ready = true
    }
    schedule(app)
  }
}

///|
/// 格子を押した。編集中なら確定してから選ぶ。ダブルクリックは今の中身から編集を始める。
fn on_pointer(app : App, x : Double, y : Double, dbl : Bool) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let pos = scroll_pos()
  match
    (
      hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], y),
      hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], x),
    ) {
    (Some(r), Some(c)) => {
      if dbl {
        start_edit(app, true)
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
    }
    _ => ()
  }
}
