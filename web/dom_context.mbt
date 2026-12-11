///|
/// 右クリックのメニュー（#line-menu）と、高さと幅を打つ dialog（#size-dialog）の DOM。項目は MoonBit が JSON で渡す。

///|
/// 格子の右クリックを受ける。on_context(x, y) の x、y は格子の左上からの CSS ピクセル。真を返せばメニューを開いた。
/// on_item(act) はメニューの項目を押した（DOM はその前に閉じる）。Esc、Tab、メニューの外の mousedown で閉じたら on_close。
extern "js" fn setup_context_menu(
  on_context : (Double, Double, Double, Double) -> Unit,
  on_item : (String) -> Unit,
  on_close : () -> Unit,
) -> Unit =
  #|(on_context, on_item, on_close) => {
  #|  const sc = document.getElementById("scroller"), m = document.getElementById("line-menu");
  #|  const context = (e) => {
  #|    const r = sc.getBoundingClientRect();
  #|    const x = e.clientX - r.left, y = e.clientY - r.top;
  #|    if (x >= sc.clientWidth || y >= sc.clientHeight) return;
  #|    e.preventDefault();
  #|    on_context(x, y, e.clientX, e.clientY);
  #|  };
  #|  sc.addEventListener("contextmenu", context);
  #|  // 打っていないのに editor が受けた右クリック（setup_editing の is_typing と同じ）は、格子の右クリックとして扱う
  #|  document.getElementById("editor").addEventListener("contextmenu", (e) => { if (window.__xcelIsTyping && !window.__xcelIsTyping()) context(e); });
  #|  const close = () => { m.hidden = true; document.getElementById("editor").focus({ preventScroll: true }); };
  #|  const dismiss = () => { close(); on_close(); };
  #|  m.addEventListener("click", (e) => { const b = e.target.closest("[data-act]"); if (b) { close(); on_item(b.dataset.act); } });
  #|  m.addEventListener("keydown", (e) => {
  #|    const items = [...m.querySelectorAll("[data-act]")], i = items.indexOf(document.activeElement);
  #|    if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); dismiss(); }
  #|    else if (e.key === "ArrowDown") { e.preventDefault(); items[(i + 1) % items.length].focus(); }
  #|    else if (e.key === "ArrowUp") { e.preventDefault(); items[(i - 1 + items.length) % items.length].focus(); }
  #|    else if (e.key === "Tab") { e.preventDefault(); dismiss(); }
  #|  });
  #|  document.addEventListener("mousedown", (e) => { if (!m.hidden && !m.contains(e.target)) { m.hidden = true; on_close(); } }, true);
  #|}

///|
/// メニューを画面の座標 (cx, cy) に開く。items は [[act, 見出し, キー, 危ないか, 前に区切り線を引くか], ...] の JSON、
/// label はメニューの名前。最初の項目に focus を移す。
extern "js" fn open_line_menu(
  cx : Double,
  cy : Double,
  label : String,
  items : String,
) -> Unit =
  #|(cx, cy, label, items) => {
  #|  const m = document.getElementById("line-menu");
  #|  m.textContent = "";
  #|  m.setAttribute("aria-label", label);
  #|  m.classList.toggle("fmt-list", JSON.parse(items).some((x) => x[2] !== ""));
  #|  for (const [act, text, key, danger, sep] of JSON.parse(items)) {
  #|    if (sep && m.firstChild) { const hr = document.createElement("hr"); hr.className = "menu-sep"; m.append(hr); }
  #|    const b = document.createElement("button");
  #|    b.type = "button"; b.className = "fmt-item" + (danger ? " danger" : ""); b.setAttribute("role", "menuitem");
  #|    b.tabIndex = -1; b.dataset.act = act;
  #|    const t = document.createElement("span"); t.textContent = text; b.append(t);
  #|    if (key !== "") {
  #|      const k = document.createElement("span"); k.className = "fmt-eg"; k.textContent = key; b.append(k);
  #|      b.setAttribute("aria-keyshortcuts", key.startsWith("⌘") ? `Meta+${key.slice(1)} Control+${key.slice(1)}` : key);
  #|    }
  #|    m.append(b);
  #|  }
  #|  m.hidden = false;
  #|  const r = m.getBoundingClientRect();
  #|  m.style.left = Math.max(8, Math.min(cx, innerWidth - r.width - 8)) + "px";
  #|  m.style.top = Math.max(8, Math.min(cy, innerHeight - r.height - 8)) + "px";
  #|  m.querySelector("[data-act]").focus();
  #|}

///|
/// 書式の帯を開き（狭い幅では畳まれている）、最初のボタンに focus を移す。セルのメニューの「セルの書式…」。
/// 帯の開閉と focus の移りは setup_format_bar が持つので、event で頼む。
extern "js" fn open_format_bar() -> Unit =
  #|() => document.getElementById("fmt").dispatchEvent(new Event("xcel-open"))

///|
/// 高さか幅を打つ dialog を開く。value は今の大きさ。「変える」なら on_ok(打った文字)。閉じたら格子へ focus を戻す。
extern "js" fn ask_line_size(
  title : String,
  unit : String,
  value : String,
  on_ok : (String) -> Unit,
) -> Unit =
  #|(title, unit, value, on_ok) => {
  #|  const d = document.getElementById("size-dialog"), v = document.getElementById("size-dialog-value");
  #|  document.getElementById("size-dialog-title").textContent = title;
  #|  document.getElementById("size-dialog-unit").textContent = unit;
  #|  v.value = value;
  #|  d.returnValue = "";
  #|  // Enter は「変える」にする（form の最初の送信ボタンは「やめる」なので、既定では閉じるだけになる）
  #|  v.onkeydown = (e) => { if (e.key === "Enter" && !e.isComposing) { e.preventDefault(); d.close("ok"); } };
  #|  d.addEventListener("close", () => {
  #|    document.getElementById("editor").focus({ preventScroll: true });
  #|    if (d.returnValue === "ok") on_ok(v.value);
  #|  }, { once: true });
  #|  d.showModal();
  #|  v.focus(); v.select();
  #|}

///|
/// 右クリックのメニューを、項目を押さずに閉じる（ほかのメニューを開くとき）。
extern "js" fn hide_line_menu() -> Unit =
  #|() => { document.getElementById("line-menu").hidden = true; }
