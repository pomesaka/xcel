///|
/// ほかの書き手（CLI か、ほかの画面）が変えたセルを知らせる（xwb の flash と同じ考え方）。版を上げる event の data の client
/// （サーバーの change_event が付ける）が自分の client でなければ、変えた範囲を格子の上で flash_ms だけ光らせる。
/// 変えた範囲が今のシートの見えている所に無ければ、格子は動かさず（人の作業を邪魔しない）、帯の左に知らせを出し、
/// 押すとそこへ移る。自分の操作は光らせない。
/// 見えているかは、光の枠を描く draw_flashes が、描くのと同じ flash_rect で決める（固定した行と列の下に隠れる所も
/// 見えていないとみなす）。event を受けた時点では決めず、次の描画で決める。

///|
/// 版を上げる event の名前（サーバーの change_event が client を付けて流すもの）。画面はこれと comment、saved を聞く。
/// 種類を足したら changed_of_event にも足す（flash_ui_wbtest が、ここの全部を読めるかを見る）。
let change_event_names : Array[String] = [
  "change", "rows", "format", "size", "merge", "sheets", "rules", "move", "hidden",
  "autofilter", "sort",
]

///|
/// 光らせる長さ（ミリ秒）。xwb の .el.flash と同じ。
let flash_ms : Double = 1800.0

///|
/// 帯の知らせを出しておく長さ（ミリ秒）。
let notice_ms : Int32 = 10000

///|
/// 1 つの event で光らせる範囲の数の上限。超えたら、全部を囲む 1 つの範囲にまとめる（CLI が数千のセルを書いても、
/// 描画のたびに範囲ごとに描かない）。
let flash_range_limit = 64

///|
/// ほかの書き手が変えた所。
priv struct Changed {
  sheet : String
  /// 変えた範囲。行か列の丸ごとは、反対の向きの全部の範囲。無い（シートの編集、規則）なら空
  ranges : Array[@core.Range]
  /// 帯の文の、場所の後ろに続く部分（助詞から。「に書いた」「の書式を変えた」）
  verb : String
}

///|
/// 光っている範囲。
priv struct Flash {
  sheet : String
  ranges : Array[@core.Range]
  /// 光り始めた時刻（now）
  from : Double
  /// 見えているかをまだ決めていなければ、見えていないときに帯に出す文
  mut notice : String?
}

///|
/// event の client が自分でないときの書き手の言い方。自分なら None。CLI は人が打つこともあるので「Claude が」と言い切らない。
fn writer_label(client : String, own : String) -> String? {
  if client == own {
    None
  } else if client == "" {
    Some("CLI から")
  } else {
    Some("ほかの画面で")
  }
}

///|
/// 行か列の at から count 本の丸ごとの範囲。across（セルの挿入と削除のずらした帯）があれば、反対の向きをそこに限る。
fn line_range(
  axis : @core.Axis,
  at : Int32,
  count : Int32,
  across : (Int32, Int32)?,
) -> @core.Range {
  let last = at + @cmp.maximum(count, 1) - 1
  match axis {
    Rows => {
      let (c0, c1) = across.unwrap_or((0, @core.MAX_COLS - 1))
      { start: { row: at, col: c0, }, end: { row: last, col: c1, }, }
    }
    Cols => {
      let (r0, r1) = across.unwrap_or((0, @core.MAX_ROWS - 1))
      { start: { row: r0, col: at, }, end: { row: r1, col: last, }, }
    }
  }
}

///|
fn axis_field(j : Json) -> @core.Axis? {
  match str(field(j, "axis")) {
    Some("rows") => Some(Rows)
    Some("cols") => Some(Cols)
    _ => None
  }
}

///|
fn range_at(j : Json?) -> Array[@core.Range] {
  match str(j).bind(s => @core.Range::parse(s)) {
    Some(r) => [r]
    None => []
  }
}

///|
/// 版を上げる event（name と data の j）から、変えた所。読めなければ None。
/// どの種類も、event の data（返事と同じ形）だけから決める。
fn changed_of_event(name : String, j : Json) -> Changed? {
  guard str(field(j, "sheet")) is Some(sheet) else { return None }
  let items = (key : String) => {
    match field(j, key) {
      Some(Array(list)) => list
      _ => []
    }
  }
  // 大きさと隠れの before は、書いた行か列を同じ値ごとにまとめた並び。extra は後ろに足す本数
  let lines_of_before = (extra : Int32) => {
    guard axis_field(j) is Some(axis) else { return [] }
    items("before").filter_map(b => {
      match (field(b, "at"), field(b, "count")) {
        (Some(Number(a, ..)), Some(Number(n, ..))) =>
          Some(line_range(axis, a.to_int(), n.to_int() + extra, None))
        _ => None
      }
    })
  }
  let (ranges, verb) = match name {
    "change" =>
      (
        items("written").filter_map(w => {
          str(field(w, "at"))
          .bind(a => @core.CellRef::parse(a))
          .map(at => @core.Range::{ start: at, end: at, })
        }),
        "に書いた",
      )
    "format" => (range_at(field(j, "range")), "の書式を変えた")
    "merge" => {
      let merged = range_at(field(j, "merged"))
      let removed = items("removed")
        .iter()
        .flat_map(r => range_at(Some(r)).iter())
        .collect()
      (merged + removed, "の結合を変えた")
    }
    "size" => (lines_of_before(0), "の大きさを変えた")
    // 隠した行か列は高さか幅が 0 で光らないので、すぐ後ろの 1 本も含めて、隠した所の境を光らせる
    "hidden" => (lines_of_before(1), "の表示と非表示を変えた")
    "autofilter" =>
      (
        range_at(field(j, "filter").bind(f => field(f, "range"))),
        "のフィルターを変えた",
      )
    "rows" => {
      guard field(j, "edit") is Some(e) && @view.parse_line_edit(e) is Ok(edit) else {
        return None
      }
      let (axis, at, count, across, insert) = match edit {
        Insert(axis~, at~, count~, across~) => (axis, at, count, across, true)
        Delete(axis~, at~, count~, across~) => (axis, at, count, across, false)
      }
      let band = match across {
        Band(first~, last~) => Some((first, last))
        Whole => None
      }
      let line = if axis is Rows { "行" } else { "列" }
      let what = if band is Some(_) { "セル" } else { line }
      // 消したときは、詰めた後の最初の行か列（消した所の境）を光らせる
      (
        [line_range(axis, at, if insert { count } else { 1 }, band)],
        if insert {
          "に\{what}を挿入した"
        } else {
          "で\{what}を削除した"
        },
      )
    }
    // 空になった元の範囲でなく、中身の行き先を光らせる（人が追いたいのは中身）
    "move" => {
      let to_sheet = str(field(j, "to_sheet")).unwrap_or(sheet)
      return Some({
        sheet: to_sheet,
        ranges: range_at(field(j, "to")),
        verb: "へ動かした",
      })
    }
    "sort" => (range_at(field(j, "range")), "を並べ替えた")
    "rules" => ([], "の条件付き書式か入力規則を変えた")
    "sheets" => ([], "を変えた")
    _ => return None
  }
  Some({ sheet, ranges, verb, })
}

///|
/// 範囲の綴り。行か列の丸ごとは「3:5」「C:D」にする。
fn range_text(r : @core.Range) -> String {
  if r.start.col == 0 && r.end.col == @core.MAX_COLS - 1 {
    "\{r.start.row + 1}:\{r.end.row + 1}"
  } else if r.start.row == 0 && r.end.row == @core.MAX_ROWS - 1 {
    let a = @core.CellRef::{ row: 0, col: r.start.col, }.to_a1()
    let b = @core.CellRef::{ row: 0, col: r.end.col, }.to_a1()
    a.trim_end(chars="1").to_owned() + ":" + b.trim_end(chars="1").to_owned()
  } else {
    r.to_a1()
  }
}

///|
/// 帯の知らせの文。範囲が無ければシートを、2 つ以上なら最初の範囲に「ほか」を付けて書く。
fn notice_text(label : String, c : Changed) -> String {
  let at = match c.ranges {
    [] => "シート " + c.sheet + " "
    [r] => c.sheet + "!" + range_text(r) + " "
    [r, ..] => c.sheet + "!" + range_text(r) + " ほか"
  }
  "\{label} \{at}\{c.verb}"
}

///|
/// 光らせる範囲。flash_range_limit を超えたら、全部を囲む 1 つの範囲にまとめる。
fn flash_ranges(ranges : Array[@core.Range]) -> Array[@core.Range] {
  guard ranges.length() > flash_range_limit else { return ranges }
  let first = ranges[0]
  let mut r0 = first.start.row
  let mut c0 = first.start.col
  let mut r1 = first.end.row
  let mut c1 = first.end.col
  for r in ranges {
    r0 = @cmp.minimum(r0, r.start.row)
    c0 = @cmp.minimum(c0, r.start.col)
    r1 = @cmp.maximum(r1, r.end.row)
    c1 = @cmp.maximum(c1, r.end.col)
  }
  [{ start: { row: r0, col: c0, }, end: { row: r1, col: c1, }, }]
}

///|
/// 範囲 r の光の枠を描く長方形 (x0, y0, x1, y1) と、切り抜く左上 (cx, cy)。スクロールの位置 (sx, sy) と canvas の大きさ
/// (vw, vh) で、見えている所（固定した行と列の下を除く）に少しも掛からなければ None。描画（draw_flashes）と、帯に
/// 知らせるかの判定（flash_seen）が、どちらもこれを通す。
fn flash_rect(
  sv : SheetView,
  r : @core.Range,
  sx : Double,
  sy : Double,
  vw : Double,
  vh : Double,
) -> ((Double, Double, Double, Double), (Double, Double))? {
  let c1 = @cmp.minimum(r.end.col + 1, sv.cols.count())
  let r1 = @cmp.minimum(r.end.row + 1, sv.rows.count())
  guard r.start.col < c1 && r.start.row < r1 else { return None }
  let x0 = col_x(sv, r.start.col, sx)
  let y0 = row_y(sv, r.start.row, sy)
  // 右と下の端は、最後の列と行の側のスクロールで決める（固定した所の中の範囲は、固定の外の端でスクロールしない）
  let x1 = col_x(sv, c1 - 1, sx) + sv.cols.start(c1) - sv.cols.start(c1 - 1)
  let y1 = row_y(sv, r1 - 1, sy) + sv.rows.start(r1) - sv.rows.start(r1 - 1)
  let (cx, cy) = clip_origin(sv, r.start.row, r.start.col)
  // 見えるのは、切り抜きの左上から canvas の端までと、枠の長方形の重なり
  let (vx0, vy0) = (@cmp.maximum(x0, cx), @cmp.maximum(y0, cy))
  let (vx1, vy1) = (@cmp.minimum(x1, vw), @cmp.minimum(y1, vh))
  guard vx0 < vx1 && vy0 < vy1 else { return None }
  Some(((x0, y0, x1, y1), (cx, cy)))
}

///|
/// 光らせる範囲のどれかが、今の格子で見えているか。
fn flash_seen(
  sv : SheetView,
  sheet : String,
  ranges : Array[@core.Range],
  sx : Double,
  sy : Double,
  vw : Double,
  vh : Double,
) -> Bool {
  sheet == sv.name &&
  ranges.iter().any(r => flash_rect(sv, r, sx, sy, vw, vh) is Some(_))
}

///|
/// 版を上げる event を受けた。ほかの書き手の変更なら、光らせる範囲に積み、次の描画で光らせるか帯に知らせる。
fn flash_event(app : App, name : String, j : Json) -> Unit {
  guard str(field(j, "client")) is Some(client) &&
    writer_label(client, app.client) is Some(label) &&
    changed_of_event(name, j) is Some(c) else {
    return
  }
  app.flashes.push({
    sheet: c.sheet,
    ranges: flash_ranges(c.ranges),
    from: now(),
    notice: Some(notice_text(label, c)),
  })
  schedule(app)
}

///|
/// 帯の知らせを押した。変えた所（範囲が無ければシートだけ）へ移る。移れなければ理由を帯に出す。
fn go_to_flash(app : App, sheet : String, at : @core.CellRef?) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let failed = match (link_move(app.names, sv.name, Some(sheet)), at) {
    (Missing, _) =>
      "変えた所のシート（\{sheet}）が無いか、隠れている"
    (Here, None) => ""
    (Here, Some(a)) => {
      select_in_grid(app, sv, (a.row, a.col, a.row, a.col))
      ""
    }
    (Open(k), a) => {
      if a is Some(a) {
        app.select_after_open = Some((a.row, a.col, a.row, a.col))
      }
      open_sheet(app, k)
      ""
    }
  }
  if failed != "" {
    app.move_error = failed
    show_errors(app)
  }
}

///|
/// 光っている範囲を、薄れていく枠で描く。draw_selection の後に呼ぶ。見えているかをまだ決めていない範囲は、
/// ここで決め、見えていなければ帯に知らせる。光り終えたものは捨て、残っていれば次の描画を頼む。
fn draw_flashes(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let t = now()
  app.flashes = app.flashes.filter(f => t - f.from < flash_ms)
  if app.flashes.is_empty() {
    return
  }
  let pos = scroll_pos()
  let (sx, sy) = (pos[0], pos[1])
  let color = grid_theme_color("--info")
  for f in app.flashes {
    if f.notice is Some(text) {
      f.notice = None
      if !flash_seen(sv, f.sheet, f.ranges, sx, sy, vw, vh) {
        let sheet = f.sheet
        let at = f.ranges.get(0).map(r => r.start)
        show_notice(text, notice_ms, () => go_to_flash(app, sheet, at))
      }
    }
    if f.sheet != sv.name {
      continue
    }
    let alpha = @cmp.maximum(0.0, 1.0 - (t - f.from) / flash_ms)
    for r in f.ranges {
      guard flash_rect(sv, r, sx, sy, vw, vh)
        is Some(((x0, y0, x1, y1), (cx, cy))) else {
        continue
      }
      clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
      // clip_end が戻す
      set_alpha(app.ctx, alpha)
      stroke_rect(
        app.ctx,
        x0 + 1.5,
        y0 + 1.5,
        x1 - x0 - 3.0,
        y1 - y0 - 3.0,
        color,
        3.0,
      )
      clip_end(app.ctx)
    }
  }
  schedule(app)
}
