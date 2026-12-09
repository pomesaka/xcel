///|
/// 列と行の見出しの境をドラッグして大きさを変える。ドラッグの間は画面の軸だけを変えて描き、離したときに
/// POST /api/cols/width か /api/rows/height を 1 回送る。届いた event: size で形を取り直す（main.mbt の on_layout_event）。
/// 境のダブルクリックは、列なら文字の幅を画面で測った幅に、行なら中身の高さに合わせる（丸ごと選んだ中の境なら選んだ全部を）。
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
/// n 行に分けて描く文字に要る行の高さ（CSS ピクセル）。1 行ごとに wrap_line_h と、上下に 3 ピクセルずつ足す（1 行なら既定の
/// 20 ピクセル。下揃えで描く wrap_baseline の、いちばん上の行の字がセルの上の端に掛からない高さ）。
fn wrap_rows_px(n : Int32) -> Double {
  n.to_double() * wrap_line_h + 6.0
}

///|
/// 確定した文字 text を描くのに要る行の高さ（サーバーに送るポイント）。今の行の高さ current_px（CSS ピクセル）より高くなる
/// ときだけ Some で、低いか同じなら None（行は伸ばすだけで縮めない。縮めるには行の全部のセルが要るが、画面は見えている塊しか
/// 持たないため）。折り返さないセル（wrap が偽）は 1 行に描くので None。
/// 行は wrap_lines で列の文字の幅 avail に分け、wrap_rows_px で高さにする。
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
  let px = wrap_rows_px(wrap_lines(text, avail, measure).length())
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
  app.gesture = Sizing({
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
/// 掴んだ境を離した（掴むのをやめる）。大きさが変わっていれば送る。
fn finish_resize(app : App, sv : SheetView, rz : Resizing) -> Unit {
  app.gesture = Free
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
/// 境をダブルクリックした。列は文字の幅に、行は中身の高さに合わせる。丸ごと選んだ列か行の中の境なら、選んだ全部に当てる
/// （Excel と同じ。右クリックのメニューと同じ lines_target で決める）。
fn fit_line(app : App, sv : SheetView, axis : @core.Axis, i : Int32) -> Unit {
  let (at, count) = match
    lines_target(app.range(sv), axis, i, cross_count(sv, axis)).0 {
    Lines(at~, count~, ..) => (at, count)
    _ => (i, 1)
  }
  fit_lines(app, sv, axis, Array::makei(count, k => at + k))
}

///|
/// 中身に合わせるときに 1 回で取りにいく塊の数の上限。合わせる行か列の掛かる塊が多いほど、測る反対の向きの数を手前から減らす
/// （塊が 1 つ分なら 256 個の塊で、列なら 16,384 行、行なら 8,192 列。全部の列を選んでも、少なくとも塊 1 つの 64 行は測る）。
/// その先の文字は測らない。
let fit_chunk_limit : Int32 = 256

///|
/// 中身に合わせる行か列と、測る反対の向きの数と、要る塊。
// derive はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct FitPlan {
  /// 合わせる行か列（昇順。形の外と隠したものを除く）
  lines : Array[Int32]
  /// 手前（上か左）から測る、反対の向きの行か列の数
  cross : Int32
  /// 要る塊の (塊の行, 塊の列)。取ったかは問わない
  chunks : Array[(Int32, Int32)]
}

///|
/// axis の向きの lines を中身に合わせる段取り。line_axis は今のその向きの大きさ（数は形の数、0 は隠したもの）、n_cross は
/// 反対の向きの形の数、chunk_rows と chunk_cols は塊の大きさ。塊の数は fit_chunk_limit まで。合わせるものが無ければ None。
fn fit_plan(
  axis : @core.Axis,
  lines : Array[Int32],
  line_axis : Axis,
  n_cross : Int32,
  chunk_rows : Int32,
  chunk_cols : Int32,
) -> FitPlan? {
  let lines = lines.filter(i => {
    i >= 0 && i < line_axis.count() && line_axis.size(i) > 0.0
  })
  if lines.is_empty() {
    return None
  }
  lines.sort()
  lines.dedup()
  let (along, across) = match axis {
    Cols => (chunk_cols, chunk_rows)
    Rows => (chunk_rows, chunk_cols)
  }
  // 昇順なので、塊の番号は続けて同じものが並ぶ
  let ks : Array[Int32] = []
  for i in lines {
    let k = i / along
    if ks.last() != Some(k) {
      ks.push(k)
    }
  }
  let per = @cmp.maximum(1, fit_chunk_limit / ks.length())
  let cross = @cmp.minimum(n_cross, per * across)
  let chunks = []
  for k in ks {
    for x in 0..<=((cross - 1) / across) {
      chunks.push(if axis is Cols { (x, k) } else { (k, x) })
    }
  }
  Some({ lines, cross, chunks, })
}

///|
/// 行を合わせるときに、反対の向き（列）の全部を測る段取りか。列の幅は測らない行があると狭くなるだけだが、行の高さは測らない
/// 列の折り返しを見落とすと、人の決めた高さを既定の高さへ縮めてしまうので、全部の列を測れるときだけ合わせる。
/// 塊の数も上限まで（合わせる行が多いと、塊の行の数だけ増える）。
fn FitPlan::covers(self : FitPlan, n_cross : Int32) -> Bool {
  self.cross >= n_cross && self.chunks.length() <= fit_chunk_limit
}

///|
/// 1 つの行のセル（文字、折り返すか、文字を置ける幅、そのセルの書体で文字の幅を測る関数）から、一番多い描く行の数。
/// 折り返すセルは wrap_lines の数、ほかは 1。セルが無ければ 0。
fn fit_row_lines(
  cells : Array[(String, Bool, Double, (String) -> Double)],
) -> Int32 {
  let mut n = 0
  for cell in cells {
    let (text, wrap, avail, measure) = cell
    let k = if wrap { wrap_lines(text, avail, measure).length() } else { 1 }
    n = @cmp.maximum(n, k)
  }
  n
}

///|
/// 列ごとの一番長い文字の幅（列, CSS ピクセル）から、送る範囲。文字の無い列（幅 0）は入れない。
fn fit_spans(widest : Array[(Int32, Double)]) -> Array[@view.SizeSpan] {
  widest.filter_map(w => fit_col_width(w.1).map(px => size_span(w.0, Some(px))))
}

///|
/// 行 row の中身の高さの範囲。lines は行の中で一番多い、描く行の数（折り返すセルの wrap_lines の数、ほかの文字は 1）、
/// written は今書かれた高さ（ポイント。既定なら None）。1 行までなら既定の高さ（null）に戻し、2 行からは中身に合わせた高さ
/// （fit）で書く。expect に今の高さを付けるので、サーバーは手で決めた高さ（Custom）の行も書き、中身に合わせた高さに変える
/// （Excel の中身に合わせると同じ）。今の高さが後から変わっていれば、サーバーは書かずに skipped に返す。
fn fit_row_span(
  row : Int32,
  lines : Int32,
  written : Double?,
) -> @view.SizeSpan {
  let to : @view.SizeTo = if lines <= 1 {
    { size: None, expect: Some(written), fit: false, }
  } else {
    {
      size: Some(row_height_of_px(wrap_rows_px(lines))),
      expect: Some(written),
      fit: true,
    }
  }
  { at: row, count: 1, to, }
}

///|
/// axis の向きの lines を中身に合わせる。要る塊（fit_plan）を取り、そろったら列は一番長い文字の幅に、行は一番多く折り返す
/// セルの高さにして、範囲の並びの本文 1 つで送る（元に戻すも 1 歩）。文字の無い列は入れない。隠したものと形の外は測らない。
/// 文字はサーバーでなく画面で測る（サーバーは文字から大きさを見積もらない）。
/// 取り終えていない塊（取りにいっている途中と、取れなかったもの）も取り直し、1 つでも取れなければ送らない
/// （欠けた文字で測った大きさを、正しい大きさとして残さない）。
fn fit_lines(
  app : App,
  sv : SheetView,
  axis : @core.Axis,
  lines : Array[Int32],
) -> Unit {
  let (line_axis, n_cross) = match axis {
    Cols => (sv.cols, sv.rows.count())
    Rows => (sv.rows, sv.cols.count())
  }
  guard fit_plan(axis, lines, line_axis, n_cross, sv.chunk_rows, sv.chunk_cols)
    is Some(plan) else {
    return
  }
  if axis is Rows && !plan.covers(n_cross) {
    app.notify(n => {
      n.refused(
        "選んだ行が多く、全部の列の文字を測れないので、高さを合わせなかった。行を分けて合わせる",
      )
    })
    return
  }
  let missing = plan.chunks.filter(k => {
    !(sv.chunks.get(chunk_key(k.0, k.1)) is Some(true))
  })
  // 測るセルの文字。隠したもの、文字の無いもの、結合の中は None
  let text_at = (r : Int32, c : Int32) => {
    guard sv.rows.size(r) > 0.0 &&
      sv.cols.size(c) > 0.0 &&
      sv.cell(r, c) is Some(d) &&
      d.text != "" &&
      !(merge_at(sv.merges, r, c) is Some(_)) else {
      return None
    }
    Some(d)
  }
  let measure = fn() {
    // 取っている間にシートを開き直していたら送らない
    guard app.sheet is Some(cur) && physical_equal(cur, sv) else { return }
    let spans = match axis {
      Cols =>
        fit_spans(
          plan.lines.map(c => {
            let mut w = 0.0
            for r in 0..<plan.cross {
              if text_at(r, c) is Some(d) {
                if d.width < 0.0 {
                  d.width = measure_text(app.ctx, d.text, font_of(d.flags))
                }
                w = @cmp.maximum(w, d.width)
              }
            }
            (c, w)
          }),
        )
      Rows =>
        plan.lines.map(r => {
          let cells = []
          for c in 0..<plan.cross {
            if text_at(r, c) is Some(d) {
              // 文字の大きさはどのセルも同じ（font_px）だが、太字と斜体で幅が変わるので、セルの書体で測る
              let font = font_of(d.flags)
              cells.push(
                (
                  d.text,
                  (d.flags & @view.FLAG_WRAP) != 0,
                  sv.cols.size(c) - 2.0 * pad,
                  (t : String) => measure_text(app.ctx, t, font),
                ),
              )
            }
          }
          fit_row_span(r, fit_row_lines(cells), sv.row_heights.get(r))
        })
    }
    if !spans.is_empty() {
      send_size(app, sv, axis, spans)
    }
  }
  if missing.is_empty() {
    measure()
    return
  }
  let mut left = missing.length()
  let mut failed = false
  let what = if axis is Cols { "列" } else { "行" }
  for k in missing {
    fetch_chunk(app, sv, k, fn(ok) {
      left -= 1
      failed = failed || !ok
      if left == 0 {
        if failed {
          app.notify(n => {
            n.refused(
              "\{what}の文字を読めなかったので、大きさを合わせなかった。もう一度合わせ直す",
            )
          })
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
  { at, count, to: { size, expect: None, fit: false, }, }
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
  // 返事で元に戻すの歩を積むので、その前に押した元に戻すは返事の後に流す
  write_started(app)
  app.post(@view.Route::Size(axis), body.to_json().stringify(), fn(
    status,
    text,
  ) {
    defer write_done(app)
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      let what = if axis is Cols { "列の幅" } else { "行の高さ" }
      app.notify(n => {
        n.refused(
          "\{what}を変えられなかった（\{status}）: " +
          @view.error_of_reply(reply).unwrap_or(text),
        )
      })
      reload_layout(app, sv.name)
      return
    }
    note_version(app, reply)
    let read = match LineReply::read(@view.Route::Size(axis), reply) {
      Ok(r) => r
      Err(m) => {
        app.notify(n => n.refused(unread_reply_text(m)))
        return
      }
    }
    let skipped = if read is Sized(r) { r.skipped.length() } else { 0 }
    if line_step_of_reply(
        @view.Route::Size(axis),
        body.to_json(),
        read,
        layout=app.layout.version,
      )
      is Some(step) {
      app.history.wrote(Lines(step))
    }
    // expect を付けて送る（中身に合わせた行の高さ）と、送った後にほかで変わった行はサーバーが書かずに skipped に返す
    let what = if axis is Cols { "列" } else { "行" }
    if skipped > 0 {
      app.notify(n => {
        n.refused(
          "ほかで大きさが変わったので、\{skipped} か所の\{what}は変えなかった。もう一度合わせ直す",
        )
      })
    }
  })
}
