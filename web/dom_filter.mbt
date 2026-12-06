///|
/// オートフィルターの ▼ のメニュー（#filter-menu）の DOM。何を出すかは MoonBit が JSON で渡し、押した結果は JSON で受ける。

///|
/// メニューを組む。on_event(kind, arg): kind は ok（arg は form の JSON）、clear、sort（arg は asc か desc）、cancel。
/// Esc とメニューの外の mousedown は cancel にする。
extern "js" fn setup_filter_menu(on_event : (String, String) -> Unit) -> Unit =
  #|(on_event) => {
  #|  const $ = (s) => document.getElementById(s), m = $("filter-menu");
  #|  const kind = () => m.querySelector('#filter-kind [aria-checked="true"]').dataset.kind;
  #|  const setKind = (k) => {
  #|    for (const b of m.querySelectorAll("#filter-kind [data-kind]")) b.setAttribute("aria-checked", String(b.dataset.kind === k));
  #|    $("filter-values").hidden = k !== "values"; $("filter-custom").hidden = k !== "custom";
  #|  };
  #|  m._setKind = setKind;
  #|  for (const b of m.querySelectorAll("#filter-kind [data-kind]")) b.addEventListener("click", () => setKind(b.dataset.kind));
  #|  for (const b of m.querySelectorAll("#filter-join [data-all]")) b.addEventListener("click", () => {
  #|    for (const x of m.querySelectorAll("#filter-join [data-all]")) x.setAttribute("aria-checked", String(x === b));
  #|  });
  #|  const boxes = () => [...$("filter-list").querySelectorAll("input[type=checkbox]")];
  #|  const syncAll = () => { const bs = boxes(), on = bs.filter((b) => b.checked).length;
  #|    $("filter-all").checked = on === bs.length; $("filter-all").indeterminate = on > 0 && on < bs.length; };
  #|  m._syncAll = syncAll;
  #|  // 一部に印があるときに押すと、全部に付ける（Excel の「すべて選択」と同じ。ブラウザの既定は全部を外す）
  #|  $("filter-all").addEventListener("change", () => {
  #|    const on = !boxes().every((b) => b.checked);
  #|    for (const b of boxes()) b.checked = on;
  #|    syncAll(); $("filter-error").textContent = "";
  #|  });
  #|  $("filter-list").addEventListener("change", () => { syncAll(); $("filter-error").textContent = ""; });
  #|  const form = () => JSON.stringify({
  #|    kind: kind(),
  #|    checked: boxes().filter((b) => !b.dataset.blank).map((b) => b.checked),
  #|    blank: (boxes().find((b) => b.dataset.blank) || { checked: null }).checked,
  #|    all: m.querySelector('#filter-join [aria-checked="true"]').dataset.all === "true",
  #|    conds: [[$("filter-op1").value, $("filter-v1").value], [$("filter-op2").value, $("filter-v2").value]],
  #|  });
  #|  $("filter-ok").addEventListener("click", () => on_event("ok", form()));
  #|  $("filter-clear").addEventListener("click", () => on_event("clear", ""));
  #|  $("filter-asc").addEventListener("click", () => on_event("sort", "asc"));
  #|  $("filter-desc").addEventListener("click", () => on_event("sort", "desc"));
  #|  $("filter-cancel").addEventListener("click", () => on_event("cancel", ""));
  #|  m.addEventListener("keydown", (e) => {
  #|    if (e.isComposing || e.keyCode === 229) return;
  #|    if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); on_event("cancel", ""); }
  #|    else if (e.key === "Tab") {
  #|      // focus をメニューの中で回す（dialog の外の帯やタブへ出さない）
  #|      const fs = [...m.querySelectorAll("button, input, select")].filter((x) => x.offsetParent !== null && !x.disabled);
  #|      const i = fs.indexOf(document.activeElement);
  #|      if (e.shiftKey && i <= 0) { e.preventDefault(); fs[fs.length - 1].focus(); }
  #|      else if (!e.shiftKey && i === fs.length - 1) { e.preventDefault(); fs[0].focus(); }
  #|    }
  #|    else if (e.key === "Enter" && e.target.tagName === "INPUT" && e.target.type !== "checkbox") { e.preventDefault(); on_event("ok", form()); }
  #|  });
  #|  document.addEventListener("mousedown", (e) => { if (!m.hidden && !m.contains(e.target)) on_event("cancel", ""); }, true);
  #|}

///|
/// メニューを開く。x、y は格子の左上からの ▼ の左下。s は
/// {title, kind: "values" | "custom", choices: [{text, checked}], blank: {checked} | null, all, conds: [[op, value], [op, value]]}。
extern "js" fn open_filter_menu(x : Double, y : Double, s : String) -> Unit =
  #|(x, y, s) => {
  #|  const v = JSON.parse(s), $ = (q) => document.getElementById(q), m = $("filter-menu");
  #|  m.setAttribute("aria-label", v.title);
  #|  const list = $("filter-list"); list.textContent = "";
  #|  const row = (text, checked, blank) => {
  #|    const l = document.createElement("label"), b = document.createElement("input"), t = document.createElement("span");
  #|    b.type = "checkbox"; b.checked = checked; if (blank) { b.dataset.blank = "1"; t.className = "filter-blank"; }
  #|    t.textContent = text; t.title = text; l.append(b, t); list.append(l);
  #|  };
  #|  for (const c of v.choices) row(c.text, c.checked, false);
  #|  if (v.blank) row("（空白）", v.blank.checked, true);
  #|  m._syncAll();
  #|  for (const b of m.querySelectorAll("#filter-join [data-all]")) b.setAttribute("aria-checked", String((b.dataset.all === "true") === v.all));
  #|  $("filter-op1").value = v.conds[0][0]; $("filter-v1").value = v.conds[0][1];
  #|  $("filter-op2").value = v.conds[1][0]; $("filter-v2").value = v.conds[1][1];
  #|  $("filter-error").textContent = "";
  #|  m._setKind(v.kind);
  #|  m.hidden = false;
  #|  const g = $("scroller").getBoundingClientRect(), r = m.getBoundingClientRect();
  #|  m.style.left = Math.max(8, Math.min(g.left + x, innerWidth - r.width - 8)) + "px";
  #|  m.style.top = Math.max(8, Math.min(g.top + y + 2, innerHeight - r.height - 8)) + "px";
  #|  (v.kind === "values" ? $("filter-all") : $("filter-v1")).focus();
  #|}

///|
extern "js" fn close_filter_menu() -> Unit =
  #|() => { document.getElementById("filter-menu").hidden = true; }

///|
extern "js" fn filter_menu_error(text : String) -> Unit =
  #|(text) => { document.getElementById("filter-error").textContent = text; }
