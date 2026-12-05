///|
/// ブラウザの API への薄い束縛。MoonBit の js ターゲットの extern "js" だけで書き、外のライブラリを使わない。

///|
#external
type Ctx

///|
extern "js" fn canvas_ctx() -> Ctx =
  #|() => document.getElementById("grid").getContext("2d", { alpha: false })

///|
/// 見える大きさに合わせて canvas の大きさを変え、高解像度の画面では倍率を掛ける。戻りは [幅, 高さ]。
extern "js" fn fit_canvas(ctx : Ctx) -> FixedArray[Double] =
  #|(ctx) => {
  #|  const s = document.getElementById("scroller");
  #|  const w = s.clientWidth, h = s.clientHeight, r = window.devicePixelRatio || 1;
  #|  const c = ctx.canvas;
  #|  if (c.width !== Math.round(w * r) || c.height !== Math.round(h * r)) {
  #|    c.width = Math.round(w * r); c.height = Math.round(h * r);
  #|    c.style.width = w + "px"; c.style.height = h + "px";
  #|  }
  #|  ctx.setTransform(r, 0, 0, r, 0, 0);
  #|  return [w, h];
  #|}

///|
extern "js" fn scroll_pos() -> FixedArray[Double] =
  #|() => { const s = document.getElementById("scroller"); return [s.scrollLeft, s.scrollTop]; }

///|
extern "js" fn set_spacer(w : Double, h : Double) -> Unit =
  #|(w, h) => { const d = document.getElementById("spacer"); d.style.width = w + "px"; d.style.height = h + "px"; }

///|
extern "js" fn fill_rect(
  ctx : Ctx,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  color : String,
) -> Unit =
  #|(ctx, x, y, w, h, color) => { ctx.fillStyle = color; ctx.fillRect(x, y, w, h); }

///|
/// 文字をセルの中に描く。はみ出す文字は、セルの枠で切る。
extern "js" fn cell_text(
  ctx : Ctx,
  text : String,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  bold : Bool,
  right : Bool,
) -> Unit =
  #|(ctx, text, x, y, w, h, bold, right) => {
  #|  ctx.font = (bold ? "bold " : "") + "13px 'Hiragino Sans', 'Yu Gothic UI', sans-serif";
  #|  ctx.fillStyle = "#1f1f1f";
  #|  const long = text.length * 13 > w - 6;
  #|  if (long) { ctx.save(); ctx.beginPath(); ctx.rect(x, y, w, h); ctx.clip(); }
  #|  ctx.textAlign = right && !long ? "right" : "left";
  #|  ctx.fillText(text, right && !long ? x + w - 3 : x + 3, y + h - 5);
  #|  if (long) ctx.restore();
  #|}

///|
/// 罫線。xs と ys の位置に、縦と横の線を 1 本の path でまとめて引く。
extern "js" fn grid_lines(
  ctx : Ctx,
  xs : FixedArray[Double],
  ys : FixedArray[Double],
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
  color : String,
) -> Unit =
  #|(ctx, xs, ys, x0, y0, x1, y1, color) => {
  #|  ctx.beginPath();
  #|  for (const x of xs) { ctx.moveTo(Math.round(x) + 0.5, y0); ctx.lineTo(Math.round(x) + 0.5, y1); }
  #|  for (const y of ys) { ctx.moveTo(x0, Math.round(y) + 0.5); ctx.lineTo(x1, Math.round(y) + 0.5); }
  #|  ctx.strokeStyle = color; ctx.lineWidth = 1; ctx.stroke();
  #|}

///|
extern "js" fn clip_begin(
  ctx : Ctx,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit =
  #|(ctx, x, y, w, h) => { ctx.save(); ctx.beginPath(); ctx.rect(x, y, w, h); ctx.clip(); }

///|
extern "js" fn clip_end(ctx : Ctx) -> Unit = "(ctx) => ctx.restore()"

///|
extern "js" fn on_scroll_and_resize(f : () -> Unit) -> Unit =
  #|(f) => { document.getElementById("scroller").addEventListener("scroll", f, { passive: true }); window.addEventListener("resize", f); }

///|
extern "js" fn request_frame(f : () -> Unit) -> Unit = "(f) => requestAnimationFrame(() => f())"

///|
extern "js" fn now() -> Double = "() => performance.now()"

///|
/// URL の #k= のトークン。
extern "js" fn hash_token() -> String =
  #|() => new URLSearchParams(location.hash.slice(1)).get("k") ?? ""

///|
extern "js" fn fetch_text(
  url : String,
  token : String,
  done : (Int32, String) -> Unit,
) -> Unit =
  #|(url, token, done) => {
  #|  fetch(url, { headers: { "x-xcel-token": token } })
  #|    .then(async (r) => done(r.status, await r.text()))
  #|    .catch((e) => done(0, String(e)));
  #|}

///|
extern "js" fn listen_events(
  url : String,
  on_change : (String) -> Unit,
) -> Unit =
  #|(url, on_change) => { new EventSource(url).addEventListener("change", (e) => on_change(e.data)); }

///|
extern "js" fn show_error(text : String) -> Unit =
  #|(text) => { document.body.textContent = text; }

///|
/// 測った値を window.__xcel に置く。速さを測る道具（playwright など）がそこから読む。
extern "js" fn report(key : String, value : Double) -> Unit =
  #|(key, value) => { (window.__xcel ??= { draws: [] }); if (key === "draw") window.__xcel.draws.push(value); else window.__xcel[key] = value; }
