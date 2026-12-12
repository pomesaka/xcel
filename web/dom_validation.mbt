///|
/// 入力規則の ▼（#dd-btn）、選択肢の一覧（#dd-list）、規則に合わない値の dialog（#rule-dialog）の DOM。
/// 何を出し、何を書くかは validation_ui.mbt が決める。

///|
/// 選んだセルの右に ▼ を置く（x, y はセルの右上、h はセルの高さ。格子の左上からの CSS ピクセル）。visible が偽なら隠し、一覧も閉じる。
/// 幅は control.mbt の dropdown_w（16px）。行の高さに合わせて縦に伸ばし、幅は保つ（隣の列のセルを隠しすぎないため）。
/// Alt+↓ でも一覧を開く（Excel と同じ）。on_open は押したときに呼ぶ。
extern "js" fn place_dropdown(
  x : Double,
  y : Double,
  h : Double,
  visible : Bool,
  on_open : () -> Unit,
) -> Unit =
  #|(x, y, h, visible, on_open) => {
  #|  const b = document.getElementById("dd-btn");
  #|  b.__open = on_open;
  #|  if (!b.dataset.ready) {
  #|    b.dataset.ready = "1";
  #|    // 押しても editor から focus を外さない（続けて打った文字を選んだセルに入れる）
  #|    b.addEventListener("mousedown", (e) => e.preventDefault());
  #|    b.addEventListener("click", () => b.__open());
  #|    window.addEventListener("keydown", (e) => {
  #|      if (e.altKey && e.key === "ArrowDown" && !b.hidden && document.activeElement?.id === "editor"
  #|          && !document.getElementById("editor").classList.contains("editing")) {
  #|        e.preventDefault(); e.stopPropagation(); b.__open();
  #|      }
  #|    }, true);
  #|  }
  #|  if (!visible) {
  #|    b.hidden = true;
  #|    const list = document.getElementById("dd-list");
  #|    // 開いていた一覧を閉じるときは、一覧にあった focus を editor へ戻す（続けて打った文字を格子で受ける）
  #|    if (!list.hidden) { list.hidden = true; b.setAttribute("aria-expanded", "false"); if (list.contains(document.activeElement)) document.getElementById("editor").focus({ preventScroll: true }); }
  #|    return;
  #|  }
  #|  b.style.left = x + "px"; b.style.top = `calc(var(--band-h) + ${y}px)`;
  #|  b.style.width = "16px"; b.style.height = h + "px";
  #|  b.hidden = false;
  #|}

///|
/// ▼ の下に選択肢の一覧を開く。selected は今の値の位置（無ければ -1）。上下の矢印、Home、End で移り、
/// Enter か押すと on_choose(i) を呼んで閉じる。Esc と一覧の外を押すと何も選ばずに閉じる。閉じたら editor へ focus を戻す。
extern "js" fn show_dropdown_list(
  texts : FixedArray[String],
  selected : Int32,
  on_choose : (Int32) -> Unit,
) -> Unit =
  #|(texts, selected, on_choose) => {
  #|  const b = document.getElementById("dd-btn");
  #|  const list = document.getElementById("dd-list");
  #|  const ed = document.getElementById("editor");
  #|  const close = () => {
  #|    if (list.hidden) return;
  #|    list.hidden = true; b.setAttribute("aria-expanded", "false");
  #|    ed.focus({ preventScroll: true });
  #|  };
  #|  if (!list.dataset.ready) {
  #|    list.dataset.ready = "1";
  #|    list.addEventListener("keydown", (e) => {
  #|      const items = [...list.children];
  #|      const i = items.indexOf(document.activeElement);
  #|      if (e.key === "Escape" || e.key === "Tab") { e.preventDefault(); e.stopPropagation(); list.__close(); return; }
  #|      if (e.key === "Enter" || e.key === " ") { e.preventDefault(); if (i >= 0) list.__choose(i); return; }
  #|      const to = { ArrowDown: Math.min(i + 1, items.length - 1), ArrowUp: Math.max(i - 1, 0), Home: 0, End: items.length - 1 }[e.key];
  #|      if (to === undefined) return;
  #|      e.preventDefault();
  #|      items[to]?.focus();
  #|    });
  #|    document.addEventListener("mousedown", (e) => {
  #|      if (!list.hidden && !list.contains(e.target) && !b.contains(e.target)) list.__close();
  #|    });
  #|  }
  #|  list.__close = close;
  #|  list.__choose = (i) => { close(); on_choose(i); };
  #|  list.replaceChildren();
  #|  if (texts.length === 0) {
  #|    const p = document.createElement("div");
  #|    p.className = "dd-empty"; p.textContent = "選択肢が無い";
  #|    list.append(p);
  #|  }
  #|  texts.forEach((t, i) => {
  #|    const o = document.createElement("div");
  #|    o.className = "dd-item"; o.role = "option"; o.tabIndex = -1; o.id = "dd-opt-" + i;
  #|    // 空の文字の選択肢も、押せる高さを保つ
  #|    o.textContent = t === "" ? " " : t;
  #|    o.setAttribute("aria-selected", String(i === selected));
  #|    o.addEventListener("mousedown", (e) => e.preventDefault());
  #|    o.addEventListener("click", () => list.__choose(i));
  #|    list.append(o);
  #|  });
  #|  const r = b.getBoundingClientRect();
  #|  list.hidden = false; b.setAttribute("aria-expanded", "true");
  #|  // セルの左端に揃えたいが、▼ の位置しか知らないので、▼ の右端から左へ広げる。画面の外へはみ出さないよう寄せる
  #|  const lr = list.getBoundingClientRect();
  #|  list.style.left = Math.max(0, Math.min(r.right - lr.width, innerWidth - lr.width - 4)) + "px";
  #|  const below = r.bottom + 2;
  #|  list.style.top = (below + lr.height <= innerHeight ? below : Math.max(0, r.top - lr.height - 2)) + "px";
  #|  const first = list.children[Math.max(selected, 0)];
  #|  if (first && first.role === "option") first.focus(); else list.focus();
  #|}

///|
/// 規則に合わない値の dialog を開く。labels のボタンを左から並べ、先頭に focus を置く。
/// 押したボタンの位置で on_answer を呼ぶ。Esc は -1。閉じたら editor へ focus を戻す。
/// 開いている間に呼ばない（1 つの #rule-dialog を使い回すので、前の断りのボタンが置き換わる）。順は Checks が持つ。
extern "js" fn show_refusal(
  title : String,
  text : String,
  labels : FixedArray[String],
  on_answer : (Int32) -> Unit,
) -> Unit =
  #|(title, text, labels, on_answer) => {
  #|  const d = document.getElementById("rule-dialog");
  #|  document.getElementById("rule-dialog-title").textContent = title;
  #|  document.getElementById("rule-dialog-text").textContent = text;
  #|  const actions = document.getElementById("rule-dialog-actions");
  #|  actions.replaceChildren();
  #|  labels.forEach((l, i) => {
  #|    const b = document.createElement("button");
  #|    b.className = "btn " + (i === 0 ? "primary" : "secondary");
  #|    b.value = String(i); b.textContent = l;
  #|    actions.append(b);
  #|  });
  #|  d.returnValue = "";
  #|  d.addEventListener("close", () => {
  #|    const i = d.returnValue === "" ? -1 : Number(d.returnValue);
  #|    // マウスで答えると、close の中の focus() だけでは editor が文字を受けない（Chromium で、keydown は届くが input が出ない）。
  #|    // 一度外してから focus し直す
  #|    const ed = document.getElementById("editor");
  #|    ed.blur(); ed.focus({ preventScroll: true });
  #|    on_answer(i);
  #|  }, { once: true });
  #|  d.showModal();
  #|  actions.firstChild?.focus();
  #|}

///|
/// editor の文字を全部選ぶ（再試行で編集に戻ったとき。Excel と同じく、打ち直しやすくする）。
extern "js" fn select_editor_text() -> Unit =
  #|() => { const ed = document.getElementById("editor"); ed.focus({ preventScroll: true }); ed.select(); }

///|
/// Refusal を dialog に出し、押した答えで on_answer を呼ぶ。Esc はキャンセル（Discard）。
/// ほかの断りの dialog が開いていれば、その答えの後に順に開く（Checks::asked）。
fn ask_refusal(
  app : App,
  r : Refusal,
  typed : Typed,
  on_answer : (RefusalAnswer) -> Unit,
) -> Unit {
  if app.checks.asked(r, typed, on_answer) {
    open_refusal(app, r, typed, on_answer)
  }
}

///|
/// 断りの dialog を開く。どのセルに何を打った断りかの見出しは、開く時点のシートで組む（積んでいる間にシートを移ることがある）。
fn open_refusal(
  app : App,
  r : Refusal,
  typed : Typed,
  on_answer : (RefusalAnswer) -> Unit,
) -> Unit {
  let shown = r.about(typed, app.sheet.map(sv => sv.name))
  show_refusal(
    shown.title,
    shown.text,
    FixedArray::from_array(r.buttons.map(b => b.0)),
    fn(i) {
      match r.buttons.get(i) {
        Some((_, a)) => on_answer(a)
        None => on_answer(Discard)
      }
      if app.checks.answered() is Some((next, t, f)) {
        open_refusal(app, next, t, f)
      }
    },
  )
}
