///|
/// 撮影のページ（xcel shot。流れは @view の shot.mbt）。headless の Chrome が開き、範囲の格子だけを画面と同じ draw_block で
/// 描いて、PNG か失敗の理由をサーバーへ返す。SSE を張らず、帯、選択、コメントの印、見出しを持たない。
/// 印の id（URL の #t=…）をトークンの代わりに使う。サーバーは印で読む口と結果の口だけを通す。

///|
/// 撮影の入口。main が path を見て呼ぶ。
fn shot_main() -> Unit {
  let id = hash_param(@view.shot_hash_key)
  let ctx = canvas_ctx()
  let finished = Ref(false)
  // 結果を 1 回だけ返す。2 回目（描いた後に出た例外など）は送らない（サーバーも 1 回だけ受ける）
  let finish = fn(o : @view.ShotOutcome) {
    if finished.val {
      return
    }
    finished.val = true
    post_json(Shot(Done), id, "shot", o.to_json().stringify(), fn(_, _) { () })
  }
  let fail = fn(m : String) { finish(Failed(m)) }
  // 描く途中の例外も理由にして返し、CLI を待ちの上限まで待たせない
  on_page_error(fn(m) { fail("撮影のページで例外: \{m}") })
  fetch_text(Shot(Spec), [], id, fn(status, body) {
    if status != 200 {
      fail("撮る中身を読めない（\{status}）")
      return
    }
    let read = @view.ShotSpec::of_json(@json.parse(body)) catch {
      _ => Err("JSON でない")
    }
    let spec = match read {
      Ok(s) => s
      Err(m) => {
        fail("撮る中身を読めない（\{m}）")
        return
      }
    }
    guard @core.Range::parse(spec.range) is Some(range) else {
      fail("範囲 \{spec.range} を読めない")
      return
    }
    fetch_text(Sheet, [("name", spec.sheet)], id, fn(status, body) {
      if status != 200 {
        fail("シート \{spec.sheet} の形を読めない（\{status}）")
        return
      }
      let shape = match read_shape(body) {
        Ok(s) => s
        Err(m) => {
          fail(m)
          return
        }
      }
      // 大きさは、サーバーが断るときに決めたのと同じ関数で決める
      let (width, height) = match
        @view.shot_plan(shape, Some(range), spec.scale) {
        Ok((_, w, h)) => (w, h)
        Err(m) => {
          fail(m)
          return
        }
      }
      let sv = SheetView::of_shape(shape, reach=range.end)
      let (r0, r1) = (range.start.row, range.end.row + 1)
      let (c0, c1) = (range.start.col, range.end.col + 1)
      let draw_shot = fn() {
        let scale = spec.scale.to_double()
        size_canvas(ctx, width, height, scale)
        draw_block(
          ctx,
          sv,
          r0,
          r1,
          c0,
          c1,
          // 範囲を余白の分だけ右下へずらす。余白は白く塗り、境の罫線だけが入る
          @view.shot_pad_before.to_double() - sv.cols.start(c0),
          @view.shot_pad_before.to_double() - sv.rows.start(r0),
          (0.0, 0.0, width.to_double() / scale, height.to_double() / scale),
          0,
          sv.cols.count(),
        )
        finish(Png(canvas_png(ctx)))
      }
      // 撮影は固定を見ず、範囲を 1 つの塊として描く（cmin は 0。塊を取る側と描く側で同じ値）
      let want = chunks_for(sv, r0, r1, c0, c1, 0)
      let pending = Ref(want.length())
      // 字体が揃ってから描く（揃う前に測ると、はみ出しと折り返しが画面とずれる）
      let all_arrived = fn() { when_fonts_ready(draw_shot) }
      if want.is_empty() {
        all_arrived()
        return
      }
      for k in want {
        fetch_text(
          Cells,
          [("name", sv.name), ("r", k.0.to_string()), ("c", k.1.to_string())],
          id,
          fn(status, body) {
            if finished.val {
              return
            }
            if status != 200 {
              fail("セルの塊を読めない（\{status}）")
              return
            }
            let j = @json.parse(body) catch {
              _ => {
                fail("セルの塊が JSON でない")
                return
              }
            }
            sv.put_chunk(k.0, k.1, j)
            pending.val -= 1
            if pending.val == 0 {
              all_arrived()
            }
          },
        )
      }
    })
  })
}

///|
/// 開いているページの path。
extern "js" fn page_path() -> String = "() => location.pathname"

///|
/// canvas を (幅, 高さ) のピクセルにし、描く座標を scale 倍にする（撮影の倍率。画面の devicePixelRatio に依らない）。
extern "js" fn size_canvas(
  ctx : Ctx,
  width : Int32,
  height : Int32,
  scale : Double,
) -> Unit =
  #|(ctx, w, h, s) => {
  #|  const c = ctx.canvas; c.width = w; c.height = h;
  #|  c.style.width = (w / s) + "px"; c.style.height = (h / s) + "px";
  #|  ctx.setTransform(s, 0, 0, s, 0, 0);
  #|}

///|
/// canvas の PNG の base64。
extern "js" fn canvas_png(ctx : Ctx) -> String =
  #|(ctx) => ctx.canvas.toDataURL("image/png").split(",")[1]

///|
/// 字体が揃ったら f を呼ぶ。
extern "js" fn when_fonts_ready(f : () -> Unit) -> Unit =
  #|(f) => { document.fonts.ready.then(() => f()); }

///|
/// ページで捕まえなかった例外と、断られた Promise を f に渡す。
extern "js" fn on_page_error(f : (String) -> Unit) -> Unit =
  #|(f) => {
  #|  window.addEventListener("error", (e) => f(String(e.message || e.error || e)));
  #|  window.addEventListener("unhandledrejection", (e) => f(String(e.reason)));
  #|}
