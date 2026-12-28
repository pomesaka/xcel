// covers: web/comment_ui.mbt, web/comment_panel.mbt, web/dom_comments.mbt, web/control.mbt, web/keys.mbt, web/side.mbt
// 画面のコメントのパネル: 書く枠から送るとパネルにそのやりとりを開くこと（閉じていても、ほかのやりとりか一覧か
// エージェントの変更の一覧を見ていても替わる。狭い幅では開かない。失敗では開かない。右の端の列なら格子が動く）、
// Claude の返事が届いてもパネルの出し方を変えないこと、続けて書く欄の書きかけがやりとりごとに残ることを見る。
// 前提: make_comment_book.py <フォルダ> cb で作った cb.xlsx を、xcel-serve でチャネル無しで開いてある。
// 使い方: node screen_comment_panel_open.js <木> <ポート> <ブックのフォルダ> <出力のフォルダ>
//   <木> は release でビルドした木（_build を持つ）。xcel reply は <木> の xcel を XCEL_PORT=<ポート> で打つ。
//   画像は <出力>/*.png（名前に状態と幅）、撮った状態は <出力>/shots.tsv（版は XCEL_VERIFY_REV）。
//   コメントを足すので、流すたびにブックを作り直してサーバーを起動し直す。
// 出力: PASS/FAIL の行と、最後に ALL PASS か <n> FAILED。トークンは書かない。
const fs = require("fs");
const path = require("path");
const os = require("os");
const http = require("http");
const { execFileSync } = require("child_process");
const browserPaths = require("../browser_paths.js");

const [tree, port, dir, out] = process.argv.slice(2);
if (!out) throw new Error("使い方: node screen_comment_panel_open.js <木> <ポート> <ブックのフォルダ> <出力のフォルダ>");
fs.mkdirSync(out, { recursive: true });
const token = fs.readFileSync(process.env.XCEL_TOKEN_FILE || path.join(os.homedir(), ".cache/xcel/token"), "utf8").trim();
const mask = (s) => String(s).split(token).join("<TOKEN>");
const exe = path.join(tree, "_build/native/release/build/cmd/xcel/xcel.exe");
const rev = process.env.XCEL_VERIFY_REV || "unknown";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failed = 0;
function check(name, ok, got, want) {
  if (ok) console.log(`PASS ${name}`);
  else { failed++; console.log(`FAIL ${name} got=${mask(JSON.stringify(got))} want=${JSON.stringify(want)}`); }
}
function reply(id, text) {
  try { execFileSync(exe, ["reply", "cb.xlsx", id, text], { cwd: dir, env: { ...process.env, XCEL_PORT: String(port) }, encoding: "utf8" }); return 0; }
  catch (e) { console.log("reply err " + mask(e.stderr || "")); return e.status; }
}
function api(p) {
  return new Promise((resolve) => {
    http.get(`http://127.0.0.1:${port}${p}`, { headers: { "x-xcel-token": token } }, (r) => {
      let b = ""; r.on("data", (c) => (b += c)); r.on("end", () => { try { resolve(JSON.parse(b)); } catch { resolve(null); } });
    }).on("error", () => resolve(null));
  });
}
async function comments() { const j = await api("/api/comments"); return (j && (j.comments || j)) || []; }
async function idAt(sheet, range) { const c = (await comments()).find((c) => c.sheet === sheet && c.range === range); return c ? c.id : null; }

// fetch を包む。POST の本文を __posts に残し、__delay を含む POST だけを 4 秒遅らせる
const INIT = () => {
  if (window.__wrapped) return; window.__wrapped = true;
  const f = window.fetch; window.__posts = []; window.__delay = "";
  window.fetch = (u, o) => {
    const post = o && o.method === "POST";
    if (post) window.__posts.push([String(u), o.body]);
    if (post && window.__delay && String(u).includes(window.__delay)) return new Promise((r) => setTimeout(r, 4000)).then(() => f(u, o));
    return f(u, o);
  };
};

async function open(w, h) {
  const br = await browserPaths.chromium().launch({ executablePath: browserPaths.chromePath() });
  const ctx = await br.newContext({ viewport: { width: w, height: h } });
  await ctx.addInitScript(INIT);
  const page = await ctx.newPage();
  await page.goto(`http://127.0.0.1:${port}/#k=${token}`);
  await page.waitForSelector("#tabs [role=tab]");
  await sleep(800);
  await page.getByRole("tab", { name: "One", exact: true }).click();
  await sleep(500);
  return { br, page, w };
}
async function shot(P, name, state) {
  const p = path.join(out, `${name}-${P.w}.png`);
  await P.page.screenshot({ path: p });
  fs.appendFileSync(path.join(out, "shots.tsv"), `${p}\t${rev}\t${state}（${P.w}px）\n`);
}
// 画面の今の様子
async function look(page) {
  return page.evaluate(() => {
    const g = (id) => document.getElementById(id);
    const vis = (id) => { const e = g(id); if (!e || e.hidden) return false; const cs = getComputedStyle(e); return cs.display !== "none" && cs.visibility !== "hidden"; };
    return {
      panel: vis("comments"), agent: vis("agent-changes"), thread: vis("comments") && vis("view-thread"), list: vis("comments") && vis("view-list"),
      title: vis("view-thread") ? g("thread-title").textContent.trim() : "", reply: g("reply-text").value,
      body: vis("view-thread") ? g("thread-body").textContent : "",
      active: document.activeElement && document.activeElement.id, addr: g("addr").textContent.trim(),
      toggle: g("comments-toggle").getAttribute("aria-label"), compose: vis("compose"), newError: vis("new-error") ? g("new-error").textContent.trim() : "",
      scrollLeft: g("scroller").scrollLeft, clientWidth: g("scroller").clientWidth,
    };
  });
}
async function cellXY(page, c, r) {
  const g = await page.evaluate(() => { const s = document.getElementById("scroller"); const b = s.getBoundingClientRect(); return { left: b.left, top: b.top, sl: s.scrollLeft, st: s.scrollTop }; });
  return { x: g.left + 46 + 64 * c + 32 - g.sl, y: g.top + 22 + 20 * (r - 1) + 10 - g.st };
}
async function pick(page, c, r) { const p = await cellXY(page, c, r); await page.mouse.click(p.x, p.y); await sleep(300); }
// セル (c, r) で書く枠を開き、text を送る
async function send(page, c, r, text) {
  await pick(page, c, r);
  await page.keyboard.press("Meta+Alt+KeyM"); await sleep(300);
  await page.keyboard.type(text); await page.keyboard.press("Meta+Enter"); await sleep(900);
}
async function closePanel(page) { if ((await look(page)).panel) { await page.click("#comments-toggle"); await sleep(300); } }
async function toList(page) {
  const l = await look(page);
  if (!l.panel) { await page.click("#comments-toggle"); await sleep(300); }
  if ((await look(page)).thread) { await page.click("#back"); await sleep(300); }
}
// 一覧からやりとり id を開く（このシートだけの絞り込みと、解決済みの絞り込みで隠れていれば外す）
async function openThread(page, id) {
  await toList(page);
  if (!(await page.$(`#list .row[data-id="${id}"]`)) && (await page.getAttribute("#this-sheet", "aria-pressed")) === "true") { await page.click("#this-sheet"); await sleep(300); }
  await page.click(`#list .row[data-id="${id}"]`); await sleep(500);
}

(async () => {
  // ---- 1280 ----
  const A = await open(1280, 800); const p = A.page;
  const t0 = await look(p);
  console.log(`info start panel=${t0.panel} toggle=${t0.toggle}`);

  // 1. 閉じたパネルで D4 から送る → D4 のやりとりを開き、focus は editor
  await closePanel(p);
  await send(p, 3, 4, "D4 を見てほしい");
  let l = await look(p);
  check("閉じていても送るとパネルが開く", l.panel && l.thread, l, "panel+thread");
  check("開いたやりとりは D4", l.title.includes("D4"), l.title, "D4");
  check("書く枠は閉じ、focus は editor", !l.compose && l.active === "editor", [l.compose, l.active], "closed, editor");
  await shot(A, "sent-thread-waiting", "書く枠から送った直後、D4 のやりとり（返事待ち）");
  await p.keyboard.press("ArrowDown"); await sleep(300);
  check("続けて ↓ で #addr が D5", (await look(p)).addr === "D5", (await look(p)).addr, "D5");

  // 2. xcel reply でそのやりとりに返事が出る
  const d4 = await idAt("One", "D4");
  check("xcel reply D4 が通る", d4 && reply(d4, "D4 を直した") === 0, d4, "code 0");
  await sleep(900); l = await look(p);
  check("開いたやりとりに返事が出る", l.thread && l.title.includes("D4") && l.body.includes("D4 を直した"), [l.title, l.body.slice(-60)], "D4 を直した");
  await shot(A, "reply-in-thread", "xcel reply の後、D4 のやりとりに返事が出た");

  // 3. 別のやりとり（E8）を見ていて F10 から送る → F10 に替わる
  await openThread(p, "c3");
  check("E8 のやりとりを開いた", (await look(p)).title.includes("E8"), (await look(p)).title, "E8");
  await send(p, 5, 10, "F10 について");
  l = await look(p);
  check("別のやりとりを見ていても、送ると送ったやりとりに替わる", l.thread && l.title.includes("F10") && l.active === "editor", [l.title, l.active], "F10, editor");

  // 4. 一覧を見ていて F11 から送る → F11
  await toList(p);
  await send(p, 5, 11, "F11 について");
  l = await look(p);
  check("一覧を見ていても、送ると送ったやりとりに替わる", l.thread && l.title.includes("F11"), l.title, "F11");

  // 5. エージェントの変更の一覧を開いて F12 から送る → コメントのパネルに替わる
  await p.click("#agent-toggle"); await sleep(400);
  check("エージェントの変更の一覧が開いた", (await look(p)).agent, await look(p), "agent");
  await send(p, 5, 12, "F12 について");
  l = await look(p);
  check("エージェントの一覧を開いていても、送るとコメントのやりとりに替わる", l.thread && !l.agent && l.title.includes("F12"), [l.agent, l.title], "F12, agent hidden");

  // 6. パネルを閉じているときに返事が届く → 閉じたまま
  await closePanel(p);
  const togBefore = (await look(p)).toggle;
  reply(await idAt("One", "F12"), "F12 を直した"); await sleep(900);
  l = await look(p);
  check("閉じているときの返事では、パネルは閉じたまま", !l.panel, l.panel, false);
  check("帯の数が変わる", l.toggle !== togBefore, [togBefore, l.toggle], "changed");
  await shot(A, "closed-reply-badge", "パネルを閉じているときに返事が届いた（帯の数）");

  // 7. 別のやりとり（E8）で続けて書く欄に打っている間に F11 へ返事 → E8 のまま、欄の文と focus もそのまま
  await openThread(p, "c3");
  await p.focus("#reply-text"); await p.keyboard.type("打っている途中");
  reply(await idAt("One", "F11"), "F11 を直した"); await sleep(900);
  l = await look(p);
  check("別のやりとりを見ているときの返事では、やりとりは替わらない", l.thread && l.title.includes("E8"), l.title, "E8");
  check("打っている欄の文と focus はそのまま", l.reply === "打っている途中" && l.active === "reply-text", [l.reply, l.active], "打っている途中, reply-text");
  await shot(A, "other-thread-reply", "E8 のやりとりで打っている間に、F11 へ返事が届いた");

  // 8. 一覧を見ているときの返事 → 一覧のまま
  await toList(p);
  reply(await idAt("One", "F10"), "F10 を直した"); await sleep(900);
  l = await look(p);
  check("一覧を見ているときの返事では、一覧のまま", l.list && !l.thread, [l.list, l.thread], "list");

  // 9. 続けて書く欄の書きかけはやりとりごと
  await openThread(p, "c1");
  await p.fill("#reply-text", "c1 の書きかけ");
  await openThread(p, "c5");
  l = await look(p);
  check("c1 で打って c5 を開くと、c5 の欄は空", l.title.includes("C4") && l.reply === "", [l.title, l.reply], "C4, 空");
  await openThread(p, "c1");
  check("c1 に戻ると打った文が戻る", (await look(p)).reply === "c1 の書きかけ", (await look(p)).reply, "c1 の書きかけ");
  // 戻る（#back）の後
  await p.click("#back"); await sleep(300);
  await openThread(p, "c1");
  check("戻るを挟んでも残る", (await look(p)).reply === "c1 の書きかけ", (await look(p)).reply, "c1 の書きかけ");
  // 解決にした後の一覧
  await openThread(p, "c3");
  await p.fill("#reply-text", "c3 の書きかけ");
  await p.click("#resolve"); await sleep(800);
  check("解決にすると一覧へ", (await look(p)).list, await look(p), "list");
  const undoBtn = p.locator("#undo button", { hasText: "元に戻す" });
  await undoBtn.click(); await sleep(800);
  await openThread(p, "c3");
  check("解決にした後も、元に戻して開くと書きかけが戻る", (await look(p)).reply === "c3 の書きかけ", (await look(p)).reply, "c3 の書きかけ");
  // 書く枠から送って替わったとき
  await openThread(p, "c1");
  await p.fill("#reply-text", "c1 の次");
  await send(p, 3, 9, "D9 について");
  l = await look(p);
  check("書く枠から送って D9 に替わると、D9 の欄は空", l.title.includes("D9") && l.reply === "", [l.title, l.reply], "D9, 空");
  await openThread(p, "c1");
  check("c1 に戻ると、送る前に打っていた文が戻る", (await look(p)).reply === "c1 の次", (await look(p)).reply, "c1 の次");
  // 送れたら消える
  await p.click("#reply-send"); await sleep(900);
  check("送れたら欄が空で、focus は #reply-text", (await look(p)).reply === "" && (await look(p)).active === "reply-text", [(await look(p)).reply, (await look(p)).active], "空, reply-text");
  await openThread(p, "c5"); await openThread(p, "c1");
  check("送れた後、行き来しても空のまま", (await look(p)).reply === "", (await look(p)).reply, "");
  // 読み込み直すと消える
  await p.fill("#reply-text", "消えるはず");
  await openThread(p, "c5");
  await p.reload(); await p.waitForSelector("#tabs [role=tab]"); await sleep(1000);
  await p.getByRole("tab", { name: "One", exact: true }).click(); await sleep(400);
  await openThread(p, "c1");
  check("読み込み直すと書きかけは消える", (await look(p)).reply === "", (await look(p)).reply, "");
  // c1 の返事を送っている間に c5 を開いて打つ → 返事の後も c5 の欄の文と focus はそのまま
  await openThread(p, "c5");
  await p.fill("#reply-text", "c5 の書きかけ");
  await openThread(p, "c1");
  await p.fill("#reply-text", "c1 を送る");
  await p.evaluate(() => { window.__delay = "/api/comment/send"; });
  await p.click("#reply-send"); await sleep(200);
  await openThread(p, "c5");
  // 送っている間の欄は readOnly（送るのは同時に 1 つだけ）なので、打たずに focus だけを置いて待つ
  await p.focus("#reply-text");
  check("送っている間に開いた c5 の欄に、c5 の書きかけが戻る", (await look(p)).reply === "c5 の書きかけ", (await look(p)).reply, "c5 の書きかけ");
  await sleep(5000);
  l = await look(p);
  check("送っている間に開いた c5 は、返事の後も c5 のまま", l.thread && l.title.includes("C4"), l.title, "C4");
  check("c5 の欄の文と focus はそのまま", l.reply === "c5 の書きかけ" && l.active === "reply-text", [l.reply, l.active], "c5 の書きかけ, reply-text");
  await p.keyboard.press("End"); await p.keyboard.type(" 足した"); await sleep(200);
  check("返事の後は c5 の欄に続けて打てる", (await look(p)).reply === "c5 の書きかけ 足した", (await look(p)).reply, "c5 の書きかけ 足した");
  const c1 = (await comments()).find((c) => c.id === "c1");
  check("c1 に送った文が届いている", c1 && JSON.stringify(c1.thread).includes("c1 を送る"), c1 && c1.thread.length, "c1 を送る");
  await p.evaluate(() => { window.__delay = ""; });
  await openThread(p, "c1");
  check("送れた c1 の欄は空", (await look(p)).reply === "", (await look(p)).reply, "");

  // 10. 失敗した送りではパネルは開かない
  await closePanel(p);
  await p.route("**/api/comments", (r) => (r.request().method() === "POST" ? r.fulfill({ status: 500, contentType: "application/json", body: '{"error":"x"}' }) : r.continue()));
  await send(p, 4, 11, "失敗する");
  l = await look(p);
  check("送れなかったときはパネルを開かず、枠と理由が残る", !l.panel && l.compose && l.newError.includes("送れなかった"), [l.panel, l.compose, l.newError], "closed, compose, 送れなかった");
  await p.unroute("**/api/comments");
  await p.keyboard.press("Escape"); await sleep(300);
  check("Esc で枠が閉じ、focus は editor", !(await look(p)).compose && (await look(p)).active === "editor", await look(p), "closed, editor");

  // 11. ⌘⌥M でやりとりの続けて書くへ（同じ範囲を開いたまま）
  await openThread(p, "c3");
  await pick(p, 4, 8);
  await p.keyboard.press("Meta+Alt+KeyM"); await sleep(300);
  l = await look(p);
  check("E8 のやりとりを開いたまま E8 で ⌘⌥M は、枠を開かず #reply-text へ", !l.compose && l.active === "reply-text", [l.compose, l.active], "reply-text");

  // 11b. 続けて書くを送っている間に、セルの横の書く枠を開いて打つ → 返事が戻っても focus は #new-text、枠と文もそのまま
  await openThread(p, "c1");
  await p.fill("#reply-text", "遅れて届く返事");
  await p.evaluate(() => { window.__delay = "/api/comment/send"; });
  await p.click("#reply-send"); await sleep(200);
  await pick(p, 0, 17); await p.keyboard.press("Meta+Alt+KeyM"); await sleep(300); await p.keyboard.type("枠で打っている");
  await sleep(5000);
  await p.evaluate(() => { window.__delay = ""; });
  l = await look(p);
  const nt = await p.evaluate(() => document.getElementById("new-text").value);
  check("続けて書くの送りが戻っても、書く枠の focus と文はそのまま", l.compose && l.active === "new-text" && nt === "枠で打っている", [l.compose, l.active, nt], "compose, new-text, 枠で打っている");
  check("戻った後、c1 の欄は空", l.thread && l.title.includes("B2:C3") && l.reply === "", [l.title, l.reply], "B2:C3, 空");
  await shot(A, "compose-kept-after-reply-send", "続けて書くの送りが戻った後も、A17 の書く枠で打っている");
  await p.keyboard.press("Escape"); await sleep(300);

  // 12. 右の端の列（R、パネルを開くと隠れる）で送ると、格子が動いて R が見える
  await closePanel(p);
  await p.evaluate(() => { document.getElementById("scroller").scrollLeft = 0; }); await sleep(300);
  await send(p, 17, 5, "R5 について");
  l = await look(p);
  const rRight = 46 + 64 * 18;
  check("右の端の列で送るとパネルが開く", l.thread && l.title.includes("R5"), l.title, "R5");
  check("送った R5 が見える所まで格子が動く", l.scrollLeft > 0 && l.scrollLeft + l.clientWidth >= rRight, [l.scrollLeft, l.clientWidth, rRight], "R の右端が見える");
  await shot(A, "right-edge-scrolled", "右の端の列 R5 で送り、格子が動いた");
  await A.br.close();

  // ---- 768 ----
  const B = await open(768, 800);
  await closePanel(B.page);
  await send(B.page, 2, 10, "C10 について");
  l = await look(B.page);
  check("768 でも送るとパネルが開く", l.thread && l.title.includes("C10") && l.active === "editor", [l.title, l.active], "C10, editor");
  await shot(B, "sent-thread-waiting", "書く枠から送った直後、C10 のやりとり（返事待ち）");
  await B.br.close();

  // ---- 390 ----
  const C = await open(390, 800);
  await closePanel(C.page);
  await send(C.page, 1, 10, "B10 について");
  l = await look(C.page);
  check("390 では送ってもパネルは開かない", !l.panel && !l.compose && l.active === "editor", [l.panel, l.compose, l.active], "closed, editor");
  check("390 で送ったコメントが届いている", !!(await idAt("One", "B10")), await idAt("One", "B10"), "B10");
  await shot(C, "sent-no-panel", "390 で送った直後（パネルは開かない）");
  await C.br.close();

  console.log(failed ? `${failed} FAILED` : "ALL PASS");
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.log("ERROR " + mask(e.stack || e)); process.exit(2); });
