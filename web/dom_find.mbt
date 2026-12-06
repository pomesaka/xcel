///|
/// 検索と置換の面（#find）の DOM。開いているか、探す対象、区別の有無、数の文は render_find で MoonBit が決める。
/// 面は格子の右上に浮かべ、帯の高さを変えない（格子の位置をずらさない）。

///|
/// 面を組む。on_event(kind, arg): kind は query（探す文字を打った。打ち終わりを 150ms 待つ）、next、prev、close、
/// in（arg は values か formulas）、case、whole、mode（置換の行を出すか切り替える）、replace、replace_all、
/// undo と redo（面のボタンに focus があるときの ⌘Z と ⌘⇧Z。文字の欄の中ではブラウザの文字の取り消しに任せる）。
extern "js" fn setup_find(on_event : (String, String) -> Unit) -> Unit =
  #|(on_event) => {
  #|  const $ = (s) => document.getElementById(s);
  #|  const q = $("find-q"), w = $("find-with");
  #|  let typing = 0;
  #|  q.addEventListener("input", () => { clearTimeout(typing); typing = setTimeout(() => on_event("query", ""), 150); });
  #|  const keys = (e, enter) => {
  #|    if (e.isComposing || e.keyCode === 229) return;
  #|    const cmd = e.metaKey || e.ctrlKey;
  #|    if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); on_event("close", ""); return; }
  #|    if (cmd && !e.shiftKey && (e.key === "f" || e.key === "F")) { e.preventDefault(); q.focus(); q.select(); return; }
  #|    if (cmd && !e.shiftKey && (e.key === "h" || e.key === "H")) { e.preventDefault(); on_event("mode", ""); return; }
  #|    // 打ち終わりを待っている間に Enter を押したら、先に数え直してから進む（with_hits が同じ条件で 1 回にまとめる）
  #|    if (e.key === "Enter" && !cmd) { e.preventDefault(); clearTimeout(typing); enter(e.shiftKey); }
  #|  };
  #|  q.addEventListener("keydown", (e) => keys(e, (shift) => on_event(shift ? "prev" : "next", "")));
  #|  w.addEventListener("keydown", (e) => keys(e, () => on_event("replace", "")));
  #|  $("find").addEventListener("keydown", (e) => {
  #|    if (e.key === "Escape") { e.preventDefault(); on_event("close", ""); return; }
  #|    // 「すべて置換」を押した直後の ⌘Z は、置換を戻すつもりで押す。ボタンの上なら格子の元に戻すへ回す
  #|    if ((e.metaKey || e.ctrlKey) && e.target.tagName !== "INPUT") {
  #|      const k = e.key.toLowerCase();
  #|      if (k === "z") { e.preventDefault(); on_event(e.shiftKey ? "redo" : "undo", ""); }
  #|      else if (k === "y") { e.preventDefault(); on_event("redo", ""); }
  #|    }
  #|  });
  #|  $("find-next").addEventListener("click", () => on_event("next", ""));
  #|  $("find-prev").addEventListener("click", () => on_event("prev", ""));
  #|  $("find-close").addEventListener("click", () => on_event("close", ""));
  #|  $("find-mode").addEventListener("click", () => on_event("mode", ""));
  #|  $("find-case").addEventListener("click", () => on_event("case", ""));
  #|  $("find-whole").addEventListener("click", () => on_event("whole", ""));
  #|  $("find-replace").addEventListener("click", () => on_event("replace", ""));
  #|  $("find-replace-all").addEventListener("click", () => on_event("replace_all", ""));
  #|  for (const b of document.querySelectorAll("#find-in [data-in]")) {
  #|    // 押せないときは focus も動かさない（body へ落とさない）
  #|    b.addEventListener("mousedown", (e) => { if (b.getAttribute("aria-disabled") === "true") e.preventDefault(); });
  #|    b.addEventListener("click", () => { if (b.getAttribute("aria-disabled") !== "true") on_event("in", b.dataset.in); });
  #|  }
  #|}

///|
/// 面の状態を当てる。s は {open, replace, look_in, match_case, whole_cell, count, busy} の JSON。
extern "js" fn render_find(s : String) -> Unit =
  #|(s) => {
  #|  const v = JSON.parse(s), $ = (x) => document.getElementById(x);
  #|  $("find").hidden = !v.open;
  #|  $("find-replace-row").hidden = !v.replace;
  #|  $("find-mode").setAttribute("aria-expanded", String(v.replace));
  #|  $("find-mode").setAttribute("aria-label", v.replace ? "置換を閉じる" : "置換を出す");
  #|  for (const b of document.querySelectorAll("#find-in [data-in]")) {
  #|    b.setAttribute("aria-checked", String(b.dataset.in === v.look_in));
  #|    // 置換は数式バーの文字を書き換えるので、値（表示の文字）では探さない（Excel と同じ）
  #|    const off = v.replace && b.dataset.in === "values";
  #|    b.setAttribute("aria-disabled", String(off));
  #|    b.title = off ? "置換は式と入れた値で探す" : "";
  #|  }
  #|  $("find-case").setAttribute("aria-pressed", String(v.match_case));
  #|  $("find-whole").setAttribute("aria-pressed", String(v.whole_cell));
  #|  $("find-count").textContent = v.count;
  #|  $("find").setAttribute("aria-busy", String(v.busy));
  #|}

///|
extern "js" fn find_text() -> String =
  #|() => document.getElementById("find-q").value

///|
extern "js" fn find_with_text() -> String =
  #|() => document.getElementById("find-with").value

///|
/// 探す文字の欄に focus を移し、文字を選ぶ（続けて打つと置き換わる）。replace なら置換の欄に移す。
extern "js" fn focus_find(replace : Bool) -> Unit =
  #|(replace) => {
  #|  const q = document.getElementById("find-q"), w = document.getElementById("find-with");
  #|  const el = replace && q.value !== "" ? w : q;
  #|  el.focus(); el.select();
  #|}

///|
/// 選んだセル（格子の左上からの x、y、幅、高さ）が面に隠れるなら、面を格子の下の端へ移す。隠れなければ上の端へ戻す。
extern "js" fn dodge_find(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit =
  #|(x, y, w, h) => {
  #|  const f = document.getElementById("find"), sc = document.getElementById("scroller");
  #|  if (f.hidden) return;
  #|  const g = sc.getBoundingClientRect();
  #|  const cell = { l: g.left + x, t: g.top + y, r: g.left + x + w, b: g.top + y + h };
  #|  const hits = () => { const p = f.getBoundingClientRect(); return cell.l < p.right && cell.r > p.left && cell.t < p.bottom && cell.b > p.top; };
  #|  f.classList.remove("low");
  #|  if (hits()) f.classList.add("low");
  #|}
