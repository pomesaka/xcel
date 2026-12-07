///|
/// 全部を選ぶ操作（⌘A と左上の角）。⌘A は、打つ先から値の続く範囲（GET /api/region）を先に選び、
/// もう選んでいるか、打つ先の周りに値が無ければシートの全部を選ぶ（Excel と同じ）。打つ先は動かさない。

///|
/// ⌘A で選ぶ範囲。now は今選んでいる範囲、region は打つ先から値の続く範囲（聞けなければ None）、
/// rows と cols はシートの行と列の数。
fn select_all_range(
  now : Merge,
  region : @core.Range?,
  rows : Int32,
  cols : Int32,
) -> Merge {
  let whole : Merge = { r0: 0, c0: 0, r1: rows - 1, c1: cols - 1, }
  guard region is Some(r) else { return whole }
  let m : Merge = {
    r0: r.start.row,
    c0: r.start.col,
    r1: r.end.row,
    c1: r.end.col,
  }
  // 周りに値の無いセル（範囲が 1 つ）か、もう値の続く範囲かシートの全部を選んでいれば、シートの全部
  if (m.r0 == m.r1 && m.c0 == m.c1) || m == now || now == whole {
    whole
  } else {
    m
  }
}

///|
/// 打つ先 cursor を残して、範囲 m を選ぶ形。cursor が m の外なら m の左上を打つ先にする。
fn selection_of(m : Merge, cursor : @core.CellRef) -> Selection {
  let inside = cursor.row >= m.r0 &&
    cursor.row <= m.r1 &&
    cursor.col >= m.c0 &&
    cursor.col <= m.c1
  {
    cursor: if inside {
      cursor
    } else {
      m.top_left()
    },
    anchor: m.top_left(),
    corner: m.bottom_right(),
    tab_col: None,
  }
}

///|
/// シートの全部を選ぶ（左上の角）。
fn select_sheet(app : App, sv : SheetView) -> Unit {
  let whole = select_all_range(
    app.range(sv),
    None,
    sv.rows.count(),
    sv.cols.count(),
  )
  let next = selection_of(whole, app.sel.cursor)
  apply_selection(app, sv, next, next.cursor, load=true)
}

///|
/// ⌘A。値の続く範囲をサーバーに聞いてから選ぶ。聞いている間に、シートを変えるか選び直していたら選ばない。
fn select_all(app : App) -> Unit {
  guard app.sheet is Some(sv) else { return }
  // 1 回目の返事が届く前の 2 回目は、Excel の 2 回目と同じくシートの全部（届いた 1 回目は選び直したので捨てる）
  if app.select_all_asking {
    app.select_all_asking = false
    select_sheet(app, sv)
    return
  }
  app.select_all_asking = true
  let seq = app.open_seq
  let sel = app.sel
  let url = "/api/region?name=" +
    encode_component(sv.name) +
    "&at=" +
    address(sel.cursor.row, sel.cursor.col)
  fetch_text(url, app.token, fn(status, body) {
    app.select_all_asking = false
    guard app.open_seq == seq &&
      app.sheet is Some(now) &&
      now.name == sv.name &&
      app.sel == sel else {
      return
    }
    let j = @json.parse(body) catch { _ => Json::null() }
    // 聞けなければシートの全部を選ぶ（⌘A の 2 回目と同じ形で、選べないままにしない）
    let region = if status == 200 {
      str(field(j, "range")).bind(a1 => @core.Range::parse(a1))
    } else {
      None
    }
    let m = select_all_range(
      app.range(now),
      region,
      now.rows.count(),
      now.cols.count(),
    )
    let next = selection_of(m, app.sel.cursor)
    apply_selection(app, now, next, next.cursor, load=true)
  })
}
