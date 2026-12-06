///|
/// 列と行の見出しの境をドラッグして大きさを変える。ドラッグの間は画面の軸だけを変えて描き、離したときに
/// POST /api/cols/width か /api/rows/height を 1 回送る。届いた event: size で形を取り直す（main.mbt の on_layout_event）。
/// 境のダブルクリックは、列なら文字の幅を画面で測った幅に（丸ごと選んだ列の境なら選んだ列の全部を）、行なら既定の高さにする。
/// FIXME: ドラッグとダブルクリックのほかに、キーとタッチで大きさを変える道が無い（ui-design の DESIGN.md「drag には代替を残す」）。
/// Excel の「列の幅」のように数を打つ欄を足す

///|
/// 見出しの境を掴める、境からの距離（CSS ピクセル）。
let border_grip = 4.0

///|
/// ドラッグで縮められる最小の大きさ（ピクセル）。0 にすると隠すことになるが、隠すのは大きさの口の役目でないので止める。
fn min_line_px(axis : @core.Axis) -> Double {
  match axis {
    Cols => 12.0
    Rows => 8.0
  }
}

///|
/// 画面の上の位置 pos（格子の左上からのピクセル）の近くにある境の、手前の番号（境はその番号の右端か下端）。
/// 近くに境が無ければ None。境に大きさ 0 の番号（非表示）が重なるときは、その手前の見える番号にする。
/// frozen 個までは固定でスクロールしない。固定の境目のすぐ後ろは、スクロールした番号の境より固定の最後の番号を選ぶ。
fn border_hit(
  axis : Axis,
  frozen : Int32,
  gutter : Double,
  scroll : Double,
  pos : Double,
) -> Int32? {
  let p = pos - gutter
  if p < 0.0 || axis.count() == 0 {
    return None
  }
  let fpx = axis.start(frozen)
  let in_frozen = frozen > 0 && p <= fpx + border_grip
  let q = if in_frozen || p < fpx { p } else { p + scroll }
  let i = axis.index_at(q)
  // 狭い番号では両方の境が届くので、近い方を選ぶ。同じ距離なら、押した番号の右か下の境
  let to_end = (axis.start(i + 1) - q).abs()
  let to_start = q - axis.start(i)
  let found = if to_end <= border_grip && (i == 0 || to_end <= to_start) {
    Some(i)
  } else if i > 0 && to_start <= border_grip {
    let mut j = i - 1
    while j > 0 && axis.size(j) == 0.0 {
      j -= 1
    }
    if axis.size(j) > 0.0 {
      Some(j)
    } else {
      None
    }
  } else {
    None
  }
  match found {
    // 固定の部分では固定した番号の境だけ、スクロールする部分では固定の後ろの番号の境だけを掴む
    Some(j) if (in_frozen || p < fpx) == (j < frozen) => Some(j)
    _ => None
  }
}

///|
/// 画面のピクセルから、サーバーに送る列の幅（文字の幅）。col_px に戻すと同じピクセルになるよう、1/256 の単位で切り上げる。
fn col_width_of_px(px : Double) -> Double {
  let w = ((px - 5.0) / 7.0 * 256.0).ceil() / 256.0
  @cmp.minimum(@view.size_limit(Cols), @cmp.maximum(1.0 / 256.0, w))
}

///|
/// 画面のピクセルから、サーバーに送る行の高さ（ポイント、96 dpi）。row_px に戻すと同じピクセルになる。
fn row_height_of_px(px : Double) -> Double {
  @cmp.minimum(@view.size_limit(Rows), @cmp.maximum(0.75, px * 0.75))
}

///|
/// サーバーに送る大きさ（列は文字の幅、行はポイント）。
fn size_of_px(axis : @core.Axis, px : Double) -> Double {
  match axis {
    Cols => col_width_of_px(px)
    Rows => row_height_of_px(px)
  }
}

///|
/// 文字の幅の最大 widest（CSS ピクセル）が収まる、サーバーに送る列の幅。描くときと同じ左右の余白を足すので、
/// 数も # にならない。文字が無ければ（widest が 0）None で、幅を変えない。
fn fit_col_width(widest : Double) -> Double? {
  if widest <= 0.0 {
    return None
  }
  Some(
    col_width_of_px(
      @cmp.maximum(min_line_px(Cols), (widest + 2.0 * pad).ceil()),
    ),
  )
}

///|
/// 確定した値 entry のうち、行を伸ばすか測る文字と、折り返すか。文字の値だけを測り、式、数、結合の中のセル、隠した行
/// （今の高さ current が 0）は None。折り返すかは、今のセルの書式（flags の FLAG_WRAP）か、改行を含む文字で決める。
/// 改行を含む文字はサーバーが折り返しを当てるが、書式を足せないブック（can_format が偽）では当てないので折り返さない。
fn fit_text(
  entry : @view.Entry,
  flags : Int32,
  can_format : Bool,
  merged : Bool,
  current : Double,
) -> (String, Bool)? {
  guard entry is Value(Text(t)) && !merged && current > 0.0 else { return None }
  Some((t, (flags & @view.FLAG_WRAP) != 0 || (t.contains("\n") && can_format)))
}

///|
/// 確定した文字 text を描くのに要る行の高さ（サーバーに送るポイント）。今の行の高さ current_px（CSS ピクセル）より高くなる
/// ときだけ Some で、低いか同じなら None（行は伸ばすだけで縮めない。縮めるには行の全部のセルが要るが、画面は見えている塊しか
/// 持たないため）。折り返さないセル（wrap が偽）は 1 行に描くので None。
/// 行は wrap_lines で列の文字の幅 avail に分け、1 行ごとに wrap_line_h と、上下に 3 ピクセルずつ足す（1 行なら既定の 20 ピクセル。
/// 下揃えで描く wrap_baseline の、いちばん上の行の字がセルの上の端に掛からない高さ）。
fn fit_row_height(
  text : String,
  wrap : Bool,
  avail : Double,
  measure : (String) -> Double,
  current_px : Double,
) -> Double? {
  if !wrap || text == "" {
    return None
  }
  let n = wrap_lines(text, avail, measure).length()
  let px = n.to_double() * wrap_line_h + 6.0
  if px <= current_px {
    None
  } else {
    Some(row_height_of_px(px))
  }
}

///|
/// 見出しの境を掴んでいる間の状態。
priv struct Resizing {
  axis : @core.Axis
  /// 大きさを変えている行か列
  index : Int32
  /// 押したときのポインタの位置（軸の向き。格子の左上からのピクセル）
  origin : Double
  /// 押したときの大きさ（ピクセル）
  from_px : Double
}

///|
/// ポインタが pos まで動いたときの大きさ（ピクセル）。最小の大きさで止める。
fn Resizing::px_at(self : Resizing, pos : Double) -> Double {
  @cmp.maximum(min_line_px(self.axis), self.from_px + pos - self.origin)
}

///|
/// 見出しの上の (x, y) が掴める境なら、その軸と手前の番号。列の見出しは上の帯、行の見出しは左の帯。
fn header_border(
  sv : SheetView,
  x : Double,
  y : Double,
  scroll : (Double, Double),
) -> (@core.Axis, Int32)? {
  if y < gutter_h && x >= gutter_w {
    border_hit(sv.cols, sv.freeze_cols, gutter_w, scroll.0, x).map(i => {
      (Cols, i)
    })
  } else if x < gutter_w && y >= gutter_h {
    border_hit(sv.rows, sv.freeze_rows, gutter_h, scroll.1, y).map(i => {
      (Rows, i)
    })
  } else {
    None
  }
}

///|
fn axis_view(sv : SheetView, axis : @core.Axis) -> Axis {
  match axis {
    Cols => sv.cols
    Rows => sv.rows
  }
}

///|
/// 境を押した。動かさずに離せば何も送らない。
fn start_resize(
  app : App,
  sv : SheetView,
  axis : @core.Axis,
  i : Int32,
  x : Double,
  y : Double,
) -> Unit {
  app.resizing = Some({
    axis,
    index: i,
    origin: if axis is Cols {
      x
    } else {
      y
    },
    from_px: axis_view(sv, axis).size(i),
  })
}

///|
/// 掴んだ境を (x, y) まで動かした。画面の軸だけを変えて描き直す。
fn drag_resize(
  app : App,
  sv : SheetView,
  rz : Resizing,
  x : Double,
  y : Double,
) -> Unit {
  let px = rz.px_at(if rz.axis is Cols { x } else { y })
  let ax = axis_view(sv, rz.axis)
  if rz.index >= ax.count() || ax.size(rz.index) == px {
    return
  }
  ax.set_size(rz.index, px)
  set_spacer(gutter_w + sv.cols.total(), gutter_h + sv.rows.total())
  schedule(app)
}

///|
/// 掴んだ境を離した。大きさが変わっていれば送る。
fn finish_resize(app : App, sv : SheetView, rz : Resizing) -> Unit {
  let ax = axis_view(sv, rz.axis)
  guard rz.index < ax.count() else { return }
  let px = ax.size(rz.index)
  if px != rz.from_px {
    send_size(app, sv, rz.axis, [
      size_span(rz.index, Some(size_of_px(rz.axis, px))),
    ])
  }
}

///|
/// 境をダブルクリックした。列は文字の幅に合わせ、行は既定の高さに戻す。丸ごと選んだ列か行の中の境なら、選んだ全部に当てる
/// （Excel と同じ。右クリックのメニューと同じ lines_target で決める）。
fn fit_line(app : App, sv : SheetView, axis : @core.Axis, i : Int32) -> Unit {
  let (at, count) = match
    lines_target(app.range(sv), axis, i, cross_count(sv, axis)).0 {
    Lines(at~, count~, ..) => (at, count)
    _ => (i, 1)
  }
  match axis {
    Rows => send_size(app, sv, Rows, [size_span(at, None, count~)])
    Cols => fit_columns(app, sv, Array::makei(count, k => at + k))
  }
}

///|
/// 幅を合わせるときに 1 回で取りにいく塊の数の上限。選んだ列の掛かる塊の列（32 列ごと）が多いほど、測る行を上から減らす
/// （塊の列が 1 つなら 256 個の塊で 16,384 行。シートの全部の列を選んでも、少なくとも塊 1 つの 64 行は測る）。
/// それより下の行の文字は測らない。
let fit_chunk_limit : Int32 = 256

///|
/// 幅を合わせる列と、文字を測る行の数と、要る塊。
// derive はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct FitPlan {
  /// 測る列（昇順。形の外の列と隠した列を除く）
  cols : Array[Int32]
  /// 上から測る行の数
  rows : Int32
  /// 要る塊の (塊の行, 塊の列)。取ったかは問わない
  chunks : Array[(Int32, Int32)]
}

///|
/// 列 cols の幅を合わせる段取り。col_axis は今の列の大きさ（数は形の列の数、0 は隠した列）、n_rows は形の行の数、
/// chunk_rows と chunk_cols は塊の大きさ。塊の数は fit_chunk_limit まで。測る列が無ければ None。
fn fit_plan(
  cols : Array[Int32],
  col_axis : Axis,
  n_rows : Int32,
  chunk_rows : Int32,
  chunk_cols : Int32,
) -> FitPlan? {
  let cols = cols.filter(c => {
    c >= 0 && c < col_axis.count() && col_axis.size(c) > 0.0
  })
  if cols.is_empty() {
    return None
  }
  cols.sort()
  cols.dedup()
  // 昇順なので、塊の列は続けて同じ番号が並ぶ
  let ccs : Array[Int32] = []
  for c in cols {
    let cc = c / chunk_cols
    if ccs.last() != Some(cc) {
      ccs.push(cc)
    }
  }
  let per_col = @cmp.maximum(1, fit_chunk_limit / ccs.length())
  let rows = @cmp.minimum(n_rows, per_col * chunk_rows)
  let chunks = []
  for cc in ccs {
    for cr in 0..<=((rows - 1) / chunk_rows) {
      chunks.push((cr, cc))
    }
  }
  Some({ cols, rows, chunks, })
}

///|
/// 列ごとの一番長い文字の幅（列, CSS ピクセル）から、送る範囲。文字の無い列（幅 0）は入れない。
fn fit_spans(widest : Array[(Int32, Double)]) -> Array[@view.SizeSpan] {
  widest.filter_map(w => fit_col_width(w.1).map(px => size_span(w.0, Some(px))))
}

///|
/// 列 cols の文字を測るのに要る塊（fit_plan）を取り、そろったら列ごとに一番長い文字に合わせた幅を、範囲の並びの本文 1 つで送る
/// （元に戻すも 1 歩）。文字の無い列と隠した列は入れない。シートの形の外の列は測らない。
/// 文字はサーバーでなく画面で測る（サーバーは文字から大きさを見積もらない）。
/// 取り終えていない塊（取りにいっている途中と、取れなかったもの）も取り直し、1 つでも取れなければ送らない
/// （欠けた文字で測った狭い幅を、正しい幅として残さない）。
fn fit_columns(app : App, sv : SheetView, cols : Array[Int32]) -> Unit {
  guard fit_plan(cols, sv.cols, sv.rows.count(), sv.chunk_rows, sv.chunk_cols)
    is Some(plan) else {
    return
  }
  let missing = plan.chunks.filter(k => {
    !(sv.chunks.get(chunk_key(k.0, k.1)) is Some(true))
  })
  let measure = fn() {
    // 取っている間にシートを開き直していたら送らない
    guard app.sheet is Some(cur) && physical_equal(cur, sv) else { return }
    let widest = plan.cols.map(c => {
      let mut w = 0.0
      for r in 0..<plan.rows {
        guard sv.rows.size(r) > 0.0 && sv.cell(r, c) is Some(d) && d.text != "" else {
          continue
        }
        if merge_at(sv.merges, r, c) is Some(_) {
          continue
        }
        if d.width < 0.0 {
          d.width = measure_text(app.ctx, d.text, font_of(d.flags))
        }
        w = @cmp.maximum(w, d.width)
      }
      (c, w)
    })
    let spans = fit_spans(widest)
    if !spans.is_empty() {
      send_size(app, sv, Cols, spans)
    }
  }
  if missing.is_empty() {
    measure()
    return
  }
  let mut left = missing.length()
  let mut failed = false
  for k in missing {
    fetch_chunk(app, sv, k, fn(ok) {
      left -= 1
      failed = failed || !ok
      if left == 0 {
        if failed {
          app.edit_error = "列の文字を読めなかったので、幅を合わせなかった。もう一度合わせ直す"
          show_errors(app)
        } else {
          measure()
        }
      }
    })
  }
}

///|
/// 大きさの本文の 1 つの範囲。比べず（expect 無し）、手で決めた大きさ（fit 無し）で書く。
fn size_span(at : Int32, size : Double?, count~ : Int32 = 1) -> @view.SizeSpan {
  { at, count, size, expect: None, fit: false, }
}

///|
/// 行か列の大きさを範囲 spans ごとに 1 回で送る。範囲の size が None なら既定に戻す。断られたら形を取り直して元の大きさに戻し、
/// 帯に理由を出す。
/// 通った後の形は、届いた event: size で取り直す。
fn send_size(
  app : App,
  sv : SheetView,
  axis : @core.Axis,
  spans : Array[@view.SizeSpan],
) -> Unit {
  let body : @view.SizeBody = {
    sheet: sv.name,
    axis,
    spans,
    base: Some(app.version),
  }
  post_json(@view.size_path(axis), app.token, body.to_json().stringify(), fn(
    status,
    text,
  ) {
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      let what = if axis is Cols { "列の幅" } else { "行の高さ" }
      app.edit_error = "\{what}を変えられなかった（\{status}）: " +
        str(field(reply, "error")).unwrap_or(text)
      show_errors(app)
      reload_layout(app, sv.name)
      return
    }
    note_version(app, reply)
    if line_step_of_reply(
        @view.size_path(axis),
        body.to_json(),
        reply,
        layout=app.layout,
      )
      is Some(step) {
      app.history.wrote(Lines(step))
    }
    if app.edit_error != "" {
      app.edit_error = ""
      show_errors(app)
    }
  })
}
