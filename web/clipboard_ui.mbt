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
  match paste_kind(clip, app.path, app.clip) {
    Refuse(why) => {
      app.edit_error = why
      show_errors(app)
    }
    FromBook(c) => paste_from_book(app, sv, c)
    FromText => {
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
          None,
        )
      }
    }
  }
  true
}

///|
/// 同じブックの範囲 c を読み直して貼る。切り取りは、この画面で切り取った範囲（app.clip と同じ番号）のときだけ、元を空にする。
fn paste_from_book(app : App, sv : SheetView, c : Clip) -> Unit {
  let url = "/api/range?name=" +
    encode_component(c.sheet) +
    "&range=" +
    merge_a1(c.range)
  fetch_text(url, app.token, fn(status, body) {
    let j = @json.parse(body) catch { _ => Json::null() }
    guard status == 200 && range_rows(j) is Some((cells, _)) else {
      app.edit_error = "貼れない。コピーした範囲を読めなかった（\{status}）: " +
        str(field(j, "error")).unwrap_or(body)
      show_errors(app)
      return
    }
    // 読んでいる間に別のシートを開いていたら、貼らない
    guard app.sheet is Some(now) && now.name == sv.name else { return }
    let cut = if c.cut { Some(c) } else { None }
    paste_source(
      app,
      now,
      {
        origin: (c.range.r0, c.range.c0),
        rows: cells,
        styles: true,
        shift: cut is None,
      },
      cut,
    )
  })
}

///|
/// src を今の選択に貼る。cut があれば、貼った後に元の範囲を空にする。
/// 切り取りは敷き詰めず、選んだ範囲の左上から元の大きさで貼る（Excel と同じ）。
fn paste_source(
  app : App,
  sv : SheetView,
  src : PasteSource,
  cut : Clip?,
) -> Unit {
  let rows = src.rows.length()
  let cols = src.rows.fold(init=1, (n, r) => @cmp.maximum(n, r.length()))
  let sel = app.range(sv)
  let area = if cut is Some(_) {
    paste_area(rows, cols, { ..sel, r1: sel.r0, c1: sel.c0, })
  } else {
    paste_area(rows, cols, sel)
  }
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
  ).filter(w => !in_merge_body(sv.merges, w.at))
  let body : @view.SetBody = {
    sheet: sv.name,
    cells: writes,
    client: app.client,
    base: Some(app.version),
  }
  send_set(
    app,
    body.to_json(),
    fn(step) {
      match cut {
        Some(c) => clear_cut(app, src, c, area, sv.name, step)
        None => app.history.wrote(step)
      }
    },
    fn() { () },
  )
  if cut is Some(_) {
    app.clip = None
  }
  let next : Selection = {
    cursor: (area.r0, area.c0),
    anchor: (area.r0, area.c0),
    corner: (area.r1, area.c1),
  }
  apply_selection(app, sv, next, (area.r0, area.c0), load=true)
  schedule(app)
}

///|
/// 切り取りの貼り付けが通った後に、元の範囲を空にする。貼る先で書けたセルの元だけを空にし（cut_clears）、
/// 同じシートなら 2 つの書き込みを元に戻すの 1 歩にまとめる（貼り付けが断られたら、この関数は呼ばれず元は残る）。
fn clear_cut(
  app : App,
  src : PasteSource,
  c : Clip,
  area : Merge,
  sheet : String,
  pasted : Step,
) -> Unit {
  let written = match pasted {
    Write(written~, ..) => written.map(w => w.at)
    Format(..) => []
  }
  let same_sheet = c.sheet == sheet
  let (clears, kept) = cut_clears(src, c.range, area, same_sheet, written)
  let note = if kept > 0 {
    "貼れなかった \{kept} セルの元は、切り取った所に残した"
  } else {
    ""
  }
  if clears.is_empty() {
    app.history.wrote(pasted)
    if note != "" {
      app.edit_error = note
      show_errors(app)
    }
    return
  }
  let body : @view.SetBody = {
    sheet: c.sheet,
    cells: clears,
    client: app.client,
    base: None,
  }
  send_set(
    app,
    body.to_json(),
    fn(cleared) {
      match (pasted, cleared) {
        (Write(written=a, ..), Write(written=b, ..)) if same_sheet =>
          app.history.wrote(Write(sheet~, written=a + b))
        _ => {
          app.history.wrote(pasted)
          app.history.wrote(cleared)
        }
      }
    },
    fn() { app.history.wrote(pasted) },
    note~,
  )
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
