///|
/// 右クリックのメニュー。見出しの上なら行と列の操作（POST /api/rows/insert など、/api/rows/hidden、/api/rows/height）、
/// セルの上なら並べ替え（POST /api/sort）。送った後の形は、届いた event（rows、hidden、size、sort）で取り直す。
/// 挿入、隠す、大きさは元に戻すの 1 歩になる（Step::Lines）。
/// FIXME: 削除は元に戻せない。サーバーの返事に、消したセルを戻す undo が要る（逆の挿入は空の行を足すだけ）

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
        cursor: (a, 0),
        anchor: (a, 0),
        corner: (b, sv.cols.count() - 1),
        tab_col: None,
      }
    Cols =>
      {
        cursor: (0, a),
        anchor: (0, a),
        corner: (sv.rows.count() - 1, b),
        tab_col: None,
      }
  }
  // 見せるのは押した行（列）で、反対の向きはスクロールを動かさない（今の左上の番号）
  let shown = match axis {
    Rows =>
      (
        b,
        hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], gutter_w).unwrap_or(
          0,
        ),
      )
    Cols =>
      (
        hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], gutter_h).unwrap_or(
          0,
        ),
        b,
      )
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
  app.menu_target = Some(target)
  schedule(app)
  open_line_menu(
    cx,
    cy,
    Json::array(
      menu_items(target).map(p => {
        Json::array([
          Json::string(p.0),
          Json::string(p.1),
          Json::boolean(p.0 == "delete"),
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
    (Lines(axis~, at~, count~), "insert" | "delete") => {
      let edit : @core.LineEdit = if act == "insert" {
        Insert(axis~, at~, count~, across=Whole)
      } else {
        Delete(axis~, at~, count~, across=Whole)
      }
      post_line(app, @view.line_edit_path(edit), {
        "sheet": Json::string(sv.name),
        "at": Json::number(at.to_double()),
        "count": Json::number(count.to_double()),
        "base": Json::number(app.version.to_double()),
      })
    }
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
      post_line(app, @view.hidden_path(axis), body.to_json())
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
            send_size(app, sv, axis, at, Some(v), count~)
          _ => {
            app.edit_error = "\{title}は 0 より大きく \{@view.size_limit(axis)} までの数で打つ"
            show_errors(app)
          }
        }
      })
    }
    (Cells(m), "sort-asc" | "sort-desc") => {
      let filter = sv.filter.map(f => f.range())
      let desc = act == "sort-desc"
      let col = app.sel.cursor.1
      match sort_target(m, filter) {
        Fixed(range, header~) =>
          send_sort(app, sv.name, range, col, desc, header)
        Region => sort_region(app, sv, (m.r0, m.c0), col, desc)
      }
    }
    _ => ()
  }
}

///|
/// 1 つのセル at から並べる。値の続く範囲と見出しの推しをサーバーに聞き、その範囲を col の列で並べる。
/// 範囲が 1 行（見出しを除いて並べる行が無い）なら断る。
fn sort_region(
  app : App,
  sv : SheetView,
  at : (Int32, Int32),
  col : Int32,
  descending : Bool,
) -> Unit {
  let url = "/api/region?name=" +
    encode_component(sv.name) +
    "&at=" +
    address(at.0, at.1)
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
fn post_line(app : App, path : String, body : Json) -> Unit {
  post_json(path, app.token, body.stringify(), fn(status, text) {
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      app.edit_error = "行か列を変えられなかった（\{status}）: " +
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
    Rows => app.sel.anchor.0
    Cols => app.sel.anchor.1
  }
}
