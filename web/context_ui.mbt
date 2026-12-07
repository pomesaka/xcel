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
  guard app.sheet is Some(sv) && !app.editing else { return }
  // 前の断りは、このメニューの操作の結果と取り違えないよう消す
  if app.edit_error != "" {
    app.edit_error = ""
    show_errors(app)
  }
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
        select_cell(app, r, c)
      }
      Cells(app.range(sv))
    }
  }
  app.menu_at = (cx, cy)
  show_menu(app, target)
}

///|
/// target のメニューを、右クリックした所に開く。
fn show_menu(app : App, target : MenuTarget) -> Unit {
  app.menu_target = Some(target)
  schedule(app)
  let label = match target {
    Lines(..) => "行と列"
    Cells(_) => "セル"
    InsertLines(_) => "挿入"
    DeleteLines(_) => "削除"
  }
  open_line_menu(
    app.menu_at.0,
    app.menu_at.1,
    label,
    Json::array(
      menu_items(target, can_format=app.can_format).map(i => {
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
  guard app.sheet is Some(sv) && app.menu_target is Some(target) else { return }
  app.menu_target = None
  match (target, act) {
    (Lines(axis~, at~, count~), "insert" | "delete") =>
      send_line_edit(app, sv, act == "insert", axis, at, count)
    (Cells(m), "insert") => show_menu(app, InsertLines(m))
    (Cells(m), "delete") => show_menu(app, DeleteLines(m))
    (InsertLines(m) | DeleteLines(m), _) => {
      let insert = target is InsertLines(_)
      match second_step(m, act, insert) {
        Some(WholeLines(axis~, at~, count~)) =>
          send_line_edit(app, sv, insert, axis, at, count)
        Some(ShiftCells(range, shift)) => {
          let body : @view.CellsBody = {
            sheet: sv.name,
            range,
            shift,
            base: Some(app.version),
          }
          post_line(
            app,
            @view.Route::ShiftCells(@view.LineOp::of_shift(shift)).path(),
            body.to_json(),
            what="セル",
          )
        }
        None => ()
      }
    }
    (Cells(_), "cut" | "copy") => copy_selection(app, act == "cut") |> ignore
    (Cells(_), "paste") => {
      // 許可を聞いている間に、別のシートかブックを開くか、選び直していたら貼らない（⌘V は押したときの選択に貼る）
      let seq = app.open_seq
      let sel = app.sel
      clipboard_read(
        fn(html, text) {
          guard app.open_seq == seq &&
            app.sheet is Some(now) &&
            now.name == sv.name &&
            app.sel == sel else {
            return
          }
          paste_clipboard(app, html, text) |> ignore
        },
        fn(why) {
          app.edit_error = "クリップボードを読めなかった（\{why}）。⌘V で貼り付けてください"
          show_errors(app)
        },
      )
    }
    (Cells(_), "clear") => clear_range(app, sv)
    (Cells(_), "comment") => comment_action(app, "new", "")
    (Cells(_), "format") => open_format_bar()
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
      post_line(app, @view.Route::Hidden(axis).path(), body.to_json())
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
            date_system=date_system(app),
          ).entry {
          Value(Number(v)) => v
          _ => -1.0
        }
        match n {
          v if v > 0.0 && v <= @view.size_limit(axis) =>
            send_size(app, sv, axis, [size_span(at, Some(v), count~)])
          _ => {
            app.edit_error = "\{title}は 0 より大きく \{@view.size_limit(axis)} までの数で打つ"
            show_errors(app)
          }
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
/// 行か列を挿入するか消す。通った後の形は event で取り直す。
fn send_line_edit(
  app : App,
  sv : SheetView,
  insert : Bool,
  axis : @core.Axis,
  at : Int32,
  count : Int32,
) -> Unit {
  let edit : @core.LineEdit = if insert {
    Insert(axis~, at~, count~, across=Whole)
  } else {
    Delete(axis~, at~, count~, across=Whole)
  }
  post_line(app, @view.line_route(edit).path(), {
    "sheet": Json::string(sv.name),
    "at": Json::number(at.to_double()),
    "count": Json::number(count.to_double()),
    "base": Json::number(app.version.to_double()),
  })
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
  let url = "/api/region?name=" +
    encode_component(sv.name) +
    "&at=" +
    address(at.row, at.col)
  let seq = app.open_seq
  fetch_text(url, app.token, fn(status, body) {
    // 聞いている間に別のシートかブックを開いていたら、並べない
    guard app.open_seq == seq && app.sheet is Some(now) && now.name == sv.name else {
      return
    }
    let j = @json.parse(body) catch { _ => Json::null() }
    guard status == 200 &&
      str(field(j, "range")) is Some(a1) &&
      @core.Range::parse(a1) is Some(range) else {
      app.edit_error = "並べる範囲を決められなかった（\{status}）: " +
        str(field(j, "error")).unwrap_or(body)
      show_errors(app)
      return
    }
    let header = field(j, "header") is Some(True)
    let first = if header { range.start.row + 1 } else { range.start.row }
    if first >= range.end.row {
      app.edit_error = "並べる行が無い。並べる範囲を選んでから並べ替える"
      show_errors(app)
      return
    }
    send_sort(app, sv.name, range, col, descending, header)
  })
}

///|
/// 行と列の口へ送る。通った後の形は event で取り直す。断られたら帯に出す。
fn post_line(
  app : App,
  path : String,
  body : Json,
  what~ : String = "行か列",
) -> Unit {
  post_json(path, app.token, app.client, body.stringify(), fn(status, text) {
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      app.edit_error = "\{what}を変えられなかった（\{status}）: " +
        str(field(reply, "error")).unwrap_or(text)
      show_errors(app)
      return
    }
    note_version(app, reply)
    if line_step_of_reply(path, body, reply, layout=app.layout) is Some(step) {
      app.history.wrote(Lines(step))
    }
    // 表、メモ、図、ハイパーリンクに掛かる削除は、足し直しても保存で戻らないので、サーバーが undo を null にする
    if delete_blocked(reply) is Some(text) {
      app.edit_error = text
      show_errors(app)
    } else if app.edit_error != "" {
      app.edit_error = ""
      show_errors(app)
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
