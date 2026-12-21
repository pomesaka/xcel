///|
/// オートフィルターの ▼ とメニュー。▼ は範囲の見出しの行のセルの右下に描き、押すとその列の値を /api/range で取ってメニューを開く。
/// OK で 1 列を直したフィルター全体を POST /api/autofilter に base 付きで送り、返事の before を元に戻すの 1 歩にする。

///|
/// 開いているメニュー。開いたときの一覧を持ち、OK の印と順に突き合わせる。
priv struct FilterMenu {
  sheet : String
  filter : @core.AutoFilter
  /// 範囲の左の列から 0 で数えた位置
  col : Int32
  choices : Array[FilterChoice]
  blank : FilterChoice?
}

///|
/// ▼ を描く列。見出しの行と列が隠れていないものだけ。(列の位置 i, セルの番号の列)。
fn filter_heads(sv : SheetView) -> Array[(Int32, Int32)] {
  guard sv.filter is Some(f) else { return [] }
  let range = f.range()
  let r = range.start.row
  guard r < sv.rows.count() && sv.rows.size(r) > 0.0 else { return [] }
  let out = []
  for c in range.start.col..<=@cmp.minimum(range.end.col, sv.cols.count() - 1) {
    if sv.cols.size(c) > 0.0 {
      out.push((c - range.start.col, c))
    }
  }
  out
}

///|
/// 見出しのセルの ▼ を描く。draw_selection の後に呼ぶ（枠に覆われないように）。
fn draw_filter_buttons(
  app : App,
  sv : SheetView,
  vw : Double,
  vh : Double,
) -> Unit {
  guard sv.filter is Some(f) else { return }
  let r = f.range().start.row
  for p in filter_heads(sv) {
    let (x, y, w, h) = cell_rect(sv, r, p.1)
    let (bx, by, bw, bh) = filter_button_rect(x, y, w, h)
    guard bw >= 6.0 else { continue }
    let (cx, cy) = clip_origin(sv, r, p.1)
    clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
    let (bg, fg) = match f.button(p.0) {
      Plain => ("#ffffff", "#555555")
      Filtered => ("#dfe8f7", "#1f4e9c")
      Disabled => ("#f3f3f3", "#b5b5b5")
    }
    fill_rect(app.ctx, bx, by, bw, bh, bg)
    stroke_rect(app.ctx, bx + 0.5, by + 0.5, bw - 1.0, bh - 1.0, "#b0b0b0", 1.0)
    // 条件のある列は漏斗の代わりに塗った ▼、無い列は細い ▼（Excel は漏斗の印）
    draw_text(
      app.ctx,
      "▼",
      bx + bw / 2.0,
      by + bh - bh * 0.3,
      2,
      "\{(bh * 0.55).to_int()}px sans-serif",
      fg,
      false,
      false,
      0.0,
      0.0,
      0.0,
      0.0,
    )
    clip_end(app.ctx)
  }
}

///|
/// 格子の座標 (x, y) が ▼ の上なら、その列の位置 i。
fn filter_button_at(sv : SheetView, x : Double, y : Double) -> Int32? {
  guard sv.filter is Some(f) else { return None }
  let r = f.range().start.row
  for p in filter_heads(sv) {
    let (cx, cy, w, h) = cell_rect(sv, r, p.1)
    let (bx, by, bw, bh) = filter_button_rect(cx, cy, w, h)
    if bw >= 6.0 && x >= bx && x < bx + bw && y >= by && y < by + bh {
      return Some(p.0)
    }
  }
  None
}

///|
/// ▼ を押した。列の値を取り、メニューを開く。解釈しない条件のあるフィルターは断る文だけを出す。
fn press_filter_button(app : App, sv : SheetView, i : Int32) -> Unit {
  match sv.filter {
    Some(Locked(..)) =>
      app.notify(n => {
        n.refused(
          "このフィルターは xcel が解釈しない条件（上位 10、日付のまとまり、色など）を持つので、画面から直せない。Excel で直す",
        )
      })
    Some(Editable(f)) => {
      let col = f.range.start.col + i
      let letters = @core.col_to_letters(col)
      let first = f.range.start.row + 1
      let current = f.columns
        .iter()
        .find_first(c => c.col == i)
        .map(c => c.criterion)
      app.filter_presses += 1
      let press = app.filter_presses
      open_popup(app, FilterLoading(press))
      let open = fn(texts : Array[String]) {
        let (choices, blank) = filter_choices(texts, current)
        guard app.popup.filter_arrived(press, {
            sheet: sv.name,
            filter: f,
            col: i,
            choices,
            blank,
          })
          is Some(next) else {
          return
        }
        app.popup = next
        let (x, y, w, h) = cell_rect(sv, f.range.start.row, col)
        let (bx, _, _, _) = filter_button_rect(x, y, w, h)
        open_filter_menu(
          bx,
          y + h,
          filter_menu_json(letters + " 列", current, choices, blank).stringify(),
        )
      }
      // 見出しだけの範囲は、値の一覧が空のメニューを開く
      guard first <= f.range.end.row else { return open([]) }
      let query = [
        ("name", sv.name),
        (
          "range",
          letters +
          (first + 1).to_string() +
          ":" +
          letters +
          (f.range.end.row + 1).to_string(),
        ),
      ]
      let mark = app.mark_open(sv)
      fetch_text(@view.Route::Range, query, app.token, fn(status, body) {
        let j = @json.parse(body) catch { _ => Json::null() }
        match (status, range_rows(j)) {
          (200, Some((_, texts))) =>
            // 取っている間にほかのシートを開いていたら開かない
            if app.still_open(mark) is Some(_) {
              open(texts.map(row => row.get(0).unwrap_or("")))
            } else {
              app.popup = app.popup.filter_failed(press)
            }
          _ => {
            app.popup = app.popup.filter_failed(press)
            app.notify(n => {
              n.refused(
                "列の値を読めなかった（\{status}）: " +
                @view.error_of_reply(j).unwrap_or(body),
              )
            })
          }
        }
      })
    }
    None => ()
  }
}

///|
/// メニューの操作（setup_filter_menu の on_event）。
fn on_filter_event(app : App, kind : String, arg : String) -> Unit {
  guard app.popup is FilterMenu(m) else {
    close_filter_menu()
    return
  }
  let criterion = match kind {
    "ok" => {
      let form = @json.parse(arg) catch { _ => Json::null() }
      criterion_of_form(form, m.choices, m.blank)
    }
    "clear" => Ok(None)
    "sort" => {
      // 見出しの次の行から範囲の最後までを、この列で並べる（Excel の ▼ の並べ替えと同じ）
      close_popup(app)
      send_sort(
        app,
        m.sheet,
        m.filter.range,
        m.filter.range.start.col + m.col,
        arg == "desc",
        true,
      )
      return
    }
    _ => {
      close_popup(app)
      return
    }
  }
  match criterion {
    Err(why) => filter_menu_error(why)
    Ok(cr) => {
      // 開いている間にほかで条件が変わっていたら送らない（開いたときのフィルターで上書きしてしまう）
      guard app.sheet is Some(sv) &&
        sv.name == m.sheet &&
        sv.filter == Some(Editable(m.filter)) else {
        filter_menu_error(
          "開いている間にフィルターがほかで変わった。キャンセルして ▼ から開き直す",
        )
        return
      }
      let body : @view.AutoFilterBody = {
        sheet: m.sheet,
        filter: Some(with_column(m.filter, m.col, cr)),
        rows: None,
        // 開いたときのフィルターを送り、送るまでにサーバーで変わっていたら 409 で断らせる
        expect: Some(Some(m.filter)),
        base: Some(app.version),
      }
      close_popup(app)
      send_step(
        app,
        FilterApi,
        body.to_json(),
        fn(step) { app.history.wrote(step) },
        // 断られたら（ほかで条件が変わった 409 など）、今のフィルターを読み直して ▼ を描き直す。帯には理由が出る
        fn() { reload_layout(app, m.sheet) },
      )
    }
  }
}

///|
/// range の行を col（シートの列）の値で並べ替える。header なら range の 1 行目を並べない。元に戻すの 1 歩になる。
fn send_sort(
  app : App,
  sheet : String,
  range : @core.Range,
  col : Int32,
  descending : Bool,
  header : Bool,
) -> Unit {
  let body : @view.SortBody = {
    sheet,
    range,
    how: Keys(keys=[{ col, descending, }], header~, case_sensitive=false),
    restore: [],
    base: Some(app.version),
    undoes: None,
  }
  send_step(
    app,
    SortApi,
    body.to_json(),
    fn(step) { app.history.wrote(step) },
    fn() { () },
  )
}

///|
/// 帯の「フィルター」と ⌘⇧L。フィルターが無ければ付け、あれば外す。返事の before を元に戻すの 1 歩にする。
/// 付いた後の ▼ と行の隠れは、届いた event: autofilter で形を取り直して描く（on_layout_and_values）。
fn toggle_filter(app : App) -> Unit {
  guard app.sheet is Some(sv) else { return }
  if app.is_editing() {
    app.notify(n => {
      n.refused(
        "打っている途中はフィルターを切り替えない。Enter で確定してから押す",
      )
    })
    return
  }
  let send = fn(body : @view.AutoFilterBody, done : String) {
    send_step(
      app,
      FilterApi,
      body.to_json(),
      fn(step) {
        app.history.wrote(step)
        announce(done, false)
      },
      // 断られたら（ほかで付いたか変わった 409 など）、今のフィルターを読み直す。帯には理由が出る
      fn() { reload_layout(app, sv.name) },
    )
  }
  let add = fn(range : @core.Range) {
    send(
      filter_add_body(sv.name, range, app.version),
      "\{sv.name}!\{range.to_a1()} にフィルターを付けた",
    )
  }
  let m = app.range(sv)
  match
    filter_toggle(
      sv.filter,
      core_range(m),
      single=single_target(sv.merges, m),
      whole=whole_lines(m, Rows, sv.cols.count()) is Some(_) ||
        whole_lines(m, Cols, sv.rows.count()) is Some(_),
      app.sel.cursor,
    ) {
    Remove =>
      match sv.filter {
        Some(f) =>
          send(
            filter_remove_body(sv.name, f, app.version),
            "フィルターを外した",
          )
        None => ()
      }
    Add(range) => add(range)
    AskRegion(r, c, within~) => {
      let mark = app.mark_open(sv)
      let query = [
        ("name", sv.name),
        ("at", @core.CellRef::{ row: r, col: c, }.to_a1()),
      ]
      fetch_text(@view.Route::Region, query, app.token, fn(status, body) {
        // 聞いている間に別のシートかブックを開いていたら、付けない
        guard app.still_open(mark) is Some(_) else { return }
        let j = @json.parse(body) catch { _ => Json::null() }
        let range = if status == 200 {
          filter_range_of_region(j, within?)
        } else {
          Err(
            "フィルターを付ける範囲を決められなかった（\{status}）: " +
            @view.error_of_reply(j).unwrap_or(body),
          )
        }
        match range {
          Ok(range) => add(range)
          Err(why) => app.notify(n => n.refused(why))
        }
      })
    }
  }
}
