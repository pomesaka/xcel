///|
/// xlsx のメモ（Cell::note）の印と札。印はセルの右上の三角（Excel と同じ）、札はセルの右に出す。
/// 札の中身は、打つ先のセルなら load_input が取った /api/cell の note、ポインタを載せたセルなら hover_note が取る。
/// 読むだけで、xcel からは直せない。

///|
/// メモとそのセル。
priv struct NoteAt {
  at : @core.CellRef
  /// @view.note_json の形
  note : Json
}

///|
/// 札に出すメモ。ポインタを載せたセルのメモが届いていればそれ、無ければ打つ先のセルのメモ。
fn note_to_show(sel : NoteAt?, hover : (@core.CellRef, Json?)?) -> NoteAt? {
  match hover {
    Some((at, Some(note))) => Some({ at, note, })
    _ => sel
  }
}

///|
/// 見えている塊のセルのうち、メモのあるセル（FLAG_NOTE）の右上に三角を描く。
fn draw_note_corners(
  app : App,
  sv : SheetView,
  vw : Double,
  vh : Double,
) -> Unit {
  let color = grid_theme_color("--destructive")
  for r, row in sv.cells {
    for c, d in row {
      guard (d.flags & @view.FLAG_NOTE) != 0 else { continue }
      guard cell_in_view(sv, r, c, vw, vh) is Some((x, y, w, _)) else {
        continue
      }
      let (cx, cy) = clip_origin(sv, r, c)
      clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
      fill_corner(app.ctx, x + w, y, 6.0, color)
      clip_end(app.ctx)
    }
  }
}

///|
/// セル (r, c) が格子に見えていれば、その (x, y, w, h)。隠れた行か列、スクロールで見える範囲の外、固定した行か列の
/// 裏に入ったセルは None。
fn cell_in_view(
  sv : SheetView,
  r : Int32,
  c : Int32,
  vw : Double,
  vh : Double,
) -> (Double, Double, Double, Double)? {
  let (x, y, w, h) = cell_rect(sv, r, c)
  let (cx, cy) = clip_origin(sv, r, c)
  if w <= 0.0 || h <= 0.0 || x >= vw || y >= vh || x + w <= cx || y + h <= cy {
    None
  } else {
    Some((x, y, w, h))
  }
}

///|
/// ポインタの (x, y) の下のセル。結合なら左上のセル。見出しの上と、格子の外は None。
fn pointed_cell(sv : SheetView, x : Double, y : Double) -> @core.CellRef? {
  guard x >= gutter_w && y >= gutter_h else { return None }
  let pos = scroll_pos()
  match
    (
      hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], y),
      hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], x),
    ) {
    (Some(r), Some(c)) => Some(merge_origin(sv.merges, { row: r, col: c, }))
    _ => None
  }
}

///|
/// シートを開き直すか、行と列が動いて番地がずれたら、札のメモとポインタの下のセルを捨てる（打つ先のメモは load_input が
/// 取り直す。リンクの札もポインタが次に動くまで出さない）。
fn forget_notes(app : App) -> Unit {
  if app.cell.info() is Some(i) {
    i.note = None
  }
  app.note.hover = None
  app.link.hover = None
  // ⌘ を押したまま替えると、前のシートのリンクに載せた指のカーソルが残るので戻す（次に動かすと決め直す）
  set_grid_cursor("")
}

///|
/// ポインタをセル at（結合なら左上。格子の外なら None）に載せた。メモのあるセルなら中身を取って札に出し、外れたら
/// 打つ先のセルの札に戻す。
fn hover_note(app : App, sv : SheetView, at : @core.CellRef?) -> Unit {
  let at = at.filter(p => {
    sv.cell(p.row, p.col) is Some(d) && (d.flags & @view.FLAG_NOTE) != 0
  })
  match (at, app.note.hover) {
    (None, None) => ()
    (None, Some(_)) => {
      app.note.hover = None
      schedule(app)
    }
    (Some(a), Some((b, _))) if a == b => ()
    (Some(a), _) => {
      app.note.hover = Some((a, None))
      let query = [("name", sv.name), ("at", a.to_a1())]
      let mark = app.mark_open(sv)
      fetch_text(@view.Route::Cell, query, app.token, fn(status, body) {
        // 取っている間に別のセルへ移っていたら出さない
        guard app.note.hover is Some((now, None)) &&
          now == a &&
          app.still_open(mark) is Some(_) else {
          return
        }
        let j = @json.parse(body) catch { _ => Json::null() }
        guard status == 200 && field(j, "note") is Some(n) else { return }
        app.note.hover = Some((a, Some(n)))
        schedule(app)
      })
    }
  }
}

///|
/// 札を描き直す（draw の終わりに呼ぶ）。出すメモが無いか、セルが見えなければ隠す。中身は前と同じなら DOM に書かず、
/// 置く位置は描くたびに決め直す（コメントのパネルの開け閉め、帯の折り返し、窓の大きさでも変わるため）。
fn render_note(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let (key, at) = match note_to_show(app.cell.note(), app.note.hover) {
    None => ("", "")
    Some(n) =>
      match cell_in_view(sv, n.at.row, n.at.col, vw, vh) {
        None => ("", "")
        Some((x, y, w, h)) =>
          (
            (
              {
                "at": Json::array([
                  Json::number(n.at.row.to_double()),
                  Json::number(n.at.col.to_double()),
                ]),
                "note": n.note,
              } : Json).stringify(),
            (
              {
                "x": Json::number(x),
                "y": Json::number(y),
                "w": Json::number(w),
                "h": Json::number(h),
                // 札の上の端は列の見出しの下で止める（半分隠れたセルの札が見出しに重ならない）
                "top": Json::number(gutter_h),
              } : Json).stringify(),
          )
      }
  }
  if key != app.note.drawn {
    app.note.drawn = key
    show_note_card(key)
  }
  if at != "" {
    place_note_card(at)
  }
}

///|
/// セルの右に出すメモの札。打つ先のセルのメモと、ポインタを載せたセルのメモのどちらかを描く（render_note）。
priv struct NoteCard {
  /// ポインタを載せているメモのあるセル。中身は届くまで None
  mut hover : (@core.CellRef, Json?)?
  /// 前に描いた札（中身と位置の文字。打つ先とポインタのどちらの札も）。同じなら DOM に書かない
  mut drawn : String
}
