///|
/// xlsx のメモ（Cell::note）の印と札。印はセルの右上の三角（Excel と同じ）、札はセルの右に出す。
/// 札の中身は、打つ先のセルなら load_input が取った /api/cell の note、ポインタを載せたセルなら hover_note が取る。
/// 読むだけで、xcel からは直せない。

///|
/// メモとそのセル。
priv struct NoteAt {
  at : (Int32, Int32)
  /// @view.note_json の形
  note : Json
}

///|
/// 札に出すメモ。ポインタを載せたセルのメモが届いていればそれ、無ければ打つ先のセルのメモ。
fn note_to_show(sel : NoteAt?, hover : ((Int32, Int32), Json?)?) -> NoteAt? {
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
/// シートを開き直すか、行と列が動いて番地がずれたら、札のメモを捨てる（打つ先のメモは load_input が取り直す）。
fn forget_notes(app : App) -> Unit {
  app.note_sel = None
  app.note_hover = None
}

///|
/// セル (r, c) のメモを持つセル。結合の中は、どこでも左上のセル（メモも印も左上にだけ付く）。
fn merge_origin(ms : Array[Merge], r : Int32, c : Int32) -> (Int32, Int32) {
  match merge_at(ms, r, c) {
    Some(m) => (m.r0, m.c0)
    None => (r, c)
  }
}

///|
/// ポインタを (x, y) に載せた。メモのあるセルなら中身を取って札に出し、外れたら打つ先のセルの札に戻す。
fn hover_note(app : App, sv : SheetView, x : Double, y : Double) -> Unit {
  let pos = scroll_pos()
  let at = match
    (
      hit_index(sv.rows, sv.freeze_rows, gutter_h, pos[1], y),
      hit_index(sv.cols, sv.freeze_cols, gutter_w, pos[0], x),
    ) {
    (Some(r), Some(c)) if x >= gutter_w && y >= gutter_h => {
      let (r, c) = merge_origin(sv.merges, r, c)
      match sv.cell(r, c) {
        Some(d) if (d.flags & @view.FLAG_NOTE) != 0 => Some((r, c))
        _ => None
      }
    }
    _ => None
  }
  match (at, app.note_hover) {
    (None, None) => ()
    (None, Some(_)) => {
      app.note_hover = None
      schedule(app)
    }
    (Some(a), Some((b, _))) if a == b => ()
    (Some(a), _) => {
      app.note_hover = Some((a, None))
      let url = "/api/cell?name=" +
        encode_component(sv.name) +
        "&at=" +
        address(a.0, a.1)
      fetch_text(url, app.token, fn(status, body) {
        // 取っている間に別のセルへ移っていたら出さない
        guard app.note_hover is Some((now, None)) &&
          now == a &&
          app.sheet is Some(cur) &&
          cur.name == sv.name else {
          return
        }
        let j = @json.parse(body) catch { _ => Json::null() }
        guard status == 200 && field(j, "note") is Some(n) else { return }
        app.note_hover = Some((a, Some(n)))
        schedule(app)
      })
    }
  }
}

///|
/// 札を描き直す（draw の終わりに呼ぶ）。出すメモが無いか、セルが見えなければ隠す。中身は前と同じなら DOM に書かず、
/// 置く位置は描くたびに決め直す（コメントのパネルの開け閉め、帯の折り返し、窓の大きさでも変わるため）。
fn render_note(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let (key, at) = match note_to_show(app.note_sel, app.note_hover) {
    None => ("", "")
    Some(n) =>
      match cell_in_view(sv, n.at.0, n.at.1, vw, vh) {
        None => ("", "")
        Some((x, y, w, h)) =>
          (
            (
              {
                "at": Json::array([
                  Json::number(n.at.0.to_double()),
                  Json::number(n.at.1.to_double()),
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
  if key != app.note_drawn {
    app.note_drawn = key
    show_note_card(key)
  }
  if at != "" {
    place_note_card(at)
  }
}
