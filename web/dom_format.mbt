///|
/// 書式の帯（#fmt）の DOM。ボタンの押した状態は render_format_bar で MoonBit が決める。
/// メニューの開閉と、帯の中の focus の移り（roving tabindex）は、書式の状態でなく focus の振る舞いなので、ここで持つ。

///|
/// 帯を組む。swatches は塗りの見本の [[名前, #RRGGBB], ...]、borders は罫線のメニューの border_menu_json、
/// nums は表示の形式のメニューの num_fmt_menu_json。
/// on_action(kind, arg): kind は bold、fill（arg は #RRGGBB か none）、align（left、center、right）、valign（top、center、bottom）、
/// num（表示の形式の文字）、
/// decimals（up か down。format_action が受け、FormatAction にはしない）、border（arg は borders の 2 つ目）、
/// merge と unmerge、undo と redo、filter（arg は空）。
/// ボタンは押しても focus を取らない（格子の選択と、打っている文字を残す）。帯の上で Esc を押すと格子へ戻る。
extern "js" fn setup_format_bar(
  swatches : String,
  borders : String,
  nums : String,
  on_action : (String, String) -> Unit,
) -> Unit =
  #|(swatches, borders, nums, on_action) => {
  #|  const $ = (s, r = document) => r.querySelector(s);
  #|  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  #|  const fmt = $("#fmt"), tools = $("#fmt-tools");
  #|  const check = '<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg>';
  #|  $(".fmt-swatches").innerHTML = JSON.parse(swatches).map(([n, h]) => {
  #|    const v = parseInt(h.slice(1), 16), lum = (0.299 * (v >> 16) + 0.587 * ((v >> 8) & 255) + 0.114 * (v & 255)) / 255;
  #|    return `<button class="sw${lum < 0.55 ? " dark" : ""}" role="menuitemradio" aria-checked="false" aria-label="${n}" title="${n}" data-fill="${h}" type="button" tabindex="-1" style="--sw:${h}">${check}</button>`;
  #|  }).join("");
  #|  // 罫線の項目の絵。薄い点線の格子の上に、引く辺を描く（太い外枠は太く。罫線なしは格子だけ）
  #|  const sides = { bottom: ["M4 20h16"], top: ["M4 4h16"], left: ["M4 4v16"], right: ["M20 4v16"],
  #|    outside: ["M4 4h16v16H4z"], all: ["M4 4h16v16H4z", "M12 4v16", "M4 12h16"], none: [] };
  #|  $("#fmt-border-menu").innerHTML = JSON.parse(borders).map(([n, arg, op, thick]) => {
  #|    // 絵の無い操作は格子だけにする（メニュー全体を止めない）
  #|    const paths = (sides[op] || []).map((d) => `<path d="${d}" stroke-width="${thick ? 3.5 : 2}"/>`).join("");
  #|    return `<button class="fmt-item" role="menuitem" data-border="${arg}" type="button" tabindex="-1"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 4h16v16H4zM12 4v16M4 12h16" stroke-dasharray="2 2" stroke-width="1" opacity="0.5"/>${paths}</svg>${n}</button>`;
  #|  }).join("");
  #|  const esc = (t) => t.replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;");
  #|  $("#fmt-num-menu").innerHTML = JSON.parse(nums).map(([n, code, eg]) =>
  #|    `<button class="fmt-item" role="menuitemradio" aria-checked="false" data-num="${esc(code)}" type="button" tabindex="-1"><span>${esc(n)}</span><span class="fmt-eg">${esc(eg)}</span></button>`).join("");
  #|  const disabled = () => $("#fmt-bold").getAttribute("aria-disabled") === "true";
  #|  const editor = () => $("#editor");
  #|  // 帯の上のボタン（Tab で止まるのは 1 つ）
  #|  const stops = () => $$("#fmt-undo, #fmt-redo, #fmt-bold, #fmt-border, #fmt-fill, [data-align], [data-valign], #fmt-num, [data-decimals], [data-merge], #fmt-filter", tools);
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
  #|    // 書式を押せないブックでも、結合と解除に届くよう開く。止めるのはシートを開いていない間だけ
  #|    if ($("#fmt-toggle").getAttribute("aria-disabled") === "true") return;
  #|    const on = !fmt.classList.contains("open");
  #|    fmt.classList.toggle("open", on);
  #|    $("#fmt-toggle").setAttribute("aria-expanded", String(on));
  #|  });
  #|  $("#fmt-bold").addEventListener("click", () => act("bold", ""));
  #|  $$("[data-align]", tools).forEach((b) => b.addEventListener("click", () => act("align", b.dataset.align)));
  #|  $$("[data-valign]", tools).forEach((b) => b.addEventListener("click", () => act("valign", b.dataset.valign)));
  #|  $$("[data-decimals]", tools).forEach((b) => b.addEventListener("click", () => act("decimals", b.dataset.decimals)));
  #|  // 結合と解除、元に戻すとやり直すは書式でないので、styles.xml の無いブックでも押せる（data-own）。
  #|  // 押せるかはボタンごとに render_merge_buttons と render_band_buttons が決める
  #|  const own = (b, kind) => b.addEventListener("click", () => { if (b.getAttribute("aria-disabled") !== "true") on_action(kind, ""); });
  #|  $$("[data-merge]", tools).forEach((b) => own(b, b.dataset.merge));
  #|  own($("#fmt-undo"), "undo");
  #|  own($("#fmt-redo"), "redo");
  #|  own($("#fmt-filter"), "filter");
  #|  for (const id of ["#fmt-border", "#fmt-fill", "#fmt-num"]) {
  #|    const b = $(id);
  #|    b.addEventListener("click", (e) => show(b, e.detail === 0));
  #|    // 開いた後に同じ ↓ が帯の keydown へ上がって 1 つ先へ動かないよう、ここで止める
  #|    b.addEventListener("keydown", (e) => { if (e.key === "ArrowDown") { e.preventDefault(); e.stopPropagation(); show(b, true); } });
  #|  }
  #|  $$("[data-fill]", $("#fmt-fill-menu")).forEach((x) => x.addEventListener("click", () => { close(byKey); act("fill", x.dataset.fill); }));
  #|  $$("[data-num]", $("#fmt-num-menu")).forEach((x) => x.addEventListener("click", () => { close(byKey); act("num", x.dataset.num); }));
  #|  $$("[data-border]", $("#fmt-border-menu")).forEach((x) => x.addEventListener("click", () => { close(byKey); act("border", x.dataset.border); }));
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
  #|  // セルのメニューの「セルの書式…」（open_format_bar）。畳まれた帯は開き、書式の最初のボタン（太字）へ移る
  #|  fmt.addEventListener("xcel-open", () => {
  #|    if (getComputedStyle($("#fmt-toggle")).display !== "none") { fmt.classList.add("open"); $("#fmt-toggle").setAttribute("aria-expanded", "true"); }
  #|    rove($("#fmt-bold"));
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
/// 帯のボタンに、打つ先のセルの書式を写す。no_sheet はシートを開いていない間（狭い画面の「書式」も押せない）。
/// why が空でなければ、書式のボタンを押せなくし、title をその理由にする（data-own のボタンは、それぞれの render_* が決める）。
/// fill は #RRGGBB か ""（塗りなし）、align は left、center、right か ""（標準）、valign は top、center、bottom か ""（帯に無い揃え）。fill_label は塗りのボタンの読み上げの名前。
/// num は表示の形式の文字、num_name はメニューの項目の名前（項目に無い形式は ""。ボタンは「形式」と出す）。
extern "js" fn render_format_bar(
  no_sheet : Bool,
  why : String,
  bold : Bool,
  fill : String,
  align : String,
  valign : String,
  fill_label : String,
  num : String,
  num_name : String,
) -> Unit =
  #|(no_sheet, why, bold, fill, align, valign, fill_label, num, num_name) => {
  #|  const $ = (s) => document.querySelector(s);
  #|  const $$ = (s) => [...document.querySelectorAll(s)];
  #|  $("#fmt-toggle").setAttribute("aria-disabled", String(no_sheet));
  #|  $$("#fmt-tools .fmt-btn:not([data-own])").forEach((b) => {
  #|    b.setAttribute("aria-disabled", String(no_sheet || why !== ""));
  #|    if (b.dataset.title === undefined) b.dataset.title = b.title;
  #|    b.title = why !== "" ? why : b.dataset.title;
  #|  });
  #|  $("#fmt-bold").setAttribute("aria-pressed", String(bold));
  #|  const f = $("#fmt-fill");
  #|  f.dataset.fill = fill === "" ? "none" : "";
  #|  f.style.setProperty("--fmt-current", fill === "" ? "transparent" : fill);
  #|  f.setAttribute("aria-label", fill_label);
  #|  $$("#fmt-fill-menu [data-fill]").forEach((x) =>
  #|    x.setAttribute("aria-checked", String(x.dataset.fill.toUpperCase() === (fill === "" ? "NONE" : fill.toUpperCase()))));
  #|  $$("#fmt-tools [data-align]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.align === align)));
  #|  $$("#fmt-tools [data-valign]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.valign === valign)));
  #|  const nb = $("#fmt-num");
  #|  nb.querySelector(".fmt-num-name").textContent = num_name === "" ? "形式" : num_name;
  #|  nb.setAttribute("aria-label", num_name === "" ? "表示の形式" : `表示の形式、今は${num_name}`);
  #|  $$("#fmt-num-menu [data-num]").forEach((x) => x.setAttribute("aria-checked", String(x.dataset.num === num)));
  #|}

///|
/// 帯の「結合」と「解除」を押せるかを写す。merge_title は「結合」の title（押せない理由か、押したときの結果）。
extern "js" fn render_merge_buttons(
  can_merge : Bool,
  can_unmerge : Bool,
  merge_title : String,
) -> Unit =
  #|(can_merge, can_unmerge, merge_title) => {
  #|  const m = document.getElementById("fmt-merge");
  #|  m.setAttribute("aria-disabled", String(!can_merge));
  #|  m.title = merge_title;
  #|  document.getElementById("fmt-unmerge").setAttribute("aria-disabled", String(!can_unmerge));
  #|}

///|
/// 帯の「元に戻す」と「やり直す」を押せるか、「フィルター」を押せるか（シートを開いているか）と押した状態（付いているか）を写す。
extern "js" fn render_band_buttons(
  can_undo : Bool,
  can_redo : Bool,
  has_sheet : Bool,
  filtered : Bool,
) -> Unit =
  #|(can_undo, can_redo, has_sheet, filtered) => {
  #|  document.getElementById("fmt-undo").setAttribute("aria-disabled", String(!can_undo));
  #|  document.getElementById("fmt-redo").setAttribute("aria-disabled", String(!can_redo));
  #|  const f = document.getElementById("fmt-filter");
  #|  f.setAttribute("aria-disabled", String(!has_sheet));
  #|  f.setAttribute("aria-pressed", String(filtered));
  #|  f.title = filtered ? "フィルターを外す（⌘⇧L）" : "フィルターを付ける（⌘⇧L）";
  #|}
