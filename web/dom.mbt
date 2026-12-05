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
extern "js" fn clip_begin(
  ctx : Ctx,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit =
  #|(ctx, x, y, w, h) => { ctx.save(); ctx.beginPath(); ctx.rect(x, y, w, h); ctx.clip(); ctx.__font = null; }

///|
extern "js" fn clip_end(ctx : Ctx) -> Unit = "(ctx) => { ctx.restore(); ctx.__font = null; }"

///|
extern "js" fn on_scroll_and_resize(f : () -> Unit) -> Unit =
  #|(f) => {
  #|  document.getElementById("scroller").addEventListener("scroll", f, { passive: true });
  #|  window.addEventListener("resize", f);
  #|  // 画面の倍率だけが変わったとき（別のモニターへ移したなど）は resize が来ないので、倍率の変化も見る
  #|  const watch_dpr = () => matchMedia(`(resolution: ${devicePixelRatio}dppx)`).addEventListener("change", () => { f(); watch_dpr(); }, { once: true });
  #|  watch_dpr();
  #|  // 帯の高さ（折り返すと変わる）に格子の上端を合わせる
  #|  const band = document.getElementById("band");
  #|  new ResizeObserver(() => {
  #|    document.documentElement.style.setProperty("--band-h", band.offsetHeight + "px");
  #|    f();
  #|  }).observe(band);
  #|}

///|
extern "js" fn request_frame(f : () -> Unit) -> Unit = "(f) => requestAnimationFrame(() => f())"

///|
extern "js" fn now() -> Double = "() => performance.now()"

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
  on_state : (Bool) -> Unit,
) -> Unit =
  #|(url, on_change, on_state) => {
  #|  const es = new EventSource(url);
  #|  es.addEventListener("change", (e) => on_change(e.data));
  #|  es.addEventListener("open", () => on_state(true));
  #|  es.addEventListener("error", () => on_state(false));
  #|}

///|
extern "js" fn set_status(text : String) -> Unit =
  #|(text) => { document.getElementById("status").textContent = text; }

///|
extern "js" fn set_file_name(text : String) -> Unit =
  #|(text) => { document.getElementById("file").textContent = text; document.title = text + " - xcel"; }

///|
/// 測った値を window.__xcel に置く。速さを測る道具（playwright など）がそこから読む。
extern "js" fn report(key : String, value : Double) -> Unit =
  #|(key, value) => { (window.__xcel ??= { draws: [] }); if (key === "draw") window.__xcel.draws.push(value); else window.__xcel[key] = value; }

///|
/// 文字の幅（CSS ピクセル）。font は canvas の font の綴り。
extern "js" fn measure_text(ctx : Ctx, text : String, font : String) -> Double =
  #|(ctx, text, font) => {
  #|  if (ctx.__font !== font) { ctx.font = font; ctx.__font = font; }
  #|  return ctx.measureText(text).width;
  #|}

///|
/// 文字を 1 つ描く。y は文字の下端（ベースライン）。align は 0 左（x が左端）、1 右（x が右端）、2 中央（x が中心）。
/// clip が真なら (cx, cy, cw, ch) の外を描かない。
extern "js" fn draw_text(
  ctx : Ctx,
  text : String,
  x : Double,
  y : Double,
  align : Int32,
  font : String,
  color : String,
  clip : Bool,
  cx : Double,
  cy : Double,
  cw : Double,
  ch : Double,
) -> Unit =
  #|(ctx, text, x, y, align, font, color, clip, cx, cy, cw, ch) => {
  #|  if (clip) { ctx.save(); ctx.beginPath(); ctx.rect(cx, cy, cw, ch); ctx.clip(); ctx.__font = null; }
  #|  if (ctx.__font !== font) { ctx.font = font; ctx.__font = font; }
  #|  ctx.fillStyle = color;
  #|  ctx.textAlign = align === 1 ? "right" : align === 2 ? "center" : "left";
  #|  ctx.fillText(text, x, y);
  #|  if (clip) { ctx.restore(); ctx.__font = null; }
  #|}

///|
/// 線分をまとめて 1 本の path で引く。segs は x0, y0, x1, y1 の繰り返し。
/// 位置は整数に丸めて 0.5 ずらし、1 CSS ピクセルの線を画素の境目に合わせる。
extern "js" fn stroke_segments(
  ctx : Ctx,
  segs : FixedArray[Double],
  color : String,
) -> Unit =
  #|(ctx, segs, color) => {
  #|  ctx.beginPath();
  #|  for (let i = 0; i < segs.length; i += 4) {
  #|    const vertical = segs[i] === segs[i + 2];
  #|    if (vertical) { const x = Math.round(segs[i]) + 0.5; ctx.moveTo(x, segs[i + 1]); ctx.lineTo(x, segs[i + 3]); }
  #|    else { const y = Math.round(segs[i + 1]) + 0.5; ctx.moveTo(segs[i], y); ctx.lineTo(segs[i + 2], y); }
  #|  }
  #|  ctx.strokeStyle = color; ctx.lineWidth = 1; ctx.stroke();
  #|}

///|
/// シートのタブを作り直す。左右の矢印、Home、End で移り、移った先をすぐ開く（WAI-ARIA のタブの自動の切り替え）。
extern "js" fn render_tabs(
  names : FixedArray[String],
  active : Int32,
  on_select : (Int32) -> Unit,
) -> Unit =
  #|(names, active, on_select) => {
  #|  const nav = document.getElementById("tabs");
  #|  nav.replaceChildren();
  #|  const buttons = names.map((name, i) => {
  #|    const b = document.createElement("button");
  #|    b.type = "button"; b.role = "tab"; b.textContent = name; b.id = "tab-" + i;
  #|    b.setAttribute("aria-controls", "scroller");
  #|    b.setAttribute("aria-selected", String(i === active));
  #|    b.tabIndex = i === active ? 0 : -1;
  #|    // 押すとタブを作り直すので、作り直した同じタブへ focus を移す（矢印キーで続けて移れるように）
  #|    b.addEventListener("click", () => { on_select(i); nav.children[i]?.focus(); });
  #|    b.addEventListener("keydown", (e) => {
  #|      const n = names.length;
  #|      const to = e.key === "ArrowRight" ? (i + 1) % n : e.key === "ArrowLeft" ? (i + n - 1) % n
  #|        : e.key === "Home" ? 0 : e.key === "End" ? n - 1 : -1;
  #|      if (to < 0) return;
  #|      e.preventDefault(); on_select(to); nav.children[to].focus();
  #|    });
  #|    nav.appendChild(b);
  #|    return b;
  #|  });
  #|  document.getElementById("scroller").setAttribute("aria-labelledby", "tab-" + active);
  #|  buttons[active]?.scrollIntoView({ block: "nearest", inline: "nearest" });
  #|}

///|
extern "js" fn scroll_to_origin() -> Unit =
  #|() => { const s = document.getElementById("scroller"); s.scrollLeft = 0; s.scrollTop = 0; }

///|
/// URL の # の中の値（k はトークン、s は開いているシート）。
extern "js" fn hash_param(key : String) -> String =
  #|(key) => new URLSearchParams(location.hash.slice(1)).get(key) ?? ""

///|
/// URL の # の値を書き換える。履歴は増やさない。
extern "js" fn set_hash_param(key : String, value : String) -> Unit =
  #|(key, value) => {
  #|  const p = new URLSearchParams(location.hash.slice(1)); p.set(key, value);
  #|  history.replaceState(null, "", "#" + p.toString());
  #|}

///|
extern "js" fn encode_component(s : String) -> String = "(s) => encodeURIComponent(s)"
