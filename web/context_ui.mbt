///|
/// 右クリックのメニュー。見出しの上なら行と列の操作（POST /api/rows/insert など、/api/rows/hidden、/api/rows/height）、
/// セルの上なら切り取り、コピー、貼り付け、行か列の挿入と削除、内容のクリア、並べ替え（POST /api/sort）、コメント、書式。
/// キーと同じ動きの項目は、キーの受け手と同じ関数を呼ぶ。送った後の形は、届いた event（rows、hidden、size、sort）で取り直す。
/// 挿入、削除、隠す、大きさは元に戻すの 1 歩になる（Step::Lines）。

///|
/// 行か列を a から b まで丸ごと選ぶ。打つ先はその最初の行（列）の左（上）のセル。
fn select_lines(
  app : App,
  sv : SheetView,
  axis : @core.Axis,
  a : Int32,
  b : Int32,
) -> Unit {
  let pos = scroll_pos()
  let next : Selection = match axis {
    Rows =>
      {
        cursor: { row: a, col: 0, },
        anchor: { row: a, col: 0, },
        corner: { row: b, col: sv.cols.count() - 1, },
        tab_col: None,
      }
    Cols =>
      {
        cursor: { row: 0, col: a, },
        anchor: { row: 0, col: a, },
        corner: { row: sv.rows.count() - 1, col: b, },
        tab_col: None,
      }
  }
  // 見せるのは押した行（列）で、反対の向きはスクロールを動かさない（今の左上の番号）
  let shown : @core.CellRef = match axis {
    Rows =>
      {
        row: b,
        col: hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], gutter_w).unwrap_or(
          0,
        ),
      }
    Cols =>
      {
        row: hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], gutter_h).unwrap_or(
          0,
        ),
        col: b,
      }
  }
  apply_selection(app, sv, next, shown, load=true)
}

///|
/// 格子の (x, y) が行か列の見出しの上なら、その向きと番号。
fn header_at(sv : SheetView, x : Double, y : Double) -> (@core.Axis, Int32)? {
  let pos = scroll_pos()
  if x < gutter_w && y >= gutter_h {
    hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], y).map(r => (Rows, r))
  } else if y < gutter_h && x >= gutter_w {
    hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], x).map(c => (Cols, c))
  } else {
    None
  }
}

///|
fn cross_count(sv : SheetView, axis : @core.Axis) -> Int32 {
  match axis {
    Rows => sv.cols.count()
    Cols => sv.rows.count()
  }
}

///|
/// 格子を右クリックした。x、y は格子の左上から、cx、cy は画面の座標。
fn on_context(
  app : App,
  x : Double,
  y : Double,
  cx : Double,
  cy : Double,
) -> Unit {
  guard app.sheet is Some(sv) && !app.is_editing() else { return }
  // 前の断りは、このメニューの操作の結果と取り違えないよう消す
  app.notify(n => n.outcome(None))
  let target = match header_at(sv, x, y) {
    Some((axis, i)) => {
      let (t, reselect) = lines_target(
        app.range(sv),
        axis,
        i,
        cross_count(sv, axis),
      )
      if reselect {
        select_lines(app, sv, axis, i, i)
      }
      t
    }
    None => {
      let pos = scroll_pos()
      guard hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], y) is Some(r) &&
        hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], x) is Some(c) else {
        return
      }
      let m = app.range(sv)
      if !(m.r0 <= r && r <= m.r1 && m.c0 <= c && c <= m.c1) {
        select_cell(app, { row: r, col: c, })
      }
      Cells(app.range(sv))
    }
  }
  show_menu(app, { target, at: (cx, cy), })
}

///|
/// メニュー m を、右クリックした所に開く。
fn show_menu(app : App, m : OpenMenu) -> Unit {
  let { target, at, } = m
  open_popup(app, LineMenu(m))
  schedule(app)
  let label = match target {
    Lines(..) => "行と列"
    Cells(_) => "セル"
    InsertLines(_) => "挿入"
    DeleteLines(_) => "削除"
  }
  open_line_menu(
    at.0,
    at.1,
    label,
    Json::array(
      menu_items(
        target,
        can_format=app.book.can_format,
        freeze=app.sheet.bind(sv => sv.freeze),
      ).map(i => {
        Json::array([
          Json::string(i.act),
          Json::string(i.label),
          Json::string(i.key),
          Json::boolean(i.danger),
          Json::boolean(i.sep),
        ])
      }),
    ).stringify(),
  )
}

///|
/// メニューの項目を押した。
fn on_menu_item(app : App, act : String) -> Unit {
  // DOM は項目を押した時点で閉じている
  guard app.sheet is Some(sv) &&
    app.popup.line_picked() is Some(({ target, at, }, next)) else {
    return
  }
  app.popup = next
  match (target, act) {
    (Lines(axis~, at~, count~), "insert") =>
      send_line_edit(app, sv, Insert, axis, at, count)
    (Lines(axis~, at~, count~), "delete") =>
      send_line_edit(app, sv, Delete, axis, at, count)
    (Cells(m), "insert") => show_menu(app, { target: InsertLines(m), at, })
    (Cells(m), "delete") => show_menu(app, { target: DeleteLines(m), at, })
    (InsertLines(m), _) => send_second_step(app, sv, m, act, Insert)
    (DeleteLines(m), _) => send_second_step(app, sv, m, act, Delete)
    (Cells(_), "cut" | "copy") => copy_selection(app, act == "cut") |> ignore
    (Cells(_), "paste") => {
      // 許可を聞いている間に、別のシートかブックを開くか、選び直していたら貼らない（⌘V は押したときの選択に貼る）
      let mark = app.mark_open(sv)
      let sel = app.sel
      clipboard_read(
        fn(html, text) {
          guard app.still_open(mark) is Some(_) && app.sel == sel else {
            return
          }
          paste_clipboard(app, html, text) |> ignore
        },
        fn(why) {
          app.notify(n => {
            n.refused(
              "クリップボードを読めなかった（\{why}）。⌘V で貼り付けてください",
            )
          })
        },
      )
    }
    (Cells(_), "clear") => clear_range(app, sv)
    (Cells(_), "comment") => comment_action(app, "new", "")
    (Cells(_), "format") => open_format_bar()
    (Lines(axis~, at~, count~), "freeze") =>
      send_freeze(app, sv, Some(freeze_upto(axis, at + count - 1, sv.freeze)))
    (Lines(_), "unfreeze") => send_freeze(app, sv, None)
    (Lines(axis~, at~, count~), "hide" | "show") => {
      let body : @view.HiddenBody = {
        sheet: sv.name,
        axis,
        at,
        count,
        hidden: act == "hide",
        expect: None,
        base: Some(app.version),
      }
      post_line(app, @view.Route::Hidden(axis), body.to_json())
    }
    (Lines(axis~, at~, count~), "size") => {
      let axis_view = match axis {
        Rows => sv.rows
        Cols => sv.cols
      }
      let px = axis_view.size(at)
      let (title, unit) = match axis {
        Rows => ("行の高さ", "高さ（ポイント）")
        Cols => ("列の幅", "幅（標準の文字の数）")
      }
      let shown = if px > 0.0 {
        let v = size_of_px(axis, px)
        ((v * 100.0).round() / 100.0).to_string()
      } else {
        ""
      }
      ask_line_size(title, unit, shown, fn(text) {
        // 数の読み方はセルに打った数と同じにする（全角や桁区切りも受ける）
        let n = match
          @view.parse_input(
            text.trim().to_owned(),
            date_system=app.book.date_system(),
          ).entry {
          Value(Number(v)) => v
          _ => -1.0
        }
        match n {
          v if v > 0.0 && v <= @view.size_limit(axis) =>
            send_size(app, sv, axis, [size_span(at, Some(v), count~)])
          _ =>
            app.notify(n => {
              n.refused(
                "\{title}は 0 より大きく \{@view.size_limit(axis)} までの数で打つ",
              )
            })
        }
      })
    }
    (Lines(axis~, at~, count~), "fit") =>
      fit_lines(app, sv, axis, Array::makei(count, k => at + k))
    (Cells(m), "sort-asc" | "sort-desc") => {
      let filter = sv.filter.map(f => f.range())
      let desc = act == "sort-desc"
      let col = app.sel.cursor.col
      match sort_target(m, filter) {
        Fixed(range, header~) =>
          send_sort(app, sv.name, range, col, desc, header)
        Region => sort_region(app, sv, m.top_left(), col, desc)
      }
    }
    _ => ()
  }
}

///|
/// 挿入か削除（op）の 2 段目の項目 act を、選んだ範囲 m に当てて送る。
fn send_second_step(
  app : App,
  sv : SheetView,
  m : Merge,
  act : String,
  op : @view.LineOp,
) -> Unit {
  match second_step(m, act, op) {
    Some(WholeLines(axis~, at~, count~)) =>
      send_line_edit(app, sv, op, axis, at, count)
    Some(ShiftCells(range, shift)) => {
      let body : @view.CellsBody = {
        sheet: sv.name,
        range,
        shift,
        base: Some(app.version),
        drop_comments: false,
      }
      post_line(app, @view.Route::ShiftCells(op), body.to_json(), what="セル")
    }
    None => ()
  }
}

///|
/// 行か列を挿入するか消す。通った後の形は event で取り直す。
fn send_line_edit(
  app : App,
  sv : SheetView,
  op : @view.LineOp,
  axis : @core.Axis,
  at : Int32,
  count : Int32,
) -> Unit {
  let body : @view.RowsBody = {
    sheet: sv.name,
    edit: op.line_edit(axis)(at, count),
    base: Some(app.version),
    deleted: None,
    drop_comments: false,
  }
  post_line(app, @view.line_route(body.edit), body.to_json())
}

///|
/// 1 つのセル at から並べる。値の続く範囲と見出しの推しをサーバーに聞き、その範囲を col の列で並べる。
/// 範囲が 1 行（見出しを除いて並べる行が無い）なら断る。
fn sort_region(
  app : App,
  sv : SheetView,
  at : @core.CellRef,
  col : Int32,
  descending : Bool,
) -> Unit {
  let query = [("name", sv.name), ("at", at.to_a1())]
  let mark = app.mark_open(sv)
  fetch_text(@view.Route::Region, query, app.token, fn(status, body) {
    // 聞いている間に別のシートかブックを開いていたら、並べない
    guard app.still_open(mark) is Some(_) else { return }
    let j = @json.parse(body) catch { _ => Json::null() }
    guard status == 200 &&
      str(field(j, "range")) is Some(a1) &&
      @core.Range::parse(a1) is Some(range) else {
      app.notify(n => {
        n.refused(
          "並べる範囲を決められなかった（\{status}）: " +
          @view.error_of_reply(j).unwrap_or(body),
        )
      })
      return
    }
    let header = field(j, "header") is Some(True)
    let first = if header { range.start.row + 1 } else { range.start.row }
    if first >= range.end.row {
      app.notify(n => {
        n.refused(
          "並べる行が無い。並べる範囲を選んでから並べ替える",
        )
      })
      return
    }
    send_sort(app, sv.name, range, col, descending, header)
  })
}

///|
/// 行と列の口へ送る。通った後の形は event で取り直す。断られたら帯に出す。
fn post_line(
  app : App,
  route : @view.Route,
  body : Json,
  what~ : String = "行か列",
) -> Unit {
  // 返事で元に戻すの歩を積むので、その前に押した元に戻すは返事の後に流す
  write_started(app)
  app.post(route, body.stringify(), fn(status, text) {
    defer write_done(app)
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      app.notify(n => {
        n.refused(
          "\{what}を変えられなかった（\{status}）: " +
          @view.error_of_reply(reply).unwrap_or(text),
        )
      })
      return
    }
    note_version(app, reply)
    let read = match LineReply::read(route, reply) {
      Ok(r) => r
      Err(m) => {
        app.notify(n => n.refused(unread_reply_text(m)))
        return
      }
    }
    if line_step_of_reply(route, body, read, layout=app.layout.version)
      is Some(step) {
      app.history.wrote(Lines(step))
    }
    // 表、メモ、図、ハイパーリンクに掛かる削除は、足し直しても保存で戻らないので、サーバーが undo を null にする
    // 通った書き込みの前の断りは app.post が消している
    if delete_blocked(read) is Some(text) {
      app.notify(n => n.refused(text))
    }
  })
}

///|
/// 行か列を丸ごと選んで広げるときの起点の番号（選んだ範囲の起点の角）。
fn line_anchor(app : App, axis : @core.Axis) -> Int32 {
  match axis {
    Rows => app.sel.anchor.row
    Cols => app.sel.anchor.col
  }
}

///|
/// 開いている右クリックのメニュー。閉じたら App の popup は Closed で、座標を持たない。
priv struct OpenMenu {
  /// メニューを開いた先
  target : MenuTarget
  /// メニューを開いた画面の座標。2 段目（挿入と削除の向き）を同じ所に開く
  at : (Double, Double)
}

///|
/// 固定を freeze にする（None で外す）。元に戻すの 1 歩になる。開いたときの固定を expect に送り、
/// ほかで変わっていればサーバーが 409 で断る。断られたら、シートの形を読み直して今の固定にする。
fn send_freeze(app : App, sv : SheetView, freeze : @core.Freeze?) -> Unit {
  let body : @view.FreezeBody = {
    sheet: sv.name,
    freeze,
    expect: Some(sv.freeze),
    base: Some(app.version),
  }
  let sheet = sv.name
  send_step(
    app,
    FreezeApi,
    body.to_json(),
    fn(step) { app.history.wrote(step) },
    fn() { reload_layout(app, sheet) },
  )
}
