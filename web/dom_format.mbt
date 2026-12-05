///|
/// 書式の帯（#fmt）の DOM。ボタンの押した状態は render_format_bar で MoonBit が決める。
/// メニューの開閉と、帯の中の focus の移り（roving tabindex）は、書式の状態でなく focus の振る舞いなので、ここで持つ。

///|
/// 帯を組む。swatches は塗りの見本の [[名前, #RRGGBB], ...] の JSON。
/// on_action(kind, arg): kind は bold、fill（arg は #RRGGBB か none）、align（left、center、right）、num（表示の形式の文字）。
/// ボタンは押しても focus を取らない（格子の選択と、打っている文字を残す）。帯の上で Esc を押すと格子へ戻る。
extern "js" fn setup_format_bar(
  swatches : String,
  on_action : (String, String) -> Unit,
) -> Unit =
  #|(swatches, on_action) => {
  #|  const $ = (s, r = document) => r.querySelector(s);
  #|  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  #|  const fmt = $("#fmt"), tools = $("#fmt-tools");
  #|  const check = '<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg>';
  #|  $(".fmt-swatches").innerHTML = JSON.parse(swatches).map(([n, h]) => {
  #|    const v = parseInt(h.slice(1), 16), lum = (0.299 * (v >> 16) + 0.587 * ((v >> 8) & 255) + 0.114 * (v & 255)) / 255;
  #|    return `<button class="sw${lum < 0.55 ? " dark" : ""}" role="menuitemradio" aria-checked="false" aria-label="${n}" title="${n}" data-fill="${h}" type="button" tabindex="-1" style="--sw:${h}">${check}</button>`;
  #|  }).join("");
  #|  const disabled = () => $("#fmt-bold").getAttribute("aria-disabled") === "true";
  #|  const editor = () => $("#editor");
  #|  // 帯の上のボタン（Tab で止まるのは 1 つ）
  #|  const stops = () => $$("#fmt-bold, #fmt-fill, [data-align], #fmt-num", tools);
  #|  const rove = (b) => { stops().forEach((x) => x.tabIndex = x === b ? 0 : -1); b.focus(); };
  #|  let open = null; // 開いているメニューのボタン
  #|  let byKey = false; // キーで開いたか。項目を当てた後、キーで開いたなら focus をボタンへ戻す
  #|  const items = (btn) => $$("[role^=menuitem]", $("#" + btn.getAttribute("aria-controls")));
  #|  const close = (refocus) => {
  #|    if (!open) return;
  #|    const b = open; open = null;
  #|    b.setAttribute("aria-expanded", "false");
  #|    const m = $("#" + b.getAttribute("aria-controls")); m.hidden = true; m.classList.remove("to-start");
  #|    if (refocus) b.focus();
  #|  };
  #|  const show = (b, focusItem) => {
  #|    if (disabled()) return;
  #|    // マウスで閉じるときは focus を動かさない（格子の選択と打っている文字を残す）
  #|    if (open === b) { close(focusItem); return; }
  #|    close(false);
  #|    open = b; byKey = focusItem;
  #|    b.setAttribute("aria-expanded", "true");
  #|    const m = $("#" + b.getAttribute("aria-controls")); m.hidden = false;
  #|    // ボタンの右端に揃えると左に切れるときだけ、左端に揃える
  #|    if (m.getBoundingClientRect().left < 0) m.classList.add("to-start");
  #|    if (focusItem) { const list = items(b); (list.find((x) => x.getAttribute("aria-checked") === "true") || list[0]).focus(); }
  #|  };
  #|  const act = (kind, arg) => { if (!disabled()) on_action(kind, arg); };
  #|  // 押しても focus を動かさない
  #|  fmt.addEventListener("mousedown", (e) => { if (e.target.closest("button")) e.preventDefault(); });
  #|  $("#fmt-toggle").addEventListener("click", () => {
  #|    if (disabled()) return;
  #|    const on = !fmt.classList.contains("open");
  #|    fmt.classList.toggle("open", on);
  #|    $("#fmt-toggle").setAttribute("aria-expanded", String(on));
  #|  });
  #|  $("#fmt-bold").addEventListener("click", () => act("bold", ""));
  #|  $$("[data-align]", tools).forEach((b) => b.addEventListener("click", () => act("align", b.dataset.align)));
  #|  for (const id of ["#fmt-fill", "#fmt-num"]) {
  #|    const b = $(id);
  #|    b.addEventListener("click", (e) => show(b, e.detail === 0));
  #|    // 開いた後に同じ ↓ が帯の keydown へ上がって 1 つ先へ動かないよう、ここで止める
  #|    b.addEventListener("keydown", (e) => { if (e.key === "ArrowDown") { e.preventDefault(); e.stopPropagation(); show(b, true); } });
  #|  }
  #|  $$("[data-fill]", $("#fmt-fill-menu")).forEach((x) => x.addEventListener("click", () => { close(byKey); act("fill", x.dataset.fill); }));
  #|  $$("[data-num]", $("#fmt-num-menu")).forEach((x) => x.addEventListener("click", () => { close(byKey); act("num", x.dataset.num); }));
  #|  // メニューの中の矢印。塗りは見本が 4 列に並ぶので、上下で 4 つ動く（塗りなしは最初の段の上）
  #|  const menuKey = (e) => {
  #|    const list = items(open), i = list.indexOf(document.activeElement);
  #|    if (i < 0) return;
  #|    const fill = open.id === "fmt-fill";
  #|    const step = { ArrowDown: fill ? (i === 0 ? 1 : 4) : 1, ArrowUp: fill ? (i <= 4 ? -i : -4) : -1, ArrowRight: 1, ArrowLeft: -1 }[e.key];
  #|    if (e.key === "Escape" || e.key === "Tab") { e.preventDefault(); close(true); return; }
  #|    if (e.key === "Home" || e.key === "End") { e.preventDefault(); list[e.key === "Home" ? 0 : list.length - 1].focus(); return; }
  #|    if (step === undefined || (!fill && (e.key === "ArrowRight" || e.key === "ArrowLeft"))) return;
  #|    e.preventDefault();
  #|    list[Math.min(Math.max(i + step, 0), list.length - 1)].focus();
  #|  };
  #|  tools.addEventListener("keydown", (e) => {
  #|    if (open && open.parentElement.contains(document.activeElement) && document.activeElement !== open) { menuKey(e); return; }
  #|    const list = stops(), i = list.indexOf(document.activeElement);
  #|    if (e.key === "Escape") { e.preventDefault(); if (open) { close(true); return; } editor().focus({ preventScroll: true }); return; }
  #|    if (i < 0) return;
  #|    const to = { ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: list.length - 1 }[e.key];
  #|    if (to === undefined) return;
  #|    e.preventDefault(); close(false);
  #|    rove(list[(to + list.length) % list.length]);
  #|  });
  #|  // 帯の上で ⌘B（格子と数式バーのキーは setup_editing が受ける）
  #|  tools.addEventListener("keydown", (e) => {
  #|    if ((e.metaKey || e.ctrlKey) && !e.shiftKey && (e.key === "b" || e.key === "B")) { e.preventDefault(); act("bold", ""); }
  #|  });
  #|  document.addEventListener("mousedown", (e) => { if (open && !open.parentElement.contains(e.target)) close(false); });
  #|  // マウスで開いたメニューは focus が格子に残るので、帯の外で押した Esc でも閉じる（格子の Esc より先に受ける）
  #|  window.addEventListener("keydown", (e) => {
  #|    if (e.key === "Escape" && open && !fmt.contains(document.activeElement)) { e.preventDefault(); e.stopPropagation(); close(false); }
  #|  }, true);
  #|}

///|
/// 帯のボタンに、打つ先のセルの書式を写す。disabled はシートを開いていない間。
/// fill は #RRGGBB か ""（塗りなし）、align は left、center、right か ""（標準）。fill_label は塗りのボタンの読み上げの名前。
extern "js" fn render_format_bar(
  disabled : Bool,
  bold : Bool,
  fill : String,
  align : String,
  fill_label : String,
) -> Unit =
  #|(disabled, bold, fill, align, fill_label) => {
  #|  const $ = (s) => document.querySelector(s);
  #|  const $$ = (s) => [...document.querySelectorAll(s)];
  #|  $$("#fmt-tools .fmt-btn, #fmt-toggle").forEach((b) => b.setAttribute("aria-disabled", String(disabled)));
  #|  $("#fmt-bold").setAttribute("aria-pressed", String(bold));
  #|  const f = $("#fmt-fill");
  #|  f.dataset.fill = fill === "" ? "none" : "";
  #|  f.style.setProperty("--fmt-current", fill === "" ? "transparent" : fill);
  #|  f.setAttribute("aria-label", fill_label);
  #|  $$("#fmt-fill-menu [data-fill]").forEach((x) =>
  #|    x.setAttribute("aria-checked", String(x.dataset.fill.toUpperCase() === (fill === "" ? "NONE" : fill.toUpperCase()))));
  #|  $$("#fmt-tools [data-align]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.align === align)));
  #|}
