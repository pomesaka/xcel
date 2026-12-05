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
/// 今の選んだ範囲。範囲の起点と、範囲の動く角を角にする。
fn App::range(self : App, sv : SheetView) -> Merge {
  selection_range(
    sv.merges,
    self.anchor_r,
    self.anchor_c,
    self.end_r,
    self.end_c,
  )
}

///|
/// 選んだ範囲を薄く塗り（選んだセルは塗らない）、範囲と選んだセルの枠を描き、editor を選んだセルの上に置く。draw の最後に呼ぶ。
/// FIXME: 固定した行か列をまたぐ範囲は、スクロールすると固定の側とずれた 1 つの長方形で描く
fn draw_selection(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let (x, y, w, h) = cell_rect(sv, app.sel_r, app.sel_c)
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
/// 選んだ範囲の塗り（selection_color を薄くしたもの）。
let range_fill = "rgba(31, 122, 77, 0.12)"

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
  app.anchor_r = r
  app.anchor_c = c
  app.end_r = r
  app.end_c = c
  show_cell(app, sv, r, c)
  set_address(address(r, c))
  load_input(app)
  render_comments(app, "")
  schedule(app)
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
/// 選んだセルを残して、範囲の動く角を (r, c) にする（Shift と矢印、Shift を押しながら押す、ドラッグ）。
/// Excel と同じく、打つ先と数式バーは選んだセルのまま。範囲の中で打つ先を送った後なら、起点を選んだセルに戻してから広げる
/// （選んだセルがいつも範囲の中にあるように）。
fn extend_selection(app : App, r : Int32, c : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  app.anchor_r = app.sel_r
  app.anchor_c = app.sel_c
  app.end_r = r
  app.end_c = c
  show_cell(app, sv, r, c)
  set_address(range_address(sv.merges, app.range(sv)))
  render_comments(app, "")
  schedule(app)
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
  advance(app, dr, dc)
}

///|
/// Enter と Tab。範囲を選んでいれば、範囲を残して打つ先だけを範囲の中で送る。1 つのセルなら move_selection と同じ。
fn advance(app : App, dr : Int32, dc : Int32) -> Unit {
  guard app.sheet is Some(sv) else { return }
  if dr == 0 && dc == 0 {
    return
  }
  match
    next_in_range(
      sv.rows,
      sv.cols,
      sv.merges,
      app.range(sv),
      app.sel_r,
      app.sel_c,
      dr,
      dc,
    ) {
    Some((r, c)) => {
      app.sel_r = r
      app.sel_c = c
      show_cell(app, sv, r, c)
      load_input(app)
      // 番地の右のコメントの印は、打つ先のセルのコメントを出す
      render_comments(app, "")
      schedule(app)
    }
    None => move_selection(app, dr, dc)
  }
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
      })
    }
  }
  let body : @view.SetBody = {
    sheet: sv.name,
    cells,
    client: app.client,
    base: Some(app.version),
  }
  send_set(app, body.to_json(), fn(step) { app.history.wrote(step) }, fn() {
    ()
  })
}

///|
/// 一度に消せるセルの数。全部の行や列を選んで消すと、本文が何 MB にもなるため。
let clear_max : Int32 = 10000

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
    Advance(dr, dc) => {
      advance(app, dr, dc)
      true
    }
    Extend(dr, dc) => {
      let (r, c) = move_cell(
        sv.rows,
        sv.cols,
        sv.merges,
        app.end_r,
        app.end_c,
        dr,
        dc,
      )
      extend_selection(app, r, c)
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
/// 格子の押し方。
#derive(Eq, Debug)
priv enum PointerKind {
  Press
  Double
  /// Shift を押しながら押した
  ShiftPress
  /// 押したまま動かした
  Drag
}

///|
/// setup_editing が渡す押し方の番号（0 押した、1 ダブルクリック、2 Shift、3 ドラッグ）。知らない番号は None。
fn PointerKind::of_code(code : Int32) -> PointerKind? {
  match code {
    0 => Some(Press)
    1 => Some(Double)
    2 => Some(ShiftPress)
    3 => Some(Drag)
    _ => None
  }
}

///|
/// 格子を押した。編集中なら確定してから選ぶ。ダブルクリックは今の中身から編集を始める。
fn on_pointer(app : App, x : Double, y : Double, kind : PointerKind) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let pos = scroll_pos()
  match
    (
      hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], y),
      hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], x),
    ) {
    (Some(r), Some(c)) => {
      match kind {
        Double => {
          start_edit(app, true)
          return
        }
        // 範囲を広げる操作は、編集中なら受けない（打っている式に範囲を入れる操作は、まだ無い）
        ShiftPress | Drag => {
          if !app.editing && (r != app.end_r || c != app.end_c) {
            extend_selection(app, r, c)
          }
          return
        }
        Press => ()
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
