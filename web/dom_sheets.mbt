///|
/// シートのタブ（#tabs）、「+」（#sheet-add）、タブのメニュー（#tab-menu）、削除の確認（#sheet-dialog）の DOM。
/// 何を送るかは sheets_ui.mbt が決める。ここはメニューの開閉と focus の移りだけを持つ。

///|
/// シートのタブを作り直す。左右の矢印、Home、End で移り、移った先をすぐ開く（WAI-ARIA のタブの自動の切り替え）。
/// active が -1 ならどのタブも選ばない。
/// on_sheet(kind, i): kind は rename（ダブルクリック、F2、メニュー）、delete（メニュー）、left と right（メニューの
/// 「左へ移す」「右へ移す」。端のタブでは aria-disabled で押せない）、undo と redo（タブの上の ⌘Z、⌘⇧Z、Ctrl+Y）。
/// on_move(i, slot): タブ i をドラッグして、タブの間の slot 番目（0 は最初のタブの前、タブの数は最後のタブの後）に落とした。
/// 5px より動かさずに離したら、ふつうの押しとして扱う。ドラッグの間は落とす所に縦の線（#tab-drop）を出し、Esc でやめる。
/// メニューは右クリックか、タブの上で Shift+F10 かコンテキストメニューのキーで開く。
extern "js" fn render_tabs(
  names : FixedArray[String],
  active : Int32,
  on_select : (Int32) -> Unit,
  on_sheet : (String, Int32) -> Unit,
  on_move : (Int32, Int32) -> Unit,
) -> Unit =
  #|(names, active, on_select, on_sheet, on_move) => {
  #|  const nav = document.getElementById("tabs");
  #|  const menu = document.getElementById("tab-menu");
  #|  const items = [...menu.querySelectorAll("[role=menuitem]")];
  #|  // メニューは 1 つを使い回す。開いたタブの番号と、閉じたときに focus を戻すタブを持つ
  #|  const closeMenu = (refocus) => {
  #|    if (menu.hidden) return;
  #|    menu.hidden = true;
  #|    const b = nav.children[Number(menu.dataset.tab)];
  #|    if (refocus && b) b.focus();
  #|  };
  #|  if (!menu.dataset.ready) {
  #|    menu.dataset.ready = "1";
  #|    items.forEach((x) => x.addEventListener("click", () => {
  #|      if (x.getAttribute("aria-disabled") === "true") return;
  #|      const i = Number(menu.dataset.tab);
  #|      // 名前の欄と確認の dialog が focus を持つので、タブへは戻さない。移したタブは、作り直した後に名前で focus を戻す
  #|      const moving = x.dataset.act === "left" || x.dataset.act === "right";
  #|      if (moving) nav.__focusName = nav.children[i]?.textContent;
  #|      closeMenu(moving);
  #|      menu.__on(x.dataset.act, i);
  #|    }));
  #|    // タブのドラッグ。押したタブの番号と位置を持ち、5px を超えて動いたらドラッグにする
  #|    const line = document.getElementById("tab-drop");
  #|    const slotAt = (x) => [...nav.children].filter((t) => { const r = t.getBoundingClientRect(); return r.left + r.width / 2 < x; }).length;
  #|    const endDrag = () => {
  #|      if (nav.__drag) nav.children[nav.__drag.i]?.removeAttribute("data-dragging");
  #|      nav.__drag = null; line.hidden = true; nav.classList.remove("dragging");
  #|    };
  #|    window.addEventListener("pointermove", (e) => {
  #|      const d = nav.__drag;
  #|      if (!d || e.pointerId !== d.id) return;
  #|      // 窓の外で離して pointerup が届かなかった。ボタンを押していない動きでは、ドラッグを続けない
  #|      if (e.buttons === 0) { endDrag(); return; }
  #|      if (!d.on && Math.abs(e.clientX - d.x) < 5) return;
  #|      d.on = true;
  #|      nav.classList.add("dragging");
  #|      // 動かしているタブを薄くし、線だけでなく何を動かしているかを見せる
  #|      nav.children[d.i]?.setAttribute("data-dragging", "");
  #|      d.slot = slotAt(e.clientX);
  #|      const tabs = [...nav.children], n = tabs.length, nr = nav.getBoundingClientRect();
  #|      const x = d.slot < n ? tabs[d.slot].getBoundingClientRect().left : tabs[n - 1].getBoundingClientRect().right;
  #|      line.style.left = (x - 1) + "px"; line.style.top = nr.top + "px"; line.style.height = nr.height + "px";
  #|      line.hidden = false;
  #|    });
  #|    window.addEventListener("pointerup", (e) => {
  #|      const d = nav.__drag;
  #|      if (!d || e.pointerId !== d.id) return;
  #|      endDrag();
  #|      if (!d.on) return;
  #|      // 離した後に届く click でシートを開かない
  #|      nav.__suppressClick = true;
  #|      setTimeout(() => { nav.__suppressClick = false; }, 0);
  #|      // 作り直した後、移したタブへ focus を戻す（同じ位置の別のタブに残さない）
  #|      nav.__focusName = nav.children[d.i]?.textContent;
  #|      nav.__onMove(d.i, d.slot);
  #|    });
  #|    window.addEventListener("pointercancel", () => endDrag());
  #|    window.addEventListener("keydown", (e) => { if (e.key === "Escape" && nav.__drag?.on) { e.preventDefault(); e.stopPropagation(); endDrag(); nav.__suppressClick = true; } }, true);
  #|    menu.addEventListener("keydown", (e) => {
  #|      const i = items.indexOf(document.activeElement);
  #|      if (e.key === "Escape" || e.key === "Tab") { e.preventDefault(); closeMenu(true); return; }
  #|      const to = { ArrowDown: i + 1, ArrowUp: i - 1, Home: 0, End: items.length - 1 }[e.key];
  #|      if (to === undefined) return;
  #|      e.preventDefault();
  #|      items[(to + items.length) % items.length].focus();
  #|    });
  #|    document.addEventListener("mousedown", (e) => { if (!menu.hidden && !menu.contains(e.target)) closeMenu(false); });
  #|    // マウスで開いたメニューは focus を持たないので、どこで押した Esc でも閉じる（格子の Esc より先に受ける）
  #|    window.addEventListener("keydown", (e) => { if (e.key === "Escape" && !menu.hidden) { e.preventDefault(); e.stopPropagation(); closeMenu(true); } }, true);
  #|  }
  #|  // 名前の欄を開いている間は作り直さず、閉じた後に最後の 1 回だけ作る（start_tab_rename）
  #|  if (nav.querySelector(".tab-rename")) {
  #|    nav.__pending = () => render_tabs_now();
  #|    return;
  #|  }
  #|  render_tabs_now();
  #|  function render_tabs_now() {
  #|  menu.__on = on_sheet;
  #|  nav.__onMove = on_move;
  #|  menu.hidden = true;
  #|  const openMenu = (i, x, y, byKey) => {
  #|    menu.dataset.tab = String(i);
  #|    // 端のタブは、その向きへ移せない
  #|    for (const x of items) {
  #|      const off = (x.dataset.act === "left" && i === 0) || (x.dataset.act === "right" && i === names.length - 1);
  #|      if (x.dataset.act === "left" || x.dataset.act === "right") x.setAttribute("aria-disabled", String(off));
  #|    }
  #|    menu.hidden = false;
  #|    // 画面の外へはみ出さないよう、右と下に寄せる
  #|    const r = menu.getBoundingClientRect();
  #|    menu.style.left = Math.max(0, Math.min(x, innerWidth - r.width - 4)) + "px";
  #|    menu.style.top = Math.max(0, Math.min(y, innerHeight - r.height - 4)) + "px";
  #|    if (byKey) items[0].focus();
  #|  };
  #|  // タブに focus があれば、作り直した後も同じ位置のタブへ戻す（名前を変えた後、矢印で続けて移れるように）
  #|  const refocus = [...nav.children].indexOf(document.activeElement);
  #|  nav.replaceChildren();
  #|  names.forEach((name, i) => {
  #|    const b = document.createElement("button");
  #|    b.type = "button"; b.role = "tab"; b.textContent = name; b.id = "tab-" + i;
  #|    b.setAttribute("aria-controls", "scroller");
  #|    b.setAttribute("aria-selected", String(i === active));
  #|    b.setAttribute("aria-haspopup", "menu");
  #|    b.setAttribute("aria-keyshortcuts", "F2 Shift+F10");
  #|    b.tabIndex = i === active || (active < 0 && i === 0) ? 0 : -1;
  #|    // マウスで押したら格子へ focus を移す（Excel と同じく、続けて打った文字は選んだセルに入る）。
  #|    // キー（Enter、Space。detail が 0）で押したら、作り直した同じタブへ focus を移す（矢印キーで続けて移れるように）
  #|    b.addEventListener("pointerdown", (e) => {
  #|      // Esc でやめたドラッグの後の click を抑えた印は、次に押したときに外す
  #|      nav.__suppressClick = false;
  #|      if (e.button !== 0 || e.detail > 1 || names.length < 2) return;
  #|      nav.__drag = { i, x: e.clientX, id: e.pointerId, on: false, slot: i };
  #|    });
  #|    b.addEventListener("click", (e) => {
  #|      if (e.detail > 1 || nav.__suppressClick) return;
  #|      on_select(i);
  #|      if (e.detail > 0) document.getElementById("editor").focus({ preventScroll: true });
  #|      else nav.children[i]?.focus();
  #|    });
  #|    // 1 回目の押しでシートを開くとタブを作り直すので、dblclick は別の要素に分かれて届かない。押した回数で見る
  #|    b.addEventListener("mousedown", (e) => { if (e.button === 0 && e.detail === 2) { e.preventDefault(); on_sheet("rename", i); } });
  #|    b.addEventListener("contextmenu", (e) => { e.preventDefault(); openMenu(i, e.clientX, e.clientY, true); });
  #|    b.addEventListener("keydown", (e) => {
  #|      if (e.key === "F2") { e.preventDefault(); on_sheet("rename", i); return; }
  #|      // ドラッグとメニューで移した後は focus がタブに残る。そのまま押した ⌘Z と ⌘⇧Z（Ctrl+Y）も、格子と同じ元に戻すへ回す
  #|      if (e.metaKey || e.ctrlKey) {
  #|        const k = e.key.toLowerCase();
  #|        if (k === "z") { e.preventDefault(); on_sheet(e.shiftKey ? "redo" : "undo", i); return; }
  #|        if (k === "y") { e.preventDefault(); on_sheet("redo", i); return; }
  #|      }
  #|      if (e.key === "ContextMenu" || (e.key === "F10" && e.shiftKey)) {
  #|        e.preventDefault();
  #|        const r = b.getBoundingClientRect();
  #|        openMenu(i, r.left, r.bottom, true);
  #|        return;
  #|      }
  #|      const n = names.length;
  #|      const to = e.key === "ArrowRight" ? (i + 1) % n : e.key === "ArrowLeft" ? (i + n - 1) % n
  #|        : e.key === "Home" ? 0 : e.key === "End" ? n - 1 : -1;
  #|      if (to < 0) return;
  #|      e.preventDefault(); on_select(to); nav.children[to].focus();
  #|    });
  #|    nav.appendChild(b);
  #|  });
  #|  document.getElementById("scroller").setAttribute("aria-labelledby", "tab-" + Math.max(active, 0));
  #|  nav.children[active]?.scrollIntoView({ block: "nearest", inline: "nearest" });
  #|  // メニューで移したタブは、移った先の同じ名前のタブへ focus を戻す（続けて移せるように）
  #|  const moved = nav.__focusName ? [...nav.children].find((t) => t.textContent === nav.__focusName) : null;
  #|  if (moved) { nav.__focusName = null; moved.focus(); }
  #|  else if (refocus >= 0) (nav.children[refocus] ?? nav.children[Math.max(active, 0)])?.focus();
  #|  }
  #|}

///|
/// 「+」を押したら on_add を呼ぶ。
extern "js" fn setup_sheet_add(on_add : () -> Unit) -> Unit =
  #|(on_add) => { document.getElementById("sheet-add").addEventListener("click", () => on_add()); }

///|
/// タブ i を名前の欄にして、text を入れて全部を選ぶ。Enter か、欄の外へ focus を移したら on_commit(打った名前, Enter か)。
/// Esc は元の名前のまま閉じる。欄を開いている間に届いたタブの作り直しは、閉じた後に行う（打っている名前を消さない）。
extern "js" fn start_tab_rename(
  i : Int32,
  text : String,
  on_commit : (String, Bool) -> Unit,
) -> Unit =
  #|(i, text, on_commit) => {
  #|  const b = document.getElementById("tabs").children[i];
  #|  if (!b) return;
  #|  const name = b.textContent;
  #|  const input = document.createElement("input");
  #|  input.className = "tab-rename"; input.value = text; input.setAttribute("aria-label", "シートの名前");
  #|  input.autocomplete = "off"; input.spellcheck = false;
  #|  let done = false;
  #|  const nav = document.getElementById("tabs");
  #|  const finish = (commit, by_enter) => {
  #|    if (done) return; done = true;
  #|    const v = input.value;
  #|    input.replaceWith(b);
  #|    const pending = nav.__pending; nav.__pending = null;
  #|    // Enter と Esc はキーで操作しているので、タブへ戻す（欄の外を押したときは、押した先に focus を残す）
  #|    if (!commit || by_enter) b.focus();
  #|    if (pending) pending();
  #|    if (commit) on_commit(v, by_enter);
  #|  };
  #|  input.addEventListener("keydown", (e) => {
  #|    if (e.isComposing || e.keyCode === 229) return;
  #|    if (e.key === "Enter") { e.preventDefault(); finish(true, true); }
  #|    else if (e.key === "Escape") { e.preventDefault(); finish(false, false); }
  #|    e.stopPropagation();
  #|  });
  #|  input.addEventListener("blur", () => finish(true, false));
  #|  b.replaceWith(input);
  #|  input.focus(); input.select();
  #|}

///|
/// タブ i のシート name を消すかを確かめる dialog を開き、「シートを削除」を押したら on_delete を呼ぶ。
/// やめたらタブ i へ、消したら格子へ focus を移す（消したタブは無くなる）。
extern "js" fn confirm_sheet_delete(
  i : Int32,
  name : String,
  on_delete : () -> Unit,
) -> Unit =
  #|(i, name, on_delete) => {
  #|  const d = document.getElementById("sheet-dialog");
  #|  document.getElementById("sheet-dialog-title").textContent = `シート「${name}」を削除する`;
  #|  document.getElementById("sheet-dialog-text").textContent =
  #|    "シートの値、式、書式が消え、ほかのシートからこのシートを指す式は #REF! になる。元に戻せない。";
  #|  d.returnValue = "";
  #|  d.addEventListener("close", () => {
  #|    const tab = document.getElementById("tabs").children[i];
  #|    if (d.returnValue === "delete") { on_delete(); document.getElementById("editor").focus({ preventScroll: true }); }
  #|    else if (tab) tab.focus();
  #|  }, { once: true });
  #|  d.showModal();
  #|}
