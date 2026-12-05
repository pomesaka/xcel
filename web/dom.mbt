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
  #|    // マウスで押したら格子へ focus を移す（Excel と同じく、続けて打った文字は選んだセルに入る）。
  #|    // キー（Enter、Space。detail が 0）で押したら、作り直した同じタブへ focus を移す（矢印キーで続けて移れるように）
  #|    b.addEventListener("click", (e) => {
  #|      on_select(i);
  #|      if (e.detail > 0) document.getElementById("editor").focus({ preventScroll: true });
  #|      else nav.children[i]?.focus();
  #|    });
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

///|
/// セルを直す操作の受け口をつなぐ。
/// - on_key(key, shift, cmd, from_bar): セルの editor か数式バーでキーを押した。true を返すと、ブラウザの既定の動きを止める。
///   日本語の変換の途中（isComposing）のキーは渡さない
/// - on_input(from_bar): editor か数式バーの文字が変わった（打った、変換を確定した）。もう一方へ同じ文字を写してから呼ぶ
/// - on_pointer(x, y, kind): 格子を押した。x、y は格子の左上からの CSS ピクセル。スクロールバーの上は渡さない。
///   kind は 0 押した、1 ダブルクリック、2 Shift を押しながら押した、3 押したまま動かした（ドラッグ）、4 離した、
///   5 押さずに格子の上で動かした
extern "js" fn setup_editing(
  on_key : (String, Bool, Bool, Bool) -> Bool,
  on_input : (Bool) -> Unit,
  on_pointer : (Double, Double, Int32) -> Unit,
) -> Unit =
  #|(on_key, on_input, on_pointer) => {
  #|  const ed = document.getElementById("editor"), bar = document.getElementById("input");
  #|  const sc = document.getElementById("scroller");
  #|  for (const [el, from_bar] of [[ed, false], [bar, true]]) {
  #|    el.addEventListener("keydown", (e) => {
  #|      if (e.isComposing || e.keyCode === 229) return;
  #|      if (on_key(e.key, e.shiftKey, e.metaKey || e.ctrlKey, from_bar)) e.preventDefault();
  #|    });
  #|    el.addEventListener("input", () => {
  #|      (from_bar ? ed : bar).value = el.value;
  #|      on_input(from_bar);
  #|    });
  #|    // 変換を始めた時点で編集に入り、editor をセルの上に見せる（打った文字が見える所に出る）
  #|    el.addEventListener("compositionstart", () => on_input(from_bar));
  #|  }
  #|  const at = (e) => {
  #|    const r = sc.getBoundingClientRect();
  #|    const x = e.clientX - r.left, y = e.clientY - r.top;
  #|    return x < sc.clientWidth && y < sc.clientHeight ? [x, y] : null;
  #|  };
  #|  let dragging = false;
  #|  const clamped = (e) => {
  #|    const r = sc.getBoundingClientRect();
  #|    return [Math.min(Math.max(e.clientX - r.left, 0), sc.clientWidth - 1), Math.min(Math.max(e.clientY - r.top, 0), sc.clientHeight - 1)];
  #|  };
  #|  const release = (e) => { if (!dragging) return; dragging = false; const p = clamped(e); on_pointer(p[0], p[1], 4); };
  #|  sc.addEventListener("mousedown", (e) => {
  #|    const p = at(e); if (!p || e.button !== 0) return;
  #|    // 押しても editor から focus を外さない（キーを受け続けるため）
  #|    e.preventDefault();
  #|    on_pointer(p[0], p[1], e.shiftKey ? 2 : 0);
  #|    dragging = true;
  #|    ed.focus({ preventScroll: true });
  #|  });
  #|  // 格子の外へ出ても範囲を広げ続け（見出しの境は大きさを変え続け）、どこで離しても終える
  #|  window.addEventListener("mousemove", (e) => {
  #|    if (!dragging) { const p = at(e); if (p) on_pointer(p[0], p[1], 5); return; }
  #|    // 窓の外で離した（mouseup が届かない）
  #|    if ((e.buttons & 1) === 0) { release(e); return; }
  #|    const p = clamped(e);
  #|    on_pointer(p[0], p[1], 3);
  #|  });
  #|  window.addEventListener("mouseup", release);
  #|  sc.addEventListener("dblclick", (e) => { const p = at(e); if (p) on_pointer(p[0], p[1], 1); });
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
  #|  ed.style.left = x + "px"; ed.style.top = `calc(var(--band-h) + ${y}px)`;
  #|  ed.style.minWidth = w + "px"; ed.style.height = h + "px";
  #|  ed.classList.toggle("editing", visible);
  #|  ed.setAttribute("aria-label", label);
  #|}

///|
/// editor と数式バーの文字を同じに書く。
extern "js" fn set_input_text(text : String) -> Unit =
  #|(text) => { document.getElementById("editor").value = text; document.getElementById("input").value = text; }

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
extern "js" fn post_json(
  url : String,
  token : String,
  body : String,
  done : (Int32, String) -> Unit,
) -> Unit =
  #|(url, token, body, done) => {
  #|  fetch(url, { method: "POST", headers: { "x-xcel-token": token, "content-type": "application/json" }, body })
  #|    .then(async (r) => [r.status, await r.text()], (e) => [0, String(e)])
  #|    .then(([s, t]) => done(s, t));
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
/// 数式バーの文字だけを書く。編集していない間、editor は空のまま置く（打った文字で中身を置き換えるため）。
extern "js" fn set_bar_text(text : String) -> Unit =
  #|(text) => { document.getElementById("input").value = text; }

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
