///|
priv struct CellData {
  mut text : String
  fill : String?
  bold : Bool
}

///|
/// 画面が持つシート。サーバーの /api/sheet の JSON（@view.sheet_grid の形）を写したもの。
priv struct SheetView {
  rows : Axis
  cols : Axis
  freeze_rows : Int32
  freeze_cols : Int32
  /// 行ごとの、列の番号からセル。
  cells : Array[Map[Int32, CellData]]
}

///|
let gutter_w = 46.0

///|
let gutter_h = 22.0

///|
fn field(j : Json, key : String) -> Json? {
  if j is Object(o) {
    o.get(key)
  } else {
    None
  }
}

///|
fn item(j : Json, i : Int32) -> Json? {
  if j is Array(a) {
    a.get(i)
  } else {
    None
  }
}

///|
fn num(j : Json?) -> Double {
  match j {
    Some(Number(n, ..)) => n
    _ => 0.0
  }
}

///|
fn SheetView::from_json(j : Json) -> SheetView {
  let n_rows = num(field(j, "rows")).to_int()
  let n_cols = num(field(j, "cols")).to_int()
  let def_h = num(field(j, "default_row_height"))
  let def_w = match field(j, "default_col_width") {
    Some(Number(w, ..)) => w
    _ => 8.43
  }
  let heights = Array::make(n_rows, row_px(def_h))
  match field(j, "row_heights") {
    Some(Array(list)) =>
      for p in list {
        let r = num(item(p, 0)).to_int()
        if r < n_rows {
          heights[r] = row_px(num(item(p, 1)))
        }
      }
    _ => ()
  }
  let widths = Array::make(n_cols, col_px(def_w))
  match field(j, "col_widths") {
    Some(Array(list)) =>
      for p in list {
        let w = col_px(num(item(p, 2)))
        for c in num(item(p, 0)).to_int()..<=num(item(p, 1)).to_int() {
          if c < n_cols {
            widths[c] = w
          }
        }
      }
    _ => ()
  }
  let cells = Array::makei(n_rows, fn(_) { Map([]) })
  match field(j, "cells") {
    Some(Array(list)) =>
      for c in list {
        guard c is Array(a) && a.length() == 5 else { continue }
        let text = match a[2] {
          String(s) => s
          _ => ""
        }
        let fill = match a[3] {
          String(s) => Some(s)
          _ => None
        }
        let r = num(Some(a[0])).to_int()
        if r < n_rows {
          cells[r].set(num(Some(a[1])).to_int(), {
            text,
            fill,
            bold: num(Some(a[4])) == 1.0,
          })
        }
      }
    _ => ()
  }
  {
    rows: Axis::new(heights),
    cols: Axis::new(widths),
    freeze_rows: num(field(j, "freeze").bind(fn(f) { item(f, 0) })).to_int(),
    freeze_cols: num(field(j, "freeze").bind(fn(f) { item(f, 1) })).to_int(),
    cells,
  }
}

///|
/// 数に見える文字は右に寄せる（Excel と同じ）。表示の文字しか届かないので、見た目から決める仮の判断。
fn looks_numeric(s : String) -> Bool {
  if s == "" {
    return false
  }
  for c in s {
    if !((c >= '0' && c <= '9') ||
      c == '.' ||
      c == ',' ||
      c == '-' ||
      c == '/' ||
      c == '%' ||
      c == ':') {
      return false
    }
  }
  true
}

///|
/// 行 [r0, r1) と列 [c0, c1) を、画面の (ox, oy) を原点にした位置へ描く。
/// ox と oy は、その範囲の軸の 0 の位置が画面のどこに来るか。
fn draw_block(
  ctx : Ctx,
  sv : SheetView,
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
  ox : Double,
  oy : Double,
  clip : (Double, Double, Double, Double),
) -> Unit {
  if r0 >= r1 || c0 >= c1 {
    return
  }
  let (cx, cy, cw, ch) = clip
  clip_begin(ctx, cx, cy, cw, ch)
  fill_rect(ctx, cx, cy, cw, ch, "#ffffff")
  // 塗り
  for r in r0..<r1 {
    let y = oy + sv.rows.start(r)
    let h = sv.rows.size(r)
    for c in c0..<c1 {
      match sv.cells[r].get(c) {
        Some({ fill: Some(f), .. }) =>
          fill_rect(ctx, ox + sv.cols.start(c), y, sv.cols.size(c), h, f)
        _ => ()
      }
    }
  }
  let xs = []
  for c in c0..<=c1 {
    xs.push(ox + sv.cols.start(@cmp.minimum(c, sv.cols.count())))
  }
  let ys = []
  for r in r0..<=r1 {
    ys.push(oy + sv.rows.start(@cmp.minimum(r, sv.rows.count())))
  }
  grid_lines(
    ctx,
    FixedArray::from_array(xs),
    FixedArray::from_array(ys),
    cx,
    cy,
    cx + cw,
    cy + ch,
    "#e1e1e1",
  )
  for r in r0..<r1 {
    let y = oy + sv.rows.start(r)
    let h = sv.rows.size(r)
    for c in c0..<c1 {
      match sv.cells[r].get(c) {
        Some(d) =>
          if d.text != "" {
            cell_text(
              ctx,
              d.text,
              ox + sv.cols.start(c),
              y,
              sv.cols.size(c),
              h,
              d.bold,
              looks_numeric(d.text),
            )
          }
        None => ()
      }
    }
  }
  clip_end(ctx)
}

///|
fn draw(ctx : Ctx, sv : SheetView) -> Unit {
  let t0 = now()
  let size = fit_canvas(ctx)
  let (vw, vh) = (size[0], size[1])
  let pos = scroll_pos()
  let (sx, sy) = (pos[0], pos[1])
  let fw = sv.cols.start(sv.freeze_cols)
  let fh = sv.rows.start(sv.freeze_rows)
  let body_w = vw - gutter_w - fw
  let body_h = vh - gutter_h - fh
  let (r0, r1) = sv.rows.visible(sv.freeze_rows, sy, body_h)
  let (c0, c1) = sv.cols.visible(sv.freeze_cols, sx, body_w)
  // スクロールする部分の原点。固定した部分の直後から、スクロールした分だけ戻す。
  let bx = gutter_w + fw - fw - sx
  let by = gutter_h + fh - fh - sy
  draw_block(
    ctx,
    sv,
    r0,
    r1,
    c0,
    c1,
    bx,
    by,
    (gutter_w + fw, gutter_h + fh, body_w, body_h),
  )
  draw_block(
    ctx,
    sv,
    0,
    sv.freeze_rows,
    c0,
    c1,
    bx,
    gutter_h,
    (gutter_w + fw, gutter_h, body_w, fh),
  )
  draw_block(
    ctx,
    sv,
    r0,
    r1,
    0,
    sv.freeze_cols,
    gutter_w,
    by,
    (gutter_w, gutter_h + fh, fw, body_h),
  )
  draw_block(
    ctx,
    sv,
    0,
    sv.freeze_rows,
    0,
    sv.freeze_cols,
    gutter_w,
    gutter_h,
    (gutter_w, gutter_h, fw, fh),
  )
  // 行と列の見出し
  fill_rect(ctx, 0.0, 0.0, vw, gutter_h, "#f3f3f3")
  fill_rect(ctx, 0.0, 0.0, gutter_w, vh, "#f3f3f3")
  let heads = fn(
    r_from : Int32,
    r_to : Int32,
    oy : Double,
    c_from : Int32,
    c_to : Int32,
    ox : Double,
  ) {
    for c in c_from..<c_to {
      cell_text(
        ctx,
        col_letters(c),
        ox + sv.cols.start(c),
        0.0,
        sv.cols.size(c),
        gutter_h,
        false,
        false,
      )
    }
    for r in r_from..<r_to {
      cell_text(
        ctx,
        (r + 1).to_string(),
        0.0,
        oy + sv.rows.start(r),
        gutter_w,
        sv.rows.size(r),
        false,
        true,
      )
    }
  }
  clip_begin(ctx, gutter_w + fw, 0.0, body_w, gutter_h)
  heads(0, 0, 0.0, c0, c1, bx)
  clip_end(ctx)
  clip_begin(ctx, 0.0, gutter_h + fh, gutter_w, body_h)
  heads(r0, r1, by, 0, 0, 0.0)
  clip_end(ctx)
  heads(0, sv.freeze_rows, gutter_h, 0, sv.freeze_cols, gutter_w)
  // 固定の境目
  grid_lines(
    ctx,
    FixedArray::from_array([gutter_w + fw]),
    FixedArray::from_array([gutter_h + fh]),
    0.0,
    0.0,
    vw,
    vh,
    "#9e9e9e",
  )
  report("draw", now() - t0)
}

///|
fn main {
  let token = hash_token()
  let t0 = now()
  fetch_text("/api/sheet", token, fn(status, body) {
    let t1 = now()
    if status != 200 {
      show_error("シートを読めない（\{status}）: " + body)
      return
    }
    let j = @json.parse(body) catch {
      e => {
        show_error("JSON を読めない: \{e}")
        return
      }
    }
    let t2 = now()
    let sv = SheetView::from_json(j)
    let t3 = now()
    report("fetch_ms", t1 - t0)
    report("parse_ms", t2 - t1)
    report("build_ms", t3 - t2)
    report("json_bytes", body.length().to_double())
    set_spacer(gutter_w + sv.cols.total(), gutter_h + sv.rows.total())
    let ctx = canvas_ctx()
    let mut pending = false
    let schedule = fn() {
      if !pending {
        pending = true
        request_frame(fn() {
          pending = false
          draw(ctx, sv)
        })
      }
    }
    on_scroll_and_resize(schedule)
    listen_events("/api/events?k=" + token, fn(data) {
      let j = @json.parse(data) catch { _ => return }
      let r = num(field(j, "row")).to_int()
      let c = num(field(j, "col")).to_int()
      let text = match field(j, "text") {
        Some(String(s)) => s
        _ => ""
      }
      if r < sv.cells.length() {
        match sv.cells[r].get(c) {
          Some(d) => d.text = text
          None => sv.cells[r].set(c, { text, fill: None, bold: false, })
        }
        schedule()
      }
    })
    draw(ctx, sv)
    report("first_paint_ms", now() - t0)
  })
}
