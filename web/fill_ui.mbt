///|
/// フィルのハンドルのドラッグ。何を書くかは fill.mbt が決める。

///|
/// ハンドルを掴んでいる間。src は掴んだときの選んだ範囲、target は今のポインタで引いた先（元の中なら None）。
priv struct Filling {
  sheet : String
  src : Merge
  mut target : (FillDir, Merge)?
}

///|
/// ハンドルの一辺（CSS ピクセル）。押せる所は、描く四角より少し広くとる。
let fill_handle_size : Double = 6.0

///|
let fill_handle_hit : Double = 5.0

///|
/// 範囲 m の右下の角の位置（格子の左上からの CSS ピクセル）。
fn fill_handle_at(sv : SheetView, m : Merge) -> (Double, Double) {
  let pos = scroll_pos()
  (col_x(sv, m.c1 + 1, pos[0]), row_y(sv, m.r1 + 1, pos[1]))
}

///|
/// ハンドルを出す位置。編集中と、角が見えない所（固定した行か列の下、見出しの上）にあるときは None。
/// 描くのも押せるのもこの位置だけにする（隠れたハンドルを押せると、固定した側のセルを選べなくなる）。
fn visible_handle(app : App, sv : SheetView) -> (Double, Double)? {
  if app.editing {
    return None
  }
  let m = app.range(sv)
  let (hx, hy) = fill_handle_at(sv, m)
  let (ox, oy) = clip_origin(sv, m.r1, m.c1)
  if handle_shown(hx, hy, ox, oy) {
    Some((hx, hy))
  } else {
    None
  }
}

///|
/// 角 (hx, hy) が、そのセルの描ける所の左上 (ox, oy) より右下にあるか。
fn handle_shown(hx : Double, hy : Double, ox : Double, oy : Double) -> Bool {
  hx > ox && hy > oy
}

///|
/// (x, y) がハンドルの上か。
fn on_fill_handle(app : App, sv : SheetView, x : Double, y : Double) -> Bool {
  guard visible_handle(app, sv) is Some((hx, hy)) else { return false }
  (x - hx).abs() <= fill_handle_hit && (y - hy).abs() <= fill_handle_hit
}

///|
/// 選んだ範囲の右下にハンドルを描く。draw_selection の中で、選択の枠の後に呼ぶ（切り抜きの中）。
fn draw_fill_handle(app : App, sv : SheetView) -> Unit {
  guard visible_handle(app, sv) is Some((hx, hy)) else { return }
  let s = fill_handle_size
  // 白い縁で、枠の線と区別する
  fill_rect(
    app.ctx,
    hx - s / 2.0 - 1.0,
    hy - s / 2.0 - 1.0,
    s + 2.0,
    s + 2.0,
    "#fff",
  )
  fill_rect(app.ctx, hx - s / 2.0, hy - s / 2.0, s, s, selection_color)
}

///|
/// 引いている先を破線で囲む。draw の最後に呼ぶ。
fn draw_fill_mark(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  guard app.filling is Some({ target: Some((_, t)), src, sheet, }) &&
    sheet == sv.name else {
    return
  }
  // 元と引いた先を合わせた範囲を囲む（Excel と同じ）
  let m = src.union(t)
  let pos = scroll_pos()
  let x0 = col_x(sv, m.c0, pos[0])
  let y0 = row_y(sv, m.r0, pos[1])
  let x1 = col_x(sv, m.c1 + 1, pos[0])
  let y1 = row_y(sv, m.r1 + 1, pos[1])
  let (cx, cy) = clip_origin(sv, m.r0, m.c0)
  clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
  stroke_dashed(
    app.ctx,
    x0 + 1.0,
    y0 + 1.0,
    x1 - x0 - 2.0,
    y1 - y0 - 2.0,
    "#555",
  )
  clip_end(app.ctx)
}

///|
/// ハンドルを掴む。
fn start_fill(app : App, sv : SheetView) -> Unit {
  app.filling = Some({ sheet: sv.name, src: app.range(sv), target: None, })
  set_grid_cursor("crosshair")
}

///|
/// 引いている途中の Esc。掴むのをやめ、何も書かない。掴んでいなければ偽。
fn cancel_fill(app : App) -> Bool {
  guard app.filling is Some(_) else { return false }
  app.filling = None
  set_grid_cursor("")
  schedule(app)
  true
}

///|
/// 掴んだまま (r, c) のセルへ動かした。
/// FIXME: 格子の端の外へ引いてもスクロールしないので、見えている所より先へは引けない（Excel はスクロールする）
fn drag_fill(app : App, f : Filling, r : Int32, c : Int32) -> Unit {
  f.target = fill_target(f.src, r, c)
  schedule(app)
}

///|
/// ハンドルを離した。引いた先があれば、元の範囲を読み直して伸ばし、1 回の書き込みで送る。
fn finish_fill(app : App, f : Filling) -> Unit {
  app.filling = None
  set_grid_cursor("")
  schedule(app)
  guard f.target is Some((dir, target)) &&
    app.sheet is Some(sv) &&
    sv.name == f.sheet else {
    return
  }
  if fill_refusal(sv.merges, f.src, target) is Some(why) {
    app.edit_error = why
    show_errors(app)
    return
  }
  let url = "/api/range?name=" +
    encode_component(f.sheet) +
    "&range=" +
    merge_a1(f.src)
  fetch_text(url, app.token, fn(status, body) {
    let j = @json.parse(body) catch { _ => Json::null() }
    guard status == 200 && fill_cells(j) is Some(cells) else {
      app.edit_error = "フィルできない。元の範囲を読めなかった（\{status}）: " +
        str(field(j, "error")).unwrap_or(body)
      show_errors(app)
      return
    }
    // 読んでいる間に別のシートを開いていたら書かない
    guard app.sheet is Some(now) && now.name == f.sheet else { return }
    let writes = match fill_writes(cells, f.src, dir, target) {
      Ok(w) => w
      Err(why) => {
        app.edit_error = why
        show_errors(app)
        return
      }
    }
    let body : @view.SetBody = {
      sheet: f.sheet,
      cells: writes,
      client: app.client,
      base: Some(app.version),
    }
    send_set(
      app,
      body.to_json(),
      fn(step) {
        app.history.wrote(step)
        // 書けたら、元と引いた先を合わせた範囲を選ぶ。打つ先は元の左上のまま。書けなければ選択を変えない
        guard app.sheet is Some(sv) && sv.name == f.sheet else { return }
        let all = f.src.union(target)
        let next : Selection = {
          cursor: (f.src.r0, f.src.c0),
          anchor: (all.r0, all.c0),
          corner: (all.r1, all.c1),
          tab_col: None,
        }
        apply_selection(app, sv, next, (all.r1, all.c1), load=true)
      },
      fn() { () },
    )
  })
}

///|
/// フィルを断る理由。元か引いた先に結合が掛かる、書くセルが多すぎる。
/// FIXME: Excel は大きさの揃った結合なら引けるらしい（Microsoft の文書では確かめていない）。今は結合があれば断る
fn fill_refusal(merges : Array[Merge], src : Merge, target : Merge) -> String? {
  let all = src.union(target)
  if merges.iter().any(m => m.meets(all)) {
    return Some(
      "フィルできない。結合したセルを含む範囲は、まだ引けない",
    )
  }
  if target.count() > @view.cell_write_limit.to_int64() {
    return Some(
      "フィルできない。\{group_digits(@view.cell_write_limit)} セルを超える。引く範囲を狭める",
    )
  }
  None
}

///|
/// GET /api/range の返事を、伸ばす元のセルに読む。読めなければ None。
fn fill_cells(j : Json) -> Array[Array[FillCell]]? {
  guard field(j, "rows") is Some(Array(rows)) else { return None }
  let out : Array[Array[FillCell]] = []
  for row in rows {
    guard row is Array(list) else { return None }
    let line : Array[FillCell] = []
    for cell in list {
      guard @view.entry_of_json(entry_fields(cell)) is Ok(entry) else {
        return None
      }
      line.push({
        entry,
        style: num(field(cell, "style")).to_int(),
        date: field(cell, "date") is Some(True),
      })
    }
    out.push(line)
  }
  Some(out)
}

///|
/// セル (r, c) に値があるか。そのセルの塊を読み込んでいなければ None。
fn SheetView::loaded_value(self : SheetView, r : Int32, c : Int32) -> Bool? {
  let key = chunk_key(r / self.chunk_rows, c / self.chunk_cols)
  guard self.chunks.get(key) is Some(true) else { return None }
  match self.cells.get(r).bind(row => row.get(c)) {
    Some(cell) => Some(cell.text != "")
    None => Some(false)
  }
}

///|
/// ハンドルをダブルクリックした。隣の列の値の続く所まで、下へ引いたのと同じに書く（autofill_plan）。
fn autofill(app : App, sv : SheetView) -> Unit {
  let src = app.range(sv)
  let fill_to = fn(end : Int32) {
    if end > src.r1 {
      finish_fill(app, {
        sheet: sv.name,
        src,
        target: Some((Down, { ..src, r0: src.r1 + 1, r1: end, })),
      })
    }
  }
  match autofill_plan(src, sv.cols.count(), (r, c) => sv.loaded_value(r, c)) {
    Nothing => ()
    NotLoaded => {
      app.edit_error = "フィルできない。隣の列のセルをまだ読み込んでいない"
      show_errors(app)
    }
    OneRow => fill_to(src.r1 + 1)
    ToEdgeOf(c) => {
      let url = "/api/edge?name=" +
        encode_component(sv.name) +
        "&at=" +
        address(src.r1 + 1, c) +
        "&dir=" +
        @view.EdgeDir::Down.name()
      let sel = app.sel
      let seq = app.open_seq
      fetch_text(url, app.token, fn(status, body) {
        // 聞いている間に選び直すか別のシートを開いたら書かない
        guard app.open_seq == seq && app.sel == sel else { return }
        let j = @json.parse(body) catch { _ => Json::null() }
        guard status == 200 &&
          str(field(j, "at")) is Some(a1) &&
          @core.CellRef::parse(a1) is Some(to) else {
          app.edit_error = "フィルできない。隣の列の値の端を読めなかった（\{status}）: " +
            str(field(j, "error")).unwrap_or(body)
          show_errors(app)
          return
        }
        fill_to(to.row)
      })
    }
  }
}
