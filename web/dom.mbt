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
/// 格子の上に浮く札が覆う縦の区間 (上, 下) を、canvas（#grid）の座標で並べる。知らせ（#notice）と、画面の下に置く狭い幅の
/// 断り（#status が position: fixed のとき。広い幅では帯の下の右に小さく出て、覆う行の多くは左で見えている）だけを数える。
/// 隠れているものは数えない。
fn flash_covers() -> Array[(Double, Double)] {
  let a = flash_covers_js()
  Array::makei(a.length() / 2, i => (a[2 * i], a[2 * i + 1]))
}

///|
extern "js" fn flash_covers_js() -> FixedArray[Double] =
  #|() => {
  #|  const g = document.getElementById("grid").getBoundingClientRect(); const out = [];
  #|  for (const id of ["notice", "status"]) {
  #|    const e = document.getElementById(id); if (!e || e.hidden) continue;
  #|    const cs = getComputedStyle(e); if (cs.display === "none" || (id === "status" && cs.position !== "fixed")) continue;
  #|    const r = e.getBoundingClientRect(); out.push(r.top - g.top, r.bottom - g.top);
  #|  }
  #|  return out;
  #|}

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
/// on_band(delta) は、帯の高さが delta 変わって格子の上端を合わせ直した後に呼ぶ。
extern "js" fn on_scroll_and_resize(
  f : () -> Unit,
  on_band : (Double) -> Unit,
) -> Unit =
  #|(f, on_band) => {
  #|  document.getElementById("scroller").addEventListener("scroll", f, { passive: true });
  #|  window.addEventListener("resize", f);
  #|  // 画面の倍率だけが変わったとき（別のモニターへ移したなど）は resize が来ないので、倍率の変化も見る
  #|  const watch_dpr = () => matchMedia(`(resolution: ${devicePixelRatio}dppx)`).addEventListener("change", () => { f(); watch_dpr(); }, { once: true });
  #|  watch_dpr();
  #|  // 帯の高さ（折り返すと変わる）に格子の上端を合わせる。最初の値はすぐに入れる。ResizeObserver の知らせは
  #|  // 最初の描画（requestAnimationFrame）より後に届き、それまで --band-h の無い #scroller は中身（#spacer）の高さまで
  #|  // 伸びるので、全部の行が見えるとして塊を取ってしまう
  #|  const band = document.getElementById("band");
  #|  let band_h = band.offsetHeight;
  #|  const fit_band = () => { band_h = band.offsetHeight; document.documentElement.style.setProperty("--band-h", band_h + "px"); };
  #|  fit_band();
  #|  new ResizeObserver(() => {
  #|    const before = band_h;
  #|    fit_band();
  #|    f();
  #|    if (band_h !== before) on_band(band_h - before);
  #|  }).observe(band);
  #|  // コメントのパネルを開け閉めすると、窓の大きさは同じまま格子の幅だけが変わる（canvas の大きさとメモの札を合わせ直す）
  #|  new ResizeObserver(() => f()).observe(document.getElementById("scroller"));
  #|}

///|
extern "js" fn request_frame(f : () -> Unit) -> Unit = "(f) => requestAnimationFrame(() => f())"

///|
extern "js" fn now() -> Double = "() => performance.now()"

///|
/// ms ミリ秒の後に f を 1 回呼ぶ。
extern "js" fn set_timeout(ms : Double, f : () -> Unit) -> Unit = "(ms, f) => { setTimeout(() => f(), ms); }"

///|
/// 口（route）にクエリ（query。Route::url で逃がす）を付けて GET する。GET でない口は abort（api_url）。
fn fetch_text(
  route : @view.Route,
  query : Array[(String, String)],
  token : String,
  done : (Int32, String) -> Unit,
) -> Unit {
  fetch_url(api_url(route, Get, query), token, done)
}

///|
/// route へ verb で送る URL。メソッドは口が決める（Route::verb）ので、違うメソッドで送ろうとしたら abort する
/// （サーバーは 404 を返すだけで、どの呼び出しが違うかを言わない）。
fn api_url(
  route : @view.Route,
  verb : @view.Method,
  query : Array[(String, String)],
) -> String {
  if route.verb() != verb {
    abort("口 \{route.path()} はこのメソッドで送れない")
  }
  route.url(query)
}

///|
extern "js" fn fetch_url(
  url : String,
  token : String,
  done : (Int32, String) -> Unit,
) -> Unit =
  #|(url, token, done) => {
  #|  // 通信の失敗だけを 0 にする。done の中で投げた例外まで通信の失敗にすると、done を 2 回呼び、原因も隠れる
  #|  fetch(url, { headers: { "x-xcel-token": token } })
  #|    .then(async (r) => [r.status, await r.text()], (e) => [0, String(e)])
  #|    .then(([s, t]) => done(s, t));
  #|}

///|
/// SSE をつなぎ、names の名前の event ごとに on_event(名前, data) を呼ぶ。
extern "js" fn listen_events(
  url : String,
  names : FixedArray[String],
  on_event : (String, String) -> Unit,
  on_state : (Bool) -> Unit,
) -> Unit =
  #|(url, names, on_event, on_state) => {
  #|  const es = new EventSource(url);
  #|  for (const n of names) es.addEventListener(n, (e) => on_event(n, e.data));
  #|  es.addEventListener("open", () => on_state(true));
  #|  es.addEventListener("error", () => on_state(false));
  #|}

///|
extern "js" fn set_status(text : String) -> Unit =
  #|(text) => {
  #|  document.getElementById("status-text").textContent = text;
  #|  document.getElementById("status").hidden = text === "";
  #|}

///|
/// 状態と断りの吹き出しの閉じるボタンを受ける。
extern "js" fn setup_status(on_close : () -> Unit) -> Unit =
  #|(on_close) => document.getElementById("status-close").addEventListener("click", () => on_close())

///|
/// リンクを開く。http と https は別のタブで（開いた先から元の画面を触らせない）、mailto はメールのアプリに渡す。
/// ブラウザがポップアップを止めたら false。
extern "js" fn open_link(url : String) -> Bool =
  #|(url) => {
  #|  if (/^mailto:/i.test(url)) { const a = document.createElement("a"); a.href = url; a.click(); return true; }
  #|  const w = window.open(url, "_blank");
  #|  if (!w) return false;
  #|  w.opener = null;
  #|  return true;
  #|}

///|
/// Mac か。リンクを開くキー（⌘ か Ctrl）と、その綴りを決める。
extern "js" fn is_mac() -> Bool =
  #|() => /Mac/.test(navigator.platform)

///|
/// セルの下に出すリンクの札の中身。s は行き先 link と開き方 hint の JSON（render_link）。"" なら隠す。
extern "js" fn show_link_card(s : String) -> Unit =
  #|(s) => {
  #|  const card = document.getElementById("link-card");
  #|  if (!s) { card.hidden = true; return; }
  #|  const v = JSON.parse(s);
  #|  card.querySelector(".link-to").textContent = v.link;
  #|  card.querySelector(".link-hint").textContent = v.hint;
  #|  card.hidden = false;
  #|}

///|
/// 札を置く。s は格子の左上からのセルの x、y、w、h と、上の端の下限 top の JSON。札が隠れていれば何もしない。
/// セルの下に左を揃えて置き、窓の下に収まらず、セルの上なら列の見出しに掛からないときはセルの上に置く。右の端は格子の右より先へ出さない。
extern "js" fn place_link_card(s : String) -> Unit =
  #|(s) => {
  #|  const card = document.getElementById("link-card");
  #|  if (card.hidden) return;
  #|  const v = JSON.parse(s), sc = document.getElementById("scroller").getBoundingClientRect();
  #|  const r = card.getBoundingClientRect(), gap = 4;
  #|  const left = Math.max(gap, Math.min(sc.left + v.x, Math.min(sc.right, window.innerWidth) - r.width - gap));
  #|  let top = sc.top + v.y + v.h + gap;
  #|  const above = sc.top + v.y - r.height - gap;
  #|  if (top + r.height > window.innerHeight - gap && above >= sc.top + v.top) top = above;
  #|  const l = left + "px", t = top + "px";
  #|  if (card.style.left !== l) card.style.left = l;
  #|  if (card.style.top !== t) card.style.top = t;
  #|}

///|
extern "js" fn set_file_name(text : String) -> Unit =
  #|(text) => { document.getElementById("file").textContent = text; }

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
/// underline が真なら、文字の幅だけベースラインの少し下に 1 ピクセルの線を文字の色で引く（canvas の font は下線を持たない）。
/// clip が真なら (cx, cy, cw, ch) の外を描かない。
extern "js" fn draw_text(
  ctx : Ctx,
  text : String,
  x : Double,
  y : Double,
  align : Int32,
  font : String,
  color : String,
  underline : Bool,
  clip : Bool,
  cx : Double,
  cy : Double,
  cw : Double,
  ch : Double,
) -> Unit =
  #|(ctx, text, x, y, align, font, color, underline, clip, cx, cy, cw, ch) => {
  #|  if (clip) { ctx.save(); ctx.beginPath(); ctx.rect(cx, cy, cw, ch); ctx.clip(); ctx.__font = null; }
  #|  if (ctx.__font !== font) { ctx.font = font; ctx.__font = font; }
  #|  ctx.fillStyle = color;
  #|  ctx.textAlign = align === 1 ? "right" : align === 2 ? "center" : "left";
  #|  ctx.fillText(text, x, y);
  #|  if (underline) {
  #|    const w = ctx.measureText(text).width;
  #|    const x0 = align === 1 ? x - w : align === 2 ? x - w / 2 : x;
  #|    ctx.fillRect(Math.round(x0), Math.round(y) + 2, Math.round(w), 1);
  #|  }
  #|  if (clip) { ctx.restore(); ctx.__font = null; }
  #|}

///|
/// 罫線の線分（x0, y0, x1, y1 の並び。縦か横）を描く。dash は @view.border_json の線の種類。
/// 二重線（5）は、1 ピクセルの線を 2 本、間を 1 ピクセル空けて引く。
extern "js" fn stroke_border(
  ctx : Ctx,
  segs : FixedArray[Double],
  color : String,
  weight : Int32,
  dash : Int32,
) -> Unit =
  #|(ctx, segs, color, weight, dash) => {
  #|  const patterns = [[], [1, 1], [3, 1], [6, 2, 2, 2], [6, 2, 2, 2, 2, 2]];
  #|  const double = dash === 5;
  #|  const w = double ? 1 : weight;
  #|  const offsets = double ? [-1, 1] : [0];
  #|  // 奇数の太さは 0.5 ずらしてピクセルに合わせる
  #|  const snap = (v) => Math.round(v) + (w % 2 === 1 ? 0.5 : 0);
  #|  ctx.save();
  #|  ctx.beginPath();
  #|  for (let i = 0; i < segs.length; i += 4) {
  #|    const vertical = segs[i] === segs[i + 2];
  #|    for (const o of offsets) {
  #|      if (vertical) { const x = snap(segs[i]) + o; ctx.moveTo(x, segs[i + 1]); ctx.lineTo(x, segs[i + 3]); }
  #|      else { const y = snap(segs[i + 1]) + o; ctx.moveTo(segs[i], y); ctx.lineTo(segs[i + 2], y); }
  #|    }
  #|  }
  #|  ctx.setLineDash((patterns[dash] || []).map((n) => n * w));
  #|  ctx.strokeStyle = color; ctx.lineWidth = w; ctx.stroke();
  #|  ctx.restore();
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
/// セルを直す操作の受け口をつなぐ。
/// - on_key(key, shift, cmd, alt, from_bar): セルの editor か数式バーでキーを押した。true を返すと、ブラウザの既定の動きを止める。
///   日本語の変換の途中（isComposing）のキーは渡さない
/// - on_input(from_bar): editor か数式バーの文字が変わった（打った、変換を確定した）。もう一方へ同じ文字を写してから呼ぶ
/// - on_pointer(x, y, kind): 格子を押した。x、y は格子の左上からの CSS ピクセル。スクロールバーの上は渡さない。
///   kind は 0 押した、1 ダブルクリック、2 Shift を押しながら押した、3 押したまま動かした（ドラッグ）、4 離した、
///   5 押さずに格子の上で動かした、6 ⌘（Mac の外では Ctrl）を押しながら押した（リンクを開く）、7 ⌘ を押しながら押さずに
///   動かしたか、載せたまま ⌘ を押した（リンクの上なら指のカーソル）。⌘ を離したときは、載せた所で 5 を送り直す
/// - on_drag_tick(x, y, w, h): 押したまま動かしている間、毎フレーム呼ぶ（端での自動スクロール）。x、y は格子の左上からの
///   指の位置で、格子の外でも切り詰めない。w、h は見える格子の大きさ。false を返したら、指が次に動くまで呼ばない
/// - is_typing(): モデルが打っている間か。editor が受けた押しを、打っていなければ格子の押しとして on_pointer へ回す。editor の
///   見た目（.editing と位置）は次の描画で変わるので、編集を終えた直後の 1 フレームは、前のセルの上に残った editor が押しを受ける。
///   右クリック（setup_context_menu）も同じ問い合わせで回す
/// - mac: Mac か（is_mac）。リンクを開くキーを、Mac なら ⌘、ほかは Ctrl にする（Mac の Ctrl を押しながらの押しは右クリック）
extern "js" fn setup_editing(
  on_key : (String, Bool, Bool, Bool, Bool) -> Bool,
  on_input : (Bool) -> Unit,
  on_pointer : (Double, Double, Int32) -> Unit,
  on_drag_tick : (Double, Double, Double, Double) -> Bool,
  is_typing : () -> Bool,
  mac : Bool,
) -> Unit =
  #|(on_key, on_input, on_pointer, on_drag_tick, is_typing, mac) => {
  #|  const linkKey = (e) => mac ? e.metaKey : e.ctrlKey;
  #|  const ed = document.getElementById("editor"), bar = document.getElementById("input");
  #|  const sc = document.getElementById("scroller");
  #|  for (const [el, from_bar] of [[ed, false], [bar, true]]) {
  #|    el.addEventListener("keydown", (e) => {
  #|      if (e.isComposing || e.keyCode === 229) return;
  #|      if (on_key(e.key, e.shiftKey, e.metaKey || e.ctrlKey, e.altKey, from_bar)) e.preventDefault();
  #|      // textarea の Enter は改行を入れるので、改行のキー（⌥Enter）のほかは止める（input だった頃と同じく何もしない）
  #|      else if (e.key === "Enter" && !e.altKey) e.preventDefault();
  #|    });
  #|    el.addEventListener("input", () => {
  #|      (from_bar ? ed : bar).value = el.value;
  #|      window.__xcelFitEditor?.();
  #|      on_input(from_bar);
  #|    });
  #|    // 変換を始めた時点で編集に入り、editor をセルの上に見せる（打った文字が見える所に出る）
  #|    el.addEventListener("compositionstart", () => on_input(from_bar));
  #|  }
  #|  // 数式バーは 1 行の高さで見せ、改行のある中身は focus している間だけ行の数（6 行まで）に伸ばす。
  #|  // focus していない間に続く行があれば、広げるボタン（#bar-more）を出す
  #|  const more = document.getElementById("bar-more");
  #|  window.__xcelFitBar = () => {
  #|    const lines = bar.value.split("\n").length;
  #|    const multi = lines > 1 && document.activeElement === bar;
  #|    bar.classList.toggle("multi", multi);
  #|    bar.rows = multi ? Math.min(lines, 6) : 1;
  #|    if (!multi) bar.scrollTop = 0;
  #|    more.hidden = !(lines > 1 && !multi);
  #|  };
  #|  // 続く行を見せるボタン。押すと数式バーに focus を移す（focus した数式バーは 6 行まで伸び、その先はスクロールする）。
  #|  // セルの editor で打っている途中なら、editor の caret と選択を引き継ぐ（続けて打つ文字を同じ所に入れる）。
  #|  // 打っていなければ、focus していない間の数式バーは先頭の行を見せていたので、caret も先頭に置く
  #|  more.addEventListener("mousedown", (e) => e.preventDefault());
  #|  more.addEventListener("click", () => {
  #|    const [s, e] = document.activeElement === ed ? [ed.selectionStart, ed.selectionEnd] : [0, 0];
  #|    bar.focus({ preventScroll: true });
  #|    bar.setSelectionRange(s, e);
  #|  });
  #|  bar.addEventListener("focus", () => window.__xcelFitBar());
  #|  bar.addEventListener("blur", () => window.__xcelFitBar());
  #|  const at = (e) => {
  #|    const r = sc.getBoundingClientRect();
  #|    const x = e.clientX - r.left, y = e.clientY - r.top;
  #|    return x < sc.clientWidth && y < sc.clientHeight ? [x, y] : null;
  #|  };
  #|  let dragging = false, raw = null, ticking = false;
  #|  // 指が止まっていても、端の外にある間はスクロールを続ける
  #|  const tick = () => {
  #|    if (dragging && raw && on_drag_tick(raw[0], raw[1], sc.clientWidth, sc.clientHeight)) requestAnimationFrame(tick);
  #|    else ticking = false;
  #|  };
  #|  const clamped = (e) => {
  #|    const r = sc.getBoundingClientRect();
  #|    return [Math.min(Math.max(e.clientX - r.left, 0), sc.clientWidth - 1), Math.min(Math.max(e.clientY - r.top, 0), sc.clientHeight - 1)];
  #|  };
  #|  const release = (e) => { if (!dragging) return; dragging = false; const p = clamped(e); on_pointer(p[0], p[1], 4); };
  #|  const press = (e) => {
  #|    const p = at(e); if (!p || e.button !== 0) return;
  #|    // 押しても editor から focus を外さない（キーを受け続けるため）
  #|    e.preventDefault();
  #|    on_pointer(p[0], p[1], e.shiftKey ? 2 : linkKey(e) ? 6 : 0);
  #|    dragging = true;
  #|    if (!window.__xcelKeepFocus) ed.focus({ preventScroll: true });
  #|    window.__xcelKeepFocus = false;
  #|  };
  #|  sc.addEventListener("mousedown", press);
  #|  window.__xcelIsTyping = is_typing;
  #|  ed.addEventListener("mousedown", (e) => { if (!is_typing()) press(e); });
  #|  // 格子の外へ出ても範囲を広げ続け（見出しの境は大きさを変え続け）、どこで離しても終える
  #|  // 格子の外へ出たら、外の座標 (-1, -1) で 1 回だけ知らせる（ポインタを載せたメモの札を消す）
  #|  let outside = true, last = null, lastHeld = false;
  #|  const leave = () => { if (!outside) { outside = true; last = null; on_pointer(-1, -1, 5); } };
  #|  document.documentElement.addEventListener("mouseleave", leave);
  #|  window.addEventListener("mousemove", (e) => {
  #|    if (!dragging) { const p = at(e); if (p) { outside = false; last = p; lastHeld = linkKey(e); on_pointer(p[0], p[1], lastHeld ? 7 : 5); } else leave(); return; }
  #|    // 窓の外で離した（mouseup が届かない）
  #|    if ((e.buttons & 1) === 0) { release(e); return; }
  #|    const p = clamped(e);
  #|    on_pointer(p[0], p[1], 3);
  #|    const r = sc.getBoundingClientRect();
  #|    raw = [e.clientX - r.left, e.clientY - r.top];
  #|    if (!ticking) { ticking = true; requestAnimationFrame(tick); }
  #|  });
  #|  window.addEventListener("mouseup", release);
  #|  // 載せたまま開くキーを押す、離すと、動かさなくてもカーソルを変える
  #|  const held = (e) => { if (!dragging && last && e.key === (mac ? "Meta" : "Control")) { lastHeld = e.type === "keydown"; on_pointer(last[0], last[1], lastHeld ? 7 : 5); } };
  #|  window.addEventListener("keydown", held);
  #|  window.addEventListener("keyup", held);
  #|  // 押したまま窓を離れると keyup が届かないので、押していない形に戻す
  #|  window.addEventListener("blur", () => { lastHeld = false; if (!dragging && last) on_pointer(last[0], last[1], 5); });
  #|  // 指を動かさずにスクロールしても、指の下のセルが替わるので送り直す
  #|  sc.addEventListener("scroll", () => { if (!dragging && last) on_pointer(last[0], last[1], lastHeld ? 7 : 5); });
  #|  const double = (e) => { const p = at(e); if (p) on_pointer(p[0], p[1], 1); };
  #|  sc.addEventListener("dblclick", double);
  #|  ed.addEventListener("dblclick", (e) => { if (!is_typing()) double(e); });
  #|}

///|
/// editor（セルの上に重ねる入力欄）を置く。x、y、w、h は格子の左上からの CSS ピクセル。
/// 編集していない間も、選んだセルの上に見えない形で置き、focus を持たせる（打った文字と変換をここで受ける）。
extern "js" fn place_editor(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  visible : Bool,
  label : String,
) -> Unit =
  #|(x, y, w, h, visible, label) => {
  #|  const ed = document.getElementById("editor");
  #|  // 位置は #editor-clip（格子の左上）から
  #|  ed.style.left = x + "px"; ed.style.top = y + "px";
  #|  ed.__cell = [x, w, h];
  #|  ed.classList.toggle("editing", visible);
  #|  ed.setAttribute("aria-label", label);
  #|  // Excel と同じく、打った文字が収まるまで editor を右へ伸ばし、格子の右端で止める（その先は横にスクロールする）。
  #|  // 改行（⌥Enter）があれば、いちばん長い行に合わせて伸ばし、行の数だけ下へ伸ばす
  #|  window.__xcelFitEditor ??= () => {
  #|    const [cx, cw, ch] = ed.__cell, cs = getComputedStyle(ed);
  #|    const ctx = (window.__xcelMeasure ??= document.createElement("canvas").getContext("2d"));
  #|    ctx.font = cs.font;
  #|    const pad = parseFloat(cs.paddingLeft) + parseFloat(cs.paddingRight) + parseFloat(cs.borderLeftWidth) + parseFloat(cs.borderRightWidth);
  #|    const padv = parseFloat(cs.paddingTop) + parseFloat(cs.paddingBottom) + parseFloat(cs.borderTopWidth) + parseFloat(cs.borderBottomWidth);
  #|    const room = Math.max(cw, document.getElementById("scroller").clientWidth - cx);
  #|    const lines = ed.value.split("\n");
  #|    const widest = Math.max(...lines.map((l) => ctx.measureText(l).width));
  #|    ed.style.width = Math.min(room, Math.max(cw, Math.ceil(widest + pad + 2))) + "px";
  #|    ed.style.height = Math.max(ch, lines.length * parseFloat(cs.lineHeight) + padv) + "px";
  #|    window.__xcelFitBar?.();
  #|  };
  #|  window.__xcelFitEditor();
  #|}

///|
/// 打っている欄（editor か数式バー）の caret の位置に改行を入れる。ブラウザの元に戻すの列に入り、input の知らせを出す。
extern "js" fn insert_newline() -> Unit =
  #|() => { document.execCommand("insertText", false, "\n"); }

///|
/// editor と数式バーの文字を同じに書く。
extern "js" fn set_input_text(text : String) -> Unit =
  #|(text) => { document.getElementById("editor").value = text; document.getElementById("input").value = text; window.__xcelFitEditor?.(); }

///|
/// 今打っている文字（editor と数式バーは同じ文字を持つ）。
extern "js" fn input_text_now() -> String =
  #|() => document.getElementById("editor").value

///|
/// 数式バーの左に、選んだセルの番地を出す。
extern "js" fn set_address(text : String) -> Unit =
  #|(text) => { document.getElementById("addr").textContent = text; }

///|
/// editor に focus を戻す。編集を終えた後と、数式バーで取り消した後に呼ぶ。
extern "js" fn focus_editor() -> Unit =
  #|() => document.getElementById("editor").focus({ preventScroll: true })

///|
/// editor の文字の終わりにカーソルを置く（F2 とダブルクリックで、今の中身の後ろから直す）。
extern "js" fn caret_to_end() -> Unit =
  #|() => { const ed = document.getElementById("editor"); ed.focus({ preventScroll: true }); ed.setSelectionRange(ed.value.length, ed.value.length); }

///|
extern "js" fn set_scroll(x : Double, y : Double) -> Unit =
  #|(x, y) => { const s = document.getElementById("scroller"); s.scrollLeft = x; s.scrollTop = y; }

///|
/// 口（route）へ本文を POST する。POST でない口は abort（api_url）。client は書いた画面の名乗り（App.client）。サーバーが版を上げる event に付け、
/// ほかの画面が光らせるかを決める。
fn post_json(
  route : @view.Route,
  token : String,
  client : String,
  body : String,
  done : (Int32, String) -> Unit,
) -> Unit {
  post_url(api_url(route, Post, []), token, client, body, done)
}

///|
extern "js" fn post_url(
  url : String,
  token : String,
  client : String,
  body : String,
  done : (Int32, String) -> Unit,
) -> Unit =
  #|(url, token, client, body, done) => {
  #|  fetch(url, { method: "POST", headers: { "x-xcel-token": token, "x-xcel-client": client, "content-type": "application/json" }, body })
  #|    .then(async (r) => [r.status, await r.text()], (e) => [0, String(e)])
  #|    .then(([s, t]) => done(s, t));
  #|}

///|
/// 描く不透明度。clip_begin の後に呼べば、clip_end が戻す。
extern "js" fn set_alpha(ctx : Ctx, a : Double) -> Unit = "(ctx, a) => { ctx.globalAlpha = a; }"

///|
/// 帯の知らせ（#notice）のボタンを組む。移るか一覧を開くボタンで on_go、閉じるボタンで on_close。
extern "js" fn setup_notice(on_go : () -> Unit, on_close : () -> Unit) -> Unit =
  #|(on_go, on_close) => {
  #|  document.getElementById("notice-go").addEventListener("click", () => on_go());
  #|  document.getElementById("notice-close").addEventListener("click", () => on_close());
  #|}

///|
/// 帯の下に浮く知らせを出すか隠す。go が空ならボタンを出さない（消したシートのように移れないとき）。
/// 帯の流れの外にあるので、出し入れで帯の高さと格子の位置は変わらない。
extern "js" fn set_notice(show : Bool, text : String, go : String) -> Unit =
  #|(show, text, go) => {
  #|  const n = document.getElementById("notice");
  #|  n.hidden = !show;
  #|  document.getElementById("notice-text").textContent = text;
  #|  const b = document.getElementById("notice-go");
  #|  b.textContent = go;
  #|  b.hidden = go === "";
  #|}

///|
/// エージェントの変更のパネルの操作を受ける。on_action(kind, i, j): toggle（帯のボタンと ⌘⌥A）、row（i は行の番号）、
/// expand（i の行を開くか閉じる）、cell（i の行の j 番目のセル）、seen、close。
/// ⌘⌥A（Ctrl+Alt+A）は、どこに focus があっても受ける（Option で e.key が変わるので e.code で見る）。
extern "js" fn setup_agent_panel(
  on_action : (String, Int32, Int32) -> Unit,
) -> Unit =
  #|(on_action) => {
  #|  document.getElementById("agent-toggle").onclick = () => on_action("toggle", 0, 0);
  #|  window.addEventListener("keydown", (e) => {
  #|    if (e.code === "KeyA" && e.altKey && (e.metaKey || e.ctrlKey) && !e.shiftKey) {
  #|      e.preventDefault(); e.stopPropagation(); on_action("toggle", 0, 0);
  #|    }
  #|  }, true);
  #|  const p = document.getElementById("agent-changes");
  #|  p.addEventListener("click", (e) => {
  #|    const t = e.target.closest("[data-act]");
  #|    if (t) return on_action(t.dataset.act, Number(t.dataset.i), Number(t.dataset.j ?? 0));
  #|    if (e.target.closest("#agent-seen")) return on_action("seen", 0, 0);
  #|    if (e.target.closest(".close")) return on_action("close", 0, 0);
  #|  });
  #|  p.addEventListener("keydown", (e) => { if (e.key === "Escape") { e.preventDefault(); on_action("close", 0, 0); } });
  #|}

///|
/// エージェントの変更のパネルと帯のボタンを、AgentPanel::model の JSON のとおりに描く。focus なら見出しへ focus を移す。
extern "js" fn render_agent_panel(model : String, focus : Bool) -> Unit =
  #|(model, focus) => {
  #|  const m = JSON.parse(model);
  #|  const t = document.getElementById("agent-toggle");
  #|  const n = t.querySelector(".count");
  #|  n.hidden = !m.count;
  #|  n.textContent = m.count ? String(m.count) : "";
  #|  const name = m.count ? `エージェントの変更 ${m.count}件` : "エージェントの変更";
  #|  t.setAttribute("aria-label", name);
  #|  t.title = name + "（⌘⌥A）";
  #|  t.setAttribute("aria-expanded", String(m.open));
  #|  const p = document.getElementById("agent-changes");
  #|  document.body.classList.toggle("agent-open", m.open);
  #|  p.hidden = !m.open;
  #|  const list = document.getElementById("agent-list");
  #|  const seen = document.getElementById("agent-seen");
  #|  seen.hidden = !(m.state === "ok" && m.rows.length);
  #|  const msg = (cls, text) => { const d = document.createElement("p"); d.className = cls; d.textContent = text; return d; };
  #|  if (m.state === "loading") list.replaceChildren(msg("agent-empty", "読んでいる…"));
  #|  else if (m.state === "failed") { const d = msg("agent-error", m.error); d.setAttribute("role", "alert"); list.replaceChildren(d); }
  #|  else if (!m.rows.length) list.replaceChildren(msg("agent-empty", "見ていないエージェントの変更は無い"));
  #|  else {
  #|    // 描き直しで focus を失わないよう、focus のあったボタンの data を控えて戻す
  #|    const had = document.activeElement && list.contains(document.activeElement) ? document.activeElement.dataset : null;
  #|    const key = had ? `${had.act}/${had.i}/${had.j ?? ""}` : "";
  #|    const btn = (cls, act, i, j, kids) => {
  #|      const b = document.createElement("button");
  #|      b.type = "button"; b.className = cls; b.dataset.act = act; b.dataset.i = String(i);
  #|      if (j != null) b.dataset.j = String(j);
  #|      b.append(...kids); return b;
  #|    };
  #|    const span = (cls, text) => { const s = document.createElement("span"); s.className = cls; s.textContent = text; return s; };
  #|    const ul = document.createElement("ul");
  #|    ul.className = "agent-rows";
  #|    m.rows.forEach((r, i) => {
  #|      const li = document.createElement("li");
  #|      const head = document.createElement("div"); head.className = "agent-head";
  #|      head.append(btn("agent-row", "row", i, null, [span("agent-place", r.place), span("agent-what", r.what)]));
  #|      if (r.expandable) {
  #|        const x = btn("btn ghost icon agent-expand", "expand", i, null, []);
  #|        x.innerHTML = '<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg>';
  #|        x.setAttribute("aria-expanded", String(r.expanded));
  #|        x.setAttribute("aria-label", `${r.place} をセルごとに見る`);
  #|        head.append(x);
  #|      }
  #|      if (r.revertible) {
  #|        const u = btn("btn ghost agent-revert", "revert", i, null, ["元に戻す"]);
  #|        u.setAttribute("aria-label", `${r.place} を Claude が書く前に戻す`);
  #|        head.append(u);
  #|      }
  #|      li.append(head);
  #|      if (r.expanded) {
  #|        const sub = document.createElement("ul"); sub.className = "agent-cells";
  #|        r.cells.forEach((c, j) => {
  #|          const ci = document.createElement("li");
  #|          ci.append(btn("agent-cell", "cell", i, j, [span("agent-place", c.place), span("agent-what", c.what)]));
  #|          sub.append(ci);
  #|        });
  #|        if (r.more) { const mi = document.createElement("li"); mi.append(span("agent-more", `ほか ${r.more.toLocaleString("en-US")} セル`)); sub.append(mi); }
  #|        li.append(sub);
  #|      }
  #|      ul.append(li);
  #|    });
  #|    list.replaceChildren(ul);
  #|    if (key) { const [a, i, j] = key.split("/"); list.querySelector(`[data-act="${a}"][data-i="${i}"]${j ? `[data-j="${j}"]` : ""}`)?.focus(); }
  #|  }
  #|  if (focus && m.open) document.getElementById("agent-title").focus();
  #|}

///|
/// 書き込みで名乗る id。読み込むたびに作る。
extern "js" fn new_client_id() -> String = "() => crypto.randomUUID()"

///|
/// 線の幅 lw の枠。選んだセルに使う。
extern "js" fn stroke_rect(
  ctx : Ctx,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  color : String,
  lw : Double,
) -> Unit =
  #|(ctx, x, y, w, h, color, lw) => { ctx.strokeStyle = color; ctx.lineWidth = lw; ctx.strokeRect(x, y, w, h); }

///|
/// 打っている間の衝突の印（#clash）に文 text と全文 title を出す。text が空なら隠す。
extern "js" fn set_clash(text : String, title : String) -> Unit =
  #|(text, title) => { const el = document.getElementById("clash"); el.textContent = text; el.title = title; el.hidden = text === ""; }

///|
/// 数式バーの文字だけを書く。編集していない間、editor は空のまま置く（打った文字で中身を置き換えるため）。
extern "js" fn set_bar_text(text : String) -> Unit =
  #|(text) => { document.getElementById("input").value = text; window.__xcelFitBar?.(); }

///|
/// 選んでいるシートのタブへ focus を移す。
extern "js" fn focus_active_tab() -> Unit =
  #|() => document.querySelector('#tabs button[aria-selected="true"]')?.focus()

///|
/// 数式バーの文字の終わりにカーソルを置く。
extern "js" fn caret_to_end_in_bar() -> Unit =
  #|() => { const b = document.getElementById("input"); b.focus({ preventScroll: true }); b.setSelectionRange(b.value.length, b.value.length); }

///|
/// 格子の上のカーソル。"" は既定（見出しの境の上だけ col-resize か row-resize にする）。
extern "js" fn set_grid_cursor(cursor : String) -> Unit =
  #|(cursor) => { const s = document.getElementById("scroller"); if (s.style.cursor !== cursor) s.style.cursor = cursor; }

///|
/// editor と数式バーの文字の一部に色を付ける。textarea は文字に色を付けられないので、同じ位置に同じ書体で文字を描いた
/// 写し（.ref-mirror）を重ね、input の文字は透かす（カーソルと選んだ文字の地は input が描く）。
/// spans は `[[始まり, 終わり, 色], …]`（UTF-16 の位置）の JSON。空なら写しを隠し、input の文字を戻す。
extern "js" fn paint_input_spans(spans : String) -> Unit =
  #|(json) => {
  #|  const spans = JSON.parse(json);
  #|  for (const id of ["editor", "input"]) {
  #|    const el = document.getElementById(id);
  #|    let m = el.__mirror;
  #|    if (!m) {
  #|      m = document.createElement("div"); m.className = "ref-mirror"; m.setAttribute("aria-hidden", "true"); m.hidden = true;
  #|      el.after(m); el.__mirror = m;
  #|      // カーソルを矢印で動かしただけでも input は横にスクロールするので、選択が変わったときも合わせる
  #|      const sync = () => { m.scrollLeft = el.scrollLeft; m.scrollTop = el.scrollTop; };
  #|      el.addEventListener("scroll", sync);
  #|      document.addEventListener("selectionchange", () => requestAnimationFrame(sync));
  #|    }
  #|    if (spans.length === 0) {
  #|      if (!m.hidden) { m.hidden = true; el.classList.remove("ref-colored"); el.style.caretColor = ""; }
  #|      continue;
  #|    }
  #|    el.classList.remove("ref-colored");
  #|    const cs = getComputedStyle(el);
  #|    const base = cs.color;
  #|    el.style.caretColor = base;
  #|    el.classList.add("ref-colored");
  #|    // offsetLeft などは整数に丸めるので、editor の小数の位置とずれる。矩形の差で置く
  #|    const r = el.getBoundingClientRect(), p = (m.offsetParent || document.body).getBoundingClientRect();
  #|    const pb = m.offsetParent ? m.offsetParent.clientLeft : 0, pt = m.offsetParent ? m.offsetParent.clientTop : 0;
  #|    Object.assign(m.style, {
  #|      left: (r.left - p.left - pb) + "px", top: (r.top - p.top - pt) + "px", width: r.width + "px", height: r.height + "px",
  #|      font: cs.font, letterSpacing: cs.letterSpacing, color: base, zIndex: cs.zIndex,
  #|      padding: cs.padding, borderStyle: "solid", borderWidth: cs.borderWidth,
  #|      // 欄の行の高さに合わせる（textarea は 1 行でも複数行でも、line-height で行を置く）
  #|      lineHeight: cs.lineHeight,
  #|    });
  #|    const v = el.value;
  #|    m.textContent = "";
  #|    let at = 0;
  #|    for (const [s, e, color] of spans) {
  #|      if (s > at) m.append(v.slice(at, s));
  #|      const sp = document.createElement("span"); sp.style.color = color; sp.textContent = v.slice(s, e); m.append(sp);
  #|      at = e;
  #|    }
  #|    if (at < v.length) m.append(v.slice(at));
  #|    m.hidden = false;
  #|    m.scrollLeft = el.scrollLeft; m.scrollTop = el.scrollTop;
  #|  }
  #|}

///|
/// 打っている欄（数式バーに focus があれば数式バー、ほかは editor）の caret の位置（UTF-16）。
extern "js" fn input_caret() -> Int32 =
  #|() => {
  #|  const a = document.activeElement;
  #|  const el = a && a.id === "input" ? a : document.getElementById("editor");
  #|  return el.selectionStart ?? el.value.length;
  #|}

///|
/// editor と数式バーの文字を text にし、打っている欄の caret を caret に置く（input の知らせは出ない）。
extern "js" fn set_input_text_caret(text : String, caret : Int32) -> Unit =
  #|(text, caret) => {
  #|  const ed = document.getElementById("editor"), bar = document.getElementById("input");
  #|  ed.value = text; bar.value = text;
  #|  window.__xcelFitEditor?.();
  #|  const el = document.activeElement === bar ? bar : ed;
  #|  el.focus({ preventScroll: true });
  #|  el.setSelectionRange(caret, caret);
  #|}

///|
/// 次の格子の押しで、editor へ focus を移さない（setup_editing の mousedown が見る）。
extern "js" fn keep_focus_once() -> Unit = "() => { window.__xcelKeepFocus = true; }"

///|
/// 関数の名前の候補とヒントの面を作る。候補を押すと on_pick(番号)、caret が動くと on_caret を呼ぶ。
extern "js" fn setup_suggest(
  on_pick : (Int32) -> Unit,
  on_caret : () -> Unit,
) -> Unit =
  #|(on_pick, on_caret) => {
  #|  const pop = document.createElement("div");
  #|  pop.id = "fn-suggest"; pop.hidden = true;
  #|  const list = document.createElement("div"); list.className = "fn-list"; list.setAttribute("role", "listbox"); list.setAttribute("aria-label", "関数の候補");
  #|  const hint = document.createElement("div"); hint.className = "fn-hint";
  #|  pop.append(list, hint);
  #|  document.body.append(pop);
  #|  // 押しても editor から focus を外さない
  #|  pop.addEventListener("mousedown", (e) => e.preventDefault());
  #|  list.addEventListener("click", (e) => {
  #|    const b = e.target.closest("[data-k]"); if (b) on_pick(Number(b.dataset.k));
  #|  });
  #|  // editor と数式バーを、候補の一覧を持つ combobox として読み上げに伝える
  #|  for (const id of ["editor", "input"]) {
  #|    const el = document.getElementById(id);
  #|    el.setAttribute("role", "combobox"); el.setAttribute("aria-autocomplete", "list");
  #|    el.setAttribute("aria-controls", "fn-list"); el.setAttribute("aria-expanded", "false");
  #|  }
  #|  list.id = "fn-list";
  #|  window.__xcelSuggest = { pop, list, hint };
  #|  let last = -1;
  #|  document.addEventListener("selectionchange", () => {
  #|    const a = document.activeElement;
  #|    if (!a || (a.id !== "editor" && a.id !== "input")) return;
  #|    if (a.selectionStart !== last) { last = a.selectionStart; on_caret(); }
  #|  });
  #|}

///|
/// 候補とヒントの面を、打っている欄（数式バーに focus があれば数式バー、ほかは editor）の caret の下に出す（Excel と同じく
/// 打っている所の下）。下に入らなければ caret の行の上に出す。json が null なら閉じる。
extern "js" fn show_suggest(json : String) -> Unit =
  #|(json) => {
  #|  const s = window.__xcelSuggest; if (!s) return;
  #|  const d = JSON.parse(json);
  #|  const expand = (open, active) => {
  #|    for (const id of ["editor", "input"]) {
  #|      const el = document.getElementById(id);
  #|      el.setAttribute("aria-expanded", open ? "true" : "false");
  #|      if (active) el.setAttribute("aria-activedescendant", active); else el.removeAttribute("aria-activedescendant");
  #|    }
  #|  };
  #|  if (!d) { s.pop.hidden = true; expand(false, null); return; }
  #|  s.list.replaceChildren(...d.items.map((it, i) => {
  #|    const b = document.createElement("div");
  #|    b.className = "fn-item"; b.setAttribute("role", "option"); b.dataset.k = String(d.first + i); b.id = "fn-opt-" + (d.first + i);
  #|    b.setAttribute("aria-selected", it.active ? "true" : "false");
  #|    b.textContent = it.name;
  #|    return b;
  #|  }));
  #|  s.list.hidden = d.items.length === 0;
  #|  s.hint.replaceChildren(...d.hint.map(([t, bold]) => {
  #|    const e = document.createElement(bold ? "b" : "span"); e.textContent = t; return e;
  #|  }));
  #|  s.hint.hidden = d.hint.length === 0;
  #|  const a = document.activeElement;
  #|  const el = a && a.id === "input" ? a : document.getElementById("editor");
  #|  const r = el.getBoundingClientRect(), cs = getComputedStyle(el);
  #|  // caret の行と x。editor も数式バーも折り返さない textarea なので、caret の前の改行の数が行で、行の頭から caret までの
  #|  // 文字の幅が x になる。欄の中のスクロールを引き、見えている枠の中に収める
  #|  const ctx = (window.__xcelMeasure ??= document.createElement("canvas").getContext("2d"));
  #|  ctx.font = cs.font;
  #|  const before = el.value.slice(0, el.selectionStart ?? el.value.length).split("\n");
  #|  const fs = parseFloat(cs.fontSize);
  #|  const lh = parseFloat(cs.lineHeight) || fs * 1.2;
  #|  const inner = r.left + parseFloat(cs.borderLeftWidth) + parseFloat(cs.paddingLeft);
  #|  const cx = Math.min(r.right, Math.max(r.left, inner + ctx.measureText(before[before.length - 1]).width - el.scrollLeft));
  #|  const lineTop = r.top + parseFloat(cs.borderTopWidth) + parseFloat(cs.paddingTop) + (before.length - 1) * lh - el.scrollTop;
  #|  const top = Math.max(r.top, lineTop), bottom = Math.min(r.bottom, lineTop + lh);
  #|  // 1 行の欄は、行でなく欄の下の端に付ける（数式バーの枠に重ねない）
  #|  const multi = el.value.includes("\n");
  #|  const under = multi ? bottom : r.bottom, over = multi ? top : r.top;
  #|  // 幅は左端に置いて測る（右端の近くに置いたままだと、残りの幅に縮んで折り返す）
  #|  s.pop.style.left = "0px";
  #|  s.pop.hidden = false;
  #|  // 下に入らなければ上に出す。横は窓の中に収める
  #|  const ph = s.pop.offsetHeight, pw = s.pop.offsetWidth;
  #|  const below = under + 2 + ph <= window.innerHeight || over - 2 - ph < 0;
  #|  s.pop.style.flexDirection = below ? "column" : "column-reverse";
  #|  s.pop.style.top = (below ? under + 2 : over - 2 - ph) + "px";
  #|  s.pop.style.left = Math.max(0, Math.min(cx, window.innerWidth - pw - 4)) + "px";
  #|  const act = d.items.findIndex((it) => it.active);
  #|  expand(d.items.length > 0, act >= 0 ? "fn-opt-" + (d.first + act) : null);
  #|}

///|
/// 数式バーの右に、Google の書き出しの元の式を出す。空なら隠す。長くて切れた文字は title で全部見せる。
extern "js" fn set_google_source(text : String) -> Unit =
  #|(text) => { const el = document.getElementById("google-src"); el.textContent = text; el.title = text; el.hidden = text === ""; }

///|
/// 帯の保存のボタンを組む。押したら on_save。
extern "js" fn setup_save_button(on_save : () -> Unit) -> Unit =
  #|(on_save) => {
  #|  const b = document.getElementById("save");
  #|  // 押しても focus を取らない（格子の選択を残す）
  #|  b.addEventListener("mousedown", (e) => e.preventDefault());
  #|  b.addEventListener("click", () => { if (b.getAttribute("aria-disabled") !== "true") on_save(); });
  #|}

///|
/// 保存のボタンの文字と状態と、タブの題（file - xcel）。unsaved なら印を出し、題の頭に「● 」を付ける。
/// タブの題はここだけが組む。
extern "js" fn set_save_button(
  label : String,
  title : String,
  disabled : Bool,
  unsaved : Bool,
  busy : Bool,
  file : String,
) -> Unit =
  #|(label, title, disabled, unsaved, busy, file) => {
  #|  const b = document.getElementById("save");
  #|  b.querySelector(".label").textContent = label;
  #|  b.title = title;
  #|  b.setAttribute("aria-disabled", String(disabled));
  #|  b.setAttribute("aria-busy", String(busy));
  #|  b.classList.toggle("unsaved", unsaved);
  #|  // 印は見た目だけなので、名前にも入れる
  #|  b.setAttribute("aria-label", unsaved && !busy ? label + "（保存していない変更がある）" : label);
  #|  document.title = (unsaved ? "● " : "") + file + " - xcel";
  #|}

///|
/// 右のパネルが下から出るシートになる幅か（index.mbt の @media (max-width: 639px) と同じ）。
extern "js" fn narrow_screen() -> Bool =
  #|() => matchMedia("(max-width: 639px)").matches

///|
/// コメントのパネルを隠す。シートを開く前で中身を描けないとき（render_comments）だけに使う。
extern "js" fn hide_comment_panel() -> Unit =
  #|() => {
  #|  document.body.classList.remove("comments-open");
  #|  document.getElementById("comments").hidden = true;
  #|}
