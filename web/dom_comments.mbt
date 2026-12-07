///|
/// コメントのパネルの DOM。ui-design の案（格子の右に並ぶパネル）のモックの描き方を写した。
/// 状態は持たず、comment_panel.mbt の model の JSON のとおりに組み、操作は on_action(kind, arg) で返す。

///|
/// 今日の日付（手元の時刻の YYYY-MM-DD）。
extern "js" fn today_iso() -> String =
  #|() => { const d = new Date(), p = (n) => String(n).padStart(2, "0"); return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`; }

///|
/// 支援技術に読み上げる。assertive は、届いていない、送れなかったなど、すぐ伝えること。
extern "js" fn announce(text : String, assertive : Bool) -> Unit =
  #|(text, assertive) => {
  #|  const el = document.getElementById(assertive ? "live-assertive" : "live-polite");
  #|  el.textContent = ""; setTimeout(() => { el.textContent = text; }, 30);
  #|}

///|
/// 格子の上で使う、テーマの色の token（--info など）の値。格子は明暗で変えないので、#scroller に付けた
/// data-theme="luma-light" の値を読み、1 回読んだら覚える。
extern "js" fn grid_theme_color(name : String) -> String =
  #|(name) => {
  #|  const c = (window.__xcelGridColors ??= {});
  #|  return c[name] ??= getComputedStyle(document.getElementById("scroller")).getPropertyValue(name).trim() || "#000000";
  #|}

///|
/// セルの右上の角 (x, y) から左と下へ size の三角。xlsx のメモの印。
extern "js" fn fill_corner(
  ctx : Ctx,
  x : Double,
  y : Double,
  size : Double,
  color : String,
) -> Unit =
  #|(ctx, x, y, size, color) => {
  #|  ctx.beginPath(); ctx.moveTo(x - size, y + 0.5); ctx.lineTo(x - 0.5, y + 0.5); ctx.lineTo(x - 0.5, y + size); ctx.closePath();
  #|  ctx.fillStyle = color; ctx.fill();
  #|}

///|
/// セルの左上の角 (x, y) に、xcel のコメントの印（角を中心にした、横に長い 4 分の 1 の楕円）。h はセルの高さ、hollow は白抜き（返事待ち）。
/// 右上の三角は xlsx のメモの印（Excel と同じ）なので、形で分ける。
extern "js" fn fill_comment_corner(
  ctx : Ctx,
  x : Double,
  y : Double,
  h : Double,
  color : String,
  hollow : Bool,
) -> Unit =
  #|(ctx, x, y, h, color, hollow) => {
  #|  // 文字は下揃えでベースラインがセルの上から h - 5、11px の字の頭はおよそ h - 14。半径をそこまでにして、
  #|  // 左揃えの文字の頭に掛けない（既定の 20px の行で 6px。低い行では 3px まで縮める）
  #|  const r = Math.min(6, Math.max(3, h - 14));
  #|  // 文字の頭より上なら横へ伸ばしても文字に掛からないので、横に長い 4 分の 1 の楕円にして目に付く大きさにする
  #|  ctx.beginPath(); ctx.moveTo(x, y); ctx.ellipse(x, y, r * 1.7, r, 0, 0, Math.PI / 2); ctx.closePath();
  #|  if (hollow) { ctx.fillStyle = "#ffffff"; ctx.fill(); ctx.strokeStyle = color; ctx.lineWidth = 1.5; ctx.stroke(); }
  #|  else { ctx.fillStyle = color; ctx.fill(); }
  #|}

///|
/// xlsx のメモの札。s は render_note の JSON（note、格子の左上からのセルの x、y、w、h）で、空なら隠す。
/// 中身だけを作り直し、置くのは place_note_card が決める。
extern "js" fn show_note_card(s : String) -> Unit =
  #|(s) => {
  #|  const card = document.getElementById("note-card");
  #|  if (!s) { card.hidden = true; return; }
  #|  const v = JSON.parse(s);
  #|  card.textContent = "";
  #|  const head = document.createElement("p"); head.className = "note-kind";
  #|  head.textContent = v.note.kind === "thread" ? "Excel のコメント" : "Excel のメモ";
  #|  card.append(head);
  #|  v.note.entries.forEach((e, i) => {
  #|    const item = document.createElement("div"); item.className = i > 0 ? "note-entry reply" : "note-entry";
  #|    const who = document.createElement("p"); who.className = "note-who";
  #|    who.textContent = (e.author || "名前なし") + (e.at ? "  " + e.at.slice(0, 16).replace("T", " ") : "");
  #|    const text = document.createElement("p"); text.className = "note-text"; text.textContent = e.text;
  #|    item.append(who, text); card.append(item);
  #|  });
  #|  const foot = document.createElement("p"); foot.className = "note-foot";
  #|  foot.textContent = "xlsx に入っているメモ。xcel では直せない";
  #|  card.append(foot);
  #|  card.hidden = false;
  #|}

///|
/// 札を置く。s は格子の左上からのセルの x、y、w、h と、上の端の下限 top の JSON。札が隠れていれば何もしない。
/// 格子の幅と高さ、帯の高さ、窓の大きさで決まるので、描くたびに呼ぶ（読むのは矩形だけで、同じ位置なら書かない）。
/// セルの右に置き、格子の右に収まらなければ左に置く（格子の右に並ぶコメントのパネルに掛けない）。
/// 上の端は列の見出しの下より上へ出さない。
extern "js" fn place_note_card(s : String) -> Unit =
  #|(s) => {
  #|  const card = document.getElementById("note-card");
  #|  if (card.hidden) return;
  #|  const v = JSON.parse(s), sc = document.getElementById("scroller").getBoundingClientRect();
  #|  const r = card.getBoundingClientRect(), gap = 4;
  #|  let left = sc.left + v.x + v.w + gap;
  #|  if (left + r.width > Math.min(sc.right, window.innerWidth) - gap) left = Math.max(gap, sc.left + v.x - r.width - gap);
  #|  const top = Math.min(Math.max(sc.top + v.top, sc.top + v.y), window.innerHeight - r.height - gap);
  #|  const l = left + "px", t = top + "px";
  #|  if (card.style.left !== l) card.style.left = l;
  #|  if (card.style.top !== t) card.style.top = t;
  #|}

///|
/// 破線の枠（開いているコメントの範囲）。
extern "js" fn stroke_dashed(
  ctx : Ctx,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  color : String,
) -> Unit =
  #|(ctx, x, y, w, h, color) => {
  #|  ctx.save(); ctx.setLineDash([5, 3]); ctx.strokeStyle = color; ctx.lineWidth = 2; ctx.strokeRect(x, y, w, h); ctx.restore();
  #|}

///|
/// パネルの静かな部品（ボタン、書く欄、キー）に操作をつなぐ。最初に 1 回だけ呼ぶ。
/// on_action(kind, arg) の kind と arg:
/// - toggle、close、esc、back、this_sheet、new、cell、reload、undo_close: arg は空
/// - open、resend、resolve、reopen: arg はコメントの id
/// - go: arg は Claude の文の中の番地の行き先（`'シート'!範囲`）
/// - filter: arg は open か resolved
/// - send_new、send_reply: arg は書いた文（前後の空白を落とし、空なら送らない）
/// Cmd+Option+M（Ctrl+Alt+M）は、どこに focus があっても new（一番上の書く欄へ focus を移す）にする（Option で e.key が変わるので e.code で見る）。
extern "js" fn setup_comment_panel(
  on_action : (String, String) -> Unit,
) -> Unit =
  #|(on_action) => {
  #|  window.__xcelCommentAction = on_action;
  #|  const $ = (id) => document.getElementById(id);
  #|  $("comments-toggle").onclick = () => on_action("toggle", "");
  #|  document.querySelectorAll("#comments .close").forEach((b) => {
  #|    b.innerHTML = '<svg viewBox="0 0 24 24" class="ico" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg>';
  #|    b.onclick = () => on_action("close", "");
  #|  });
  #|  $("back").onclick = () => on_action("back", "");
  #|  $("this-sheet").onclick = () => on_action("this_sheet", "");
  #|  $("cell-comment").onclick = () => on_action("cell", "");
  #|  const submit = (form, ta, kind) => $(form).addEventListener("submit", (e) => {
  #|    e.preventDefault();
  #|    const text = $(ta).value.trim();
  #|    if (!text) { $(ta).focus(); return; }
  #|    on_action(kind, text);
  #|  });
  #|  submit("new-form", "new-text", "send_new");
  #|  // 置き場の断りは、欄に文がある間だけ出す（CSS の #new-form.has-text）
  #|  const hasText = () => $("new-form").classList.toggle("has-text", $("new-text").value.trim() !== "");
  #|  window.__xcelNewHasText = hasText;
  #|  $("new-text").addEventListener("input", hasText);
  #|  submit("reply-form", "reply-text", "send_reply");
  #|  for (const id of ["new-text", "reply-text"]) $(id).addEventListener("keydown", (e) => {
  #|    if (e.key === "Enter" && (e.metaKey || e.ctrlKey) && !e.isComposing) { e.preventDefault(); e.target.form.requestSubmit(); }
  #|  });
  #|  window.addEventListener("keydown", (e) => {
  #|    if (e.code === "KeyM" && e.altKey && (e.metaKey || e.ctrlKey) && !e.shiftKey) {
  #|      e.preventDefault(); e.stopPropagation(); on_action("new", ""); return;
  #|    }
  #|    if (e.key === "Escape" && $("comments").contains(document.activeElement)) {
  #|      e.preventDefault(); on_action("esc", "");
  #|    }
  #|  }, true);
  #|}

///|
/// パネルと、帯のコメントの入口を model（comment_panel.mbt の CommentPanel::model の JSON）のとおりに描く。
/// 書く欄の文字は描き直しで消さない（clear に名指しした欄だけを空にする）。
/// focus は描いた後に focus を移す先。title（やりとりか新しいコメントの見出し）、close、toggle、seg、this-sheet、
/// new-text、reply-text、resend、undo、resolve、current（選んだセルに当たる最初の行）、row:<id>。空なら移さない。
extern "js" fn render_comment_panel(
  model : String,
  focus : String,
  clear : String,
) -> Unit =
  #|(model, focus, clear) => {
  #|  const m = JSON.parse(model);
  #|  const $ = (id) => document.getElementById(id);
  #|  const act = window.__xcelCommentAction;
  #|  const h = (tag, attrs, ...kids) => {
  #|    const el = document.createElement(tag);
  #|    for (const [k, v] of Object.entries(attrs || {})) {
  #|      if (v == null || v === false) continue;
  #|      if (k === "class") el.className = v;
  #|      else if (k.startsWith("on")) el.addEventListener(k.slice(2), v);
  #|      else el.setAttribute(k, v === true ? "" : v);
  #|    }
  #|    for (const kid of kids.flat()) if (kid != null && kid !== false) el.append(kid.nodeType ? kid : String(kid));
  #|    return el;
  #|  };
  #|  const PATHS = {
  #|    comment: '<path d="M20 11.5a7.5 7.5 0 0 1-10.9 6.7L4 19.5l1.3-4.6A7.5 7.5 0 1 1 20 11.5z"/>',
  #|    x: '<path d="M6 6l12 12M18 6L6 18"/>', back: '<path d="M14.5 6l-6 6 6 6"/>',
  #|    warning: '<path d="M12 3.5l9 16H3z"/><path d="M12 10v4.5M12 17.5v.01"/>', check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
  #|    clock: '<circle cx="12" cy="12" r="8"/><path d="M12 7.5V12l3 2"/>', reply: '<circle cx="12" cy="12" r="5" fill="currentColor" stroke="none"/>',
  #|    error: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5v5M12 16v.01"/>', info: '<circle cx="12" cy="12" r="8.5"/><path d="M12 11v5M12 8v.01"/>',
  #|  };
  #|  const icon = (name) => {
  #|    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  #|    svg.setAttribute("viewBox", "0 0 24 24"); svg.setAttribute("class", "ico"); svg.setAttribute("aria-hidden", "true");
  #|    svg.innerHTML = PATHS[name]; return svg;
  #|  };
  #|  const VIEW = { reply: ["reply", "返事あり"], waiting: ["clock", "返事待ち"], unsent: ["warning", "届いていない"], resolved: ["check", "解決済み"] };
  #|  const stateEl = (st) => h("span", { class: "state " + st }, icon(VIEW[st][0]), VIEW[st][1]);
  #|  const msgbox = (tone, title, body, actions, stack) => h("div", { class: "msgbox " + tone + (stack ? " stack" : ""), role: tone === "error" ? "alert" : null },
  #|    h("div", { class: "mb-main" }, icon(tone === "error" ? "error" : tone === "warning" ? "warning" : "info"),
  #|      h("div", { class: "mb-text" }, h("p", { class: "mb-title" }, title), body ? h("p", { class: "mb-body" }, body) : null)),
  #|    actions ? h("div", { class: "mb-actions" }, actions) : null);
  #|  const titleKids = (sheet, range) => [h("span", { class: "range" }, range), h("span", { class: "sheetname" }, sheet)];
  #|
  #|  // 帯の入口
  #|  const t = $("comments-toggle");
  #|  const kids = [icon("comment"), h("span", { class: "label" }, "コメント")];
  #|  if (m.reply) kids.push(h("span", { class: "count count-reply" }, icon("reply"), m.reply));
  #|  if (m.unsent) kids.push(h("span", { class: "count count-unsent" }, icon("warning"), m.unsent));
  #|  t.replaceChildren(...kids);
  #|  const parts = ["コメント"]; if (m.reply) parts.push(`返事あり ${m.reply}件`); if (m.unsent) parts.push(`届いていない ${m.unsent}件`);
  #|  t.setAttribute("aria-label", parts.join("、"));
  #|  t.title = parts.join("、");
  #|  t.setAttribute("aria-expanded", String(m.open));
  #|  const cb = $("cell-comment");
  #|  if (!m.cell) cb.hidden = true;
  #|  else if (m.cell.count) { cb.hidden = false; cb.replaceChildren(icon("comment"), m.cell.count + "件"); cb.setAttribute("aria-label", `このセルのコメント ${m.cell.count}件を一覧で見る`); }
  #|  else { cb.hidden = false; const l = VIEW[m.cell.status][1]; cb.replaceChildren(icon("comment"), l); cb.setAttribute("aria-label", `${m.cell.range} のコメントを開く、${l}`); }
  #|
  #|  // パネルを開くと格子が狭くなる。狭い幅では下から出るシート
  #|  document.body.classList.toggle("comments-open", m.open);
  #|  $("comments").hidden = !m.open;
  #|  $("panel-banner").replaceChildren(m.connected ? "" : msgbox("error", "返事を受け取れていない",
  #|    ["xcel-serve との接続が切れている。ターミナルで ", h("code", {}, "xcel-serve <ブック>"), " を起動し直すと、自動でつなぎ直し、届いていた返事も出す。"]));
  #|  for (const v of ["list", "thread"]) $("view-" + v).hidden = v !== m.view;
  #|  // 送れなかった理由は、MoonBit が決めた所（send_error.at）にだけ出す
  #|  const sendErr = (at) => m.send_error != null && m.sending === "" && m.send_error.at === at ? msgbox("error", "送れなかった", m.send_error.text) : "";
  #|  const busy = (btn, on, label) => { btn.replaceChildren(...(on ? [h("span", { class: "spinner" }), label] : [label])); if (on) btn.setAttribute("aria-busy", "true"); else btn.removeAttribute("aria-busy"); };
  #|
  #|  if (m.view === "list") {
  #|    const L = m.list;
  #|    const filters = document.querySelector("#view-list .filters");
  #|    filters.style.visibility = L.state === "ok" && L.total ? "" : "hidden";
  #|    const opt = (key, label, n) => h("button", { type: "button", role: "radio", "aria-checked": String(L.show_resolved === (key === "resolved")),
  #|      tabindex: L.show_resolved === (key === "resolved") ? "0" : "-1", onclick: () => act("filter", key),
  #|      onkeydown: (e) => { if (e.key === "ArrowLeft" || e.key === "ArrowRight") { e.preventDefault(); act("filter", L.show_resolved ? "open" : "resolved"); } } },
  #|      label, h("span", { class: "n" }, n ?? 0));
  #|    $("seg").replaceChildren(opt("open", "未解決", L.n_open), opt("resolved", "解決済み", L.n_resolved));
  #|    $("this-sheet").replaceChildren(icon("check"), "このシートだけ");
  #|    $("this-sheet").setAttribute("aria-pressed", String(L.this_sheet));
  #|    // 一覧で送れなかったこと（元に戻すの失敗）は、一覧の上に出す
  #|    $("undo").replaceChildren(sendErr("view"), L.undo ? msgbox("info", `${L.undo.range} を解決にした`, null, [
  #|      h("button", { class: "btn secondary", type: "button", onclick: () => act("reopen", L.undo.id) }, "元に戻す"),
  #|      h("button", { class: "btn ghost icon", type: "button", "aria-label": "閉じる", onclick: () => act("undo_close", "") }, icon("x"))]) : "");
  #|    const list = $("list");
  #|    list.removeAttribute("aria-busy");
  #|    if (L.state === "loading") { list.setAttribute("aria-busy", "true"); list.replaceChildren(h("div", { class: "loading" }, h("span", { class: "spinner" }), "読み込み中")); }
  #|    else if (L.state === "error") list.replaceChildren(msgbox("error", "コメントを読み込めなかった", L.error,
  #|      [h("button", { class: "btn primary", type: "button", onclick: () => act("reload", "") }, "読み込み直す")], true));
  #|    // 一覧に出すコメントが無いときの文は MoonBit が決める（comment_panel.mbt の empty_list）
  #|    else if (L.empty) list.replaceChildren(h("div", { class: "empty" }, ...(L.empty.title ? [h("h3", {}, L.empty.title)] : []), h("p", {}, L.empty.text)));
  #|    else list.replaceChildren(
  #|      ...L.groups.flatMap((g) => [
  #|      g.sheet != null ? h("h3", { class: "group-name" }, g.sheet) : null,
  #|      h("ul", { class: "rows", "aria-label": g.sheet }, g.rows.map((r) => h("li", {},
  #|        h("button", { class: "row is-" + r.status, type: "button", "data-id": r.id, "aria-current": String(r.current), onclick: () => act("open", r.id) },
  #|          h("span", { class: "addr" }, r.range), stateEl(r.status), h("p", { class: "excerpt" }, r.excerpt)))))]).filter(Boolean));
  #|  }
  #|  if (m.view === "thread") {
  #|    const T = m.thread;
  #|    $("thread-title").replaceChildren(...titleKids(T.sheet, T.range));
  #|    $("back").replaceChildren(icon("back"));
  #|    const res = $("resolve");
  #|    busy(res, m.sending === "resolve", T.resolved ? "未解決に戻す" : "解決にする");
  #|    res.onclick = () => act(T.resolved ? "reopen" : "resolve", T.id);
  #|    const items = T.messages.map((x) => h("li", { class: "msg " + x.by },
  #|      h("div", { class: "meta" }, x.by === "claude" ? h("span", { class: "who" }, "Claude") : h("span", { class: "sr-only" }, "あなた"),
  #|        h("time", { datetime: x.at }, x.time), x.unsent ? stateEl("unsent") : null),
  #|      // Claude の文の中の番地は、押すとそのセルへ移るボタンにする（片は MoonBit が決める。src/view/text_refs.mbt）
  #|      h("p", { class: "text" }, ...(x.parts ? x.parts.map((p) => p.go == null ? p.text
  #|        : h("button", { type: "button", class: "ref", onclick: () => act("go", p.go) }, p.text)) : [x.text]))));
  #|    if (T.status === "waiting") items.push(h("li", { class: "msg claude", "aria-busy": "true" },
  #|      h("div", { class: "meta" }, h("span", { class: "who" }, "Claude"), h("span", { class: "spinner" }), "返事待ち")));
  #|    $("thread-body").replaceChildren(h("ol", { class: "thread", "aria-label": "やりとり" }, items),
  #|      T.resolved ? h("div", { class: "resolved-line" }, stateEl("resolved")) : "");
  #|    // 届いていない知らせは、送る操作の近く（書く欄の上）に置く
  #|    const resend = h("button", { class: "btn primary", type: "button", id: "resend", onclick: () => act("resend", T.id) });
  #|    busy(resend, m.sending === "resend", "送り直す");
  #|    $("reply-unsent").replaceChildren(T.status !== "unsent" ? "" : msgbox("warning", "Claude Code に届いていない",
  #|      ["送ったときに、このブックのフォルダで xcel のチャネルを付けた Claude Code が動いていなかった。動いていなければ次のコマンドで起動し、送り直す。",
  #|       h("code", { class: "cmd" }, "claude --dangerously-load-development-channels server:xcel")], [resend], true));
  #|    $("reply-form").hidden = T.resolved;
  #|    // 届いていない間は「送り直す」を主操作にし、書く欄の「送る」は控えめにする
  #|    $("reply-send").className = "btn " + (T.status === "unsent" ? "secondary" : "primary");
  #|    busy($("reply-send"), m.sending === "reply", "送る");
  #|    $("reply-text").readOnly = m.sending === "reply";
  #|    $("reply-error").replaceChildren(sendErr("view"));
  #|  }
  #|  // 一番上の書く欄。一覧でもやりとりでも、いま出しているビューの見出しのすぐ下に置き、選んでいる範囲を宛先にする。
  #|  // 移すのはビューが変わったときだけ（打っている途中の欄を DOM から外すと focus が落ちる）
  #|  const nf = $("new-form");
  #|  // どのビューも見出し（.panel-head）を 1 つ持つ（index.mbt の #view-list と #view-thread）
  #|  const head = $("view-" + m.view).querySelector(".panel-head");
  #|  if (nf.previousElementSibling !== head) head.after(nf);
  #|  // やりとりを開いているときは、下の返事の欄と見分けられるよう「新しく書く」と書く
  #|  $("new-label").replaceChildren(...titleKids(m.new.sheet, m.new.range), m.view === "thread" ? " に新しく書く" : " に書く");
  #|  // Excel で開いた人にはコメントが見えないことを、書く前に知らせる
  #|  $("new-store").textContent = m.new.store ? "コメントは xlsx に入らないので、取引先に渡すファイルには残らない" : "";
  #|  // やりとりでは返事の欄の「送る」が主操作なので、こちらは控えめにする
  #|  $("new-send").className = "btn " + (m.view === "thread" ? "secondary" : "primary");
  #|  busy($("new-send"), m.sending === "new", "送る");
  #|  $("new-text").readOnly = m.sending === "new";
  #|  $("new-error").replaceChildren(sendErr("new"));
  #|  if (clear) $(clear).value = "";
  #|  window.__xcelNewHasText();
  #|  const target = focus === "title" ? $("thread-title")
  #|    : focus === "close" ? document.querySelector("#comments .view:not([hidden]) .close")
  #|    : focus === "seg" ? document.querySelector('#seg [aria-checked="true"]')
  #|    : focus === "undo" ? (document.querySelector("#undo button") || document.querySelector('#seg [aria-checked="true"]'))
  #|    : focus === "current" ? document.querySelector('#list .row[aria-current="true"]')
  #|    : focus.startsWith("row:") ? (document.querySelector(`#list .row[data-id="${CSS.escape(focus.slice(4))}"]`) || document.querySelector("#list .row"))
  #|    : focus === "toggle" ? $("comments-toggle")
  #|    : focus ? $(focus) : null;
  #|  if (target && !target.closest("[hidden]")) { target.focus({ preventScroll: false }); }
  #|  const cur = document.querySelector('#list .row[aria-current="true"]');
  #|  if (cur && m.view === "list") cur.scrollIntoView({ block: "nearest" });
  #|}
