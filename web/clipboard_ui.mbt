///|
/// ⌘C と ⌘X。選んだ範囲をサーバーから読み、タブ区切りと HTML をクリップボードに書く。範囲は点線で囲む。
/// 編集中は何もしない（ブラウザが入力欄の文字を写す）。扱ったら true。
fn copy_selection(app : App, cut : Bool) -> Bool {
  guard !app.editing && app.sheet is Some(sv) else { return false }
  let m = app.range(sv)
  if m.count() > @view.cell_write_limit.to_int64() {
    app.edit_error = "コピーできない。範囲が \{group_digits(@view.cell_write_limit)} セルを超えている。範囲を分けてコピーする"
    show_errors(app)
    return true
  }
  // 前の断りは、この操作の結果と取り違えないよう消す
  app.edit_error = ""
  show_errors(app)
  app.clip_seq += 1
  let clip : Clip = {
    path: app.path,
    sheet: sv.name,
    range: m,
    cut,
    id: app.clip_seq,
    client: app.client,
    version: Some(app.version),
  }
  app.clip = Some(clip)
  schedule(app)
  let url = "/api/range?name=" +
    encode_component(sv.name) +
    "&range=" +
    merge_a1(m)
  clipboard_write(
    fn(resolve, reject) {
      fetch_text(url, app.token, fn(status, body) {
        let j = @json.parse(body) catch { _ => Json::null() }
        match (status, range_rows(j)) {
          (200, Some((_, texts))) =>
            resolve(tsv_of(texts), html_of(texts, Some(clip)))
          _ => reject(str(field(j, "error")).unwrap_or("\{status}"))
        }
      })
    },
    fn(why) {
      if app.clip == Some(clip) {
        app.clip = None
        schedule(app)
      }
      app.edit_error = "クリップボードに書けなかった: \{why}"
      show_errors(app)
    },
  )
  true
}

///|
/// ⌘V。貼り方は paste_kind が決める。編集中は何もしない。扱ったら true。
fn paste_clipboard(app : App, html : String, text : String) -> Bool {
  guard !app.editing && app.sheet is Some(sv) else { return false }
  let payload = xcel_payload_of_html(html)
  let clip = if payload == "" {
    None
  } else {
    clip_of_json(@json.parse(payload) catch { _ => Json::null() })
  }
  app.edit_error = ""
  show_errors(app)
  match paste_kind(clip, app.path, app.clip, app.client) {
    Refuse(why) => {
      app.edit_error = why
      show_errors(app)
    }
    FromBook(c) => paste_from_book(app, sv, c, text)
    FromText => paste_text(app, sv, text)
  }
  true
}

///|
/// タブ区切りの文字を、打ったのと同じに貼る。note は、通ったら帯に出す知らせ。
fn paste_text(app : App, sv : SheetView, text : String, note? : String) -> Unit {
  let rows = parse_tsv(text)
  if !rows.is_empty() {
    paste_source(
      app,
      sv,
      {
        origin: (0, 0),
        rows: rows.map(r => r.map(t => Typed(t))),
        styles: false,
        shift: false,
      },
      note?,
    )
  }
}

///|
/// 同じブックの範囲 c を読み直して貼る。切り取りは、読み直さずにサーバーで動かす（move_cut）。
/// コピーした後に番地のずれる編集があった（別の画面か読み込み直す前のコピー）とサーバーが断れば、text（コピーしたときの
/// 文字）で貼る。ずれた後の範囲を読むと、別のセルを写すため。
fn paste_from_book(app : App, sv : SheetView, c : Clip, text : String) -> Unit {
  if c.cut {
    move_cut(app, sv, c)
    return
  }
  let url = "/api/range?name=" +
    encode_component(c.sheet) +
    "&range=" +
    merge_a1(c.range) +
    (match c.version {
      Some(v) => "&base=" + v.to_string()
      None => ""
    })
  fetch_text(url, app.token, fn(status, body) {
    let j = @json.parse(body) catch { _ => Json::null() }
    if c.version is Some(_) && (status == 409 || status == 400) {
      guard app.sheet is Some(now) && now.name == sv.name else { return }
      // 知らせは書き込みの返事で帯を書き直すときに出す（先に出すと、返事が消す）
      let why = if status == 409 {
        "コピーした後に行か列がずれた"
      } else {
        "コピーした後にブックを開き直した"
      }
      paste_text(
        app,
        now,
        text,
        note="\{why}ので、コピーしたときの文字で貼った（式と書式は写さない）",
      )
      return
    }
    guard status == 200 && range_rows(j) is Some((cells, _)) else {
      app.edit_error = "貼れない。コピーした範囲を読めなかった（\{status}）: " +
        str(field(j, "error")).unwrap_or(body)
      show_errors(app)
      return
    }
    // 読んでいる間に別のシートを開いていたら、貼らない
    guard app.sheet is Some(now) && now.name == sv.name else { return }
    paste_source(app, now, {
      origin: (c.range.r0, c.range.c0),
      rows: cells,
      styles: true,
      shift: true,
    })
  })
}

///|
/// 切り取った範囲 c を、選んだ範囲の左上へ動かす（POST /api/move）。敷き詰めず、元の大きさで動かす（Excel と同じ）。
/// 値、式、書式が動き、ほかのセルから元を指す式も先へ書き換わる。結合などで動かせなければサーバーが断り、何も変わらない。
/// 通ったら、動かした先を選ぶ。元に戻すは返事の undo を送る 1 歩。
fn move_cut(app : App, sv : SheetView, c : Clip) -> Unit {
  let (body, dest) = move_of_cut(
    c,
    sv.name,
    app.range(sv),
    app.client,
    app.version,
  )
  // 切り取りは 1 回だけ貼れる。断られても点線は消す（もう一度切り取ってから貼る）
  app.clip = None
  schedule(app)
  send_step(
    app,
    MoveApi,
    body.to_json(),
    fn(step) {
      app.history.wrote(step)
      guard app.sheet is Some(now) && now.name == sv.name else { return }
      let next : Selection = {
        cursor: (dest.r0, dest.c0),
        anchor: (dest.r0, dest.c0),
        corner: (dest.r1, dest.c1),
        tab_col: None,
      }
      apply_selection(app, now, next, (dest.r0, dest.c0), load=true)
    },
    fn() { () },
  )
}

///|
/// src を今の選択に貼る。note は、通ったら帯に出す知らせ。
fn paste_source(
  app : App,
  sv : SheetView,
  src : PasteSource,
  note? : String,
) -> Unit {
  let rows = src.rows.length()
  let cols = src.rows.fold(init=1, (n, r) => @cmp.maximum(n, r.length()))
  let sel = app.range(sv)
  let area = paste_area(rows, cols, sel)
  let source = rows.to_int64() * cols.to_int64()
  if paste_refusal(area, source, sv.merges) is Some(why) {
    app.edit_error = why
    show_errors(app)
    return
  }
  let writes = paste_writes(
    src,
    area,
    if app.date1904 {
      Date1904
    } else {
      Date1900
    },
    today=app.today,
  ).filter(w => !in_merge_body(sv.merges, w.at))
  let body : @view.SetBody = {
    sheet: sv.name,
    cells: writes,
    client: app.client,
    base: Some(app.version),
    undoes: None,
  }
  send_set(
    app,
    body.to_json(),
    fn(step) { app.history.wrote(step) },
    fn() { () },
    note?,
  )
  let next : Selection = {
    cursor: (area.r0, area.c0),
    anchor: (area.r0, area.c0),
    corner: (area.r1, area.c1),
    tab_col: None,
  }
  apply_selection(app, sv, next, (area.r0, area.c0), load=true)
  schedule(app)
}

///|
/// SSE の event を受けたら、番地のずれる編集ならコピーか切り取りの範囲を捨てる（clip_after_event）。
fn drop_clip_on_event(app : App, event : String) -> Unit {
  guard app.clip is Some(_) else { return }
  app.clip = clip_after_event(app.clip, event)
  if app.clip is None {
    schedule(app)
  }
}

///|
/// Esc で、コピーか切り取りの点線を消す。消したら true。
fn cancel_clip(app : App) -> Bool {
  guard !app.editing && app.clip is Some(_) else { return false }
  app.clip = None
  schedule(app)
  true
}

///|
/// コピーか切り取りをした範囲を点線で囲む。draw_selection の後に呼び、選択の枠の内側に描く
/// （コピーした直後は選んだ範囲と同じ所にあり、外に描くと選択の実線に隠れる）。
fn draw_clip_mark(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  guard app.clip is Some(c) && c.sheet == sv.name else { return }
  let m = c.range
  let pos = scroll_pos()
  let x0 = col_x(sv, m.c0, pos[0])
  let y0 = row_y(sv, m.r0, pos[1])
  let x1 = col_x(sv, m.c1 + 1, pos[0])
  let y1 = row_y(sv, m.r1 + 1, pos[1])
  // 範囲の行か列が全部隠れていれば描かない（幅の無い点線が境に残る）
  guard x1 - x0 > 8.0 && y1 - y0 > 8.0 else { return }
  let (cx, cy) = clip_origin(sv, m.r0, m.c0)
  clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
  stroke_dashed(
    app.ctx,
    x0 + 4.0,
    y0 + 4.0,
    x1 - x0 - 8.0,
    y1 - y0 - 8.0,
    selection_color,
  )
  clip_end(app.ctx)
}
