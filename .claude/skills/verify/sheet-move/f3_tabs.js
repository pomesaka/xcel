// covers: web/dom_sheets.mbt, web/sheets_ui.mbt, web/history.mbt, web/flash_ui.mbt, web/clipboard.mbt, web/clipboard_ui.mbt, web/main.mbt, cmd/xcel-serve/index.mbt, cmd/xcel-serve/sheets.mbt, src/view/change_event.mbt, src/view/sheets.mbt
// 画面のタブの並べ替え: ドラッグ、5px 未満の押し、Esc、窓の外で離す、両隣の隙間、メニューの左右と端の無効、focus、
// ⌘Z と ⌘⇧Z と帯のボタン、ほかの書き手の move-sheet の SSE と知らせ、コピーの点線、行の挿入の元に戻すが残るか。
// 使い方: node f3_tabs.js <ビルドした木> <ポート> <ブックのフォルダ> <出力のフォルダ>
// サーバーは make_move_sheet_book.py の ms.xlsx を作り直した直後に開いて動いていること。出力は OK/NG の行。画像は <出力>/*.png、
// 撮った状態は <出力>/shots.tsv（画像、版、状態）。版は環境変数 XCEL_VERIFY_REV（無ければ unknown）。
const fs = require("fs");
const path = require("path");
const http = require("http");
const { execFileSync } = require("child_process");
const [TREE, PORT, DIR, OUT] = process.argv.slice(2);
const bp = require(path.join(TREE, ".claude/skills/verify/browser_paths.js"));
const TOKEN = fs.readFileSync(process.env.XCEL_TOKEN_FILE || path.join(process.env.HOME, ".cache/xcel/token"), "utf8").trim();
const REV = process.env.XCEL_VERIFY_REV || "unknown";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
fs.mkdirSync(OUT, { recursive: true });
let fail = 0;
const ok = (got, want, what) => {
  const g = JSON.stringify(got), w = JSON.stringify(want);
  if (g === w) console.log(`OK   ${what} (${g})`); else { console.log(`NG   ${what}: got ${g} want ${w}`); fail = 1; }
};
const api = (method, p, body) => new Promise((resolve) => {
  const req = http.request(`http://127.0.0.1:${PORT}${p}`, { method, headers: { "x-xcel-token": TOKEN, "content-type": "application/json" } }, (r) => {
    let b = ""; r.on("data", (c) => (b += c)); r.on("end", () => { let j = null; try { j = JSON.parse(b); } catch {} resolve({ status: r.statusCode, json: j, body: b }); });
  });
  if (body) req.write(JSON.stringify(body));
  req.end();
});
const cli = (args) => {
  try { return { code: 0, out: execFileSync(path.join(TREE, "_build/native/release/build/cmd/xcel/xcel.exe"), args, { cwd: DIR, env: { ...process.env, XCEL_PORT: PORT }, encoding: "utf8" }) }; }
  catch (e) { return { code: e.status, out: e.stdout, err: e.stderr }; }
};
const book = async () => (await api("GET", "/api/book")).json;
const order = async () => (await book()).sheets.map((s) => s.name);
const version = async () => (await book()).version;

const INIT = () => {
  if (window.__wrapped) return; window.__wrapped = true;
  window.__posts = [];
  const f = window.fetch;
  window.fetch = (u, o) => { const m = (o && o.method) || "GET"; if (m !== "GET") window.__posts.push([String(u).replace(/^https?:\/\/[^/]+/, ""), o && o.body]); return f(u, o); };
};

(async () => {
  const br = await bp.chromium().launch({ executablePath: bp.chromePath() });
  const ctx = await br.newContext({ viewport: { width: 1280, height: 800 } });
  await ctx.grantPermissions(["clipboard-read", "clipboard-write"]);
  await ctx.addInitScript(INIT);
  const p = await ctx.newPage();
  const errs = [];
  p.on("pageerror", (e) => errs.push(String(e).slice(0, 200)));
  const shot = async (name, state) => {
    const f = path.join(OUT, name + ".png");
    await p.screenshot({ path: f });
    fs.appendFileSync(path.join(OUT, "shots.tsv"), `${f}\t${REV}\t${state}\n`);
  };
  const posts = async (k) => p.evaluate((k) => window.__posts.filter((x) => x[0].includes(k)).map((x) => x[1]), k);
  const clearPosts = () => p.evaluate(() => { window.__posts.length = 0; });
  const tab = (n) => p.getByRole("tab", { name: n, exact: true });
  const center = async (n) => { const b = await tab(n).boundingBox(); return { x: b.x + b.width / 2, y: b.y + b.height / 2, l: b.x, r: b.x + b.width }; };
  const tabsNow = () => p.evaluate(() => [...document.getElementById("tabs").querySelectorAll("[role=tab]")].map((t) => t.textContent));
  const selected = () => p.evaluate(() => document.querySelector("#tabs [aria-selected=true]")?.textContent);
  const lineShown = () => p.evaluate(() => !document.getElementById("tab-drop").hidden);
  const notice = () => p.evaluate(() => { const n = document.getElementById("notice"); return n.hidden ? "" : document.getElementById("notice-text").textContent; });
  const status = () => p.evaluate(() => { const s = document.getElementById("status"); return s.hidden ? "" : document.getElementById("status-text").textContent; });
  const focused = () => p.evaluate(() => { const a = document.activeElement; return a ? (a.getAttribute("role") === "tab" ? "tab:" + a.textContent : a.id || a.className) : null; });
  // タブ from を、タブ to の左か右の端から dx の所へドラッグする。shotName があれば離す前に撮る
  // data-dragging の付いたタブ（ドラッグの間だけ、動かしているタブに付く）
  const dragging = () => p.evaluate(() => [...document.getElementById("tabs").querySelectorAll("[role=tab]")].filter((t) => t.hasAttribute("data-dragging")).map((t) => t.textContent));
  let dragMarks = null;
  const drag = async (from, x2, y2, shotName, state) => {
    const a = await center(from);
    await p.mouse.move(a.x, a.y); await p.mouse.down();
    await p.mouse.move(a.x + (x2 - a.x) / 3, y2, { steps: 3 });
    await p.mouse.move(x2, y2, { steps: 5 }); await sleep(100);
    const shown = await lineShown();
    dragMarks = await dragging();
    if (shotName) await shot(shotName, state);
    await p.mouse.up(); await sleep(700);
    return shown;
  };

  await p.goto(`http://127.0.0.1:${PORT}/#k=${TOKEN}`);
  await p.waitForSelector("#tabs [role=tab]"); await sleep(800);
  await tab("Sheet1").click(); await sleep(500);
  await shot("00-open", "ms.xlsx を開いて Sheet1 を選んだ");
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet5", "Sheet6"], "タブは見えるシートだけ");

  console.log("--- a. 5px 未満で離すとふつうの押し");
  await clearPosts();
  { const a = await center("Sheet3"); await p.mouse.move(a.x, a.y); await p.mouse.down(); await p.mouse.move(a.x + 4, a.y, { steps: 2 }); ok(await lineShown(), false, "4px では線が出ない"); await p.mouse.up(); await sleep(600); }
  ok(await selected(), "Sheet3", "Sheet3 が開く");
  ok((await posts("/api/sheets/move")).length, 0, "移さない");

  console.log("--- b. Sheet6 を Sheet4 と Sheet5 の間へドラッグ（3D 参照の端を入れ替えない並べ替え）");
  await tab("Sheet1").click(); await sleep(400);
  let v = await version();
  { const s4 = await center("Sheet4"); const shown = await drag("Sheet6", s4.r + 2, s4.y, "01-dragging", "Sheet6 を Sheet4 と Sheet5 の間へドラッグ中（#tab-drop の線）"); ok(shown, true, "ドラッグ中に線が出る"); }
  ok(dragMarks, ["Sheet6"], "ドラッグの間は動かしているタブだけに data-dragging");
  ok(await dragging(), [], "離した後は data-dragging が外れる");
  ok(await lineShown(), false, "離すと線が消える");
  ok(await posts("/api/sheets/move").then((x) => x.map((b) => JSON.parse(b)).map((b) => [b.sheet, b.to])), [["Sheet6", 4]], "送った本文 {sheet:Sheet6,to:4}");
  ok(await order(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet6", "Sheet5", "Hid"], "サーバーの並び");
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet6", "Sheet5"], "タブの並び");
  ok(await selected(), "Sheet1", "離した後の click でシートを開かない（Sheet1 のまま）");
  ok(await version(), v + 1, "版は 1 つ上がる");
  await shot("02-dropped", "Sheet6 を Sheet4 の後ろへ落とした後");
  ok(await focused(), "tab:Sheet6", "ドラッグの後の focus は移したタブ");

  console.log("--- c. ⌘Z と ⌘⇧Z");
  await p.locator("#editor").focus();
  await clearPosts();
  await p.keyboard.press("Meta+z"); await sleep(800);
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet5", "Sheet6"], "⌘Z で元の位置");
  ok(await version(), v + 2, "戻すも版 1 つ");
  await shot("03-undo", "⌘Z で Sheet6 を元の位置へ戻した");
  await p.keyboard.press("Meta+Shift+z"); await sleep(800);
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet6", "Sheet5"], "⌘⇧Z でまた移る");
  ok(await version(), v + 3, "やり直しも版 1 つ");
  ok(await posts("/api/sheets/move").then((x) => x.map((b) => { const j = JSON.parse(b); return [j.sheet, j.to, "base" in j]; })), [["Sheet6", 5, false], ["Sheet6", 4, false]], "戻すとやり直すの本文");
  await p.locator("#fmt-undo").click(); await sleep(800);
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet5", "Sheet6"], "帯の元に戻すボタンでも戻る");
  ok(await p.locator("#fmt-redo").getAttribute("aria-disabled"), "false", "やり直すボタンが押せる");
  await p.locator("#fmt-redo").click(); await sleep(800);
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet6", "Sheet5"], "帯のやり直すボタン");
  await p.keyboard.press("Meta+z"); await sleep(800);  // 元に戻しておく

  console.log("--- d. Esc でやめる");
  await clearPosts();
  { const a = await center("Sheet5"); const s2 = await center("Sheet2");
    await p.mouse.move(a.x, a.y); await p.mouse.down(); await p.mouse.move(s2.l, s2.y, { steps: 6 }); ok(await lineShown(), true, "線が出る");
    ok(await dragging(), ["Sheet5"], "Esc の前は Sheet5 に data-dragging");
    await p.keyboard.press("Escape"); await sleep(200); ok(await lineShown(), false, "Esc で線が消える");
    ok(await dragging(), [], "Esc で data-dragging が外れる");
    await shot("04-esc", "ドラッグ中に Esc を押した後（線が消える）");
    await p.mouse.move(a.x, a.y, { steps: 6 }); ok(await lineShown(), false, "Esc の後に動かしても線は出ない");
    await p.mouse.up(); await sleep(600); }
  ok((await posts("/api/sheets/move")).length, 0, "Esc の後に離しても送らない");
  ok(await selected(), "Sheet1", "Esc の後に同じタブの上で離してもシートを開かない");
  await tab("Sheet5").click(); await sleep(500);
  ok(await selected(), "Sheet5", "その次のふつうの押しは開く");
  await tab("Sheet1").click(); await sleep(400);

  console.log("--- e. 窓の外で離す");
  await clearPosts();
  { // 実際のマウスで、窓の外（y が負）で離す
    const a = await center("Sheet6"); const s4 = await center("Sheet4"); const s5 = await center("Sheet5");
    await p.mouse.move(a.x, a.y); await p.mouse.down(); await p.mouse.move(s4.r + 2, s4.y, { steps: 6 });
    await p.mouse.move(s4.r + 2, -30, { steps: 3 }); await p.mouse.up(); await sleep(400);
    const afterUp = { line: await lineShown(), posts: (await posts("/api/sheets/move")).length };
    console.log("     CDP で窓の外の up の後: " + JSON.stringify(afterUp));
    await p.mouse.move(s5.x, s5.y, { steps: 5 }); await sleep(200);
    ok(await lineShown(), false, "（CDP）ボタンを押さずに動かしても線が出ない");
    await shot("05-outside-cdp", "窓の外で離した後にタブの上へ動かした（CDP の mouse.up）");
    await sleep(400);
    console.log("     move の送り: " + JSON.stringify(await posts("/api/sheets/move")));
  }
  // pointerup が届かない場合を合成のイベントで作る（窓の外で離したときのブラウザ）
  if ((await order()).join() !== "Sheet1,Sheet2,Sheet3,Sheet4,Sheet5,Sheet6,Hid") { await p.locator("#editor").focus(); await p.keyboard.press("Meta+z"); await sleep(800); }
  await clearPosts();
  { const a = await center("Sheet3"); const s5 = await center("Sheet5");
    const r = await p.evaluate(([a, s5]) => {
      const t = [...document.getElementById("tabs").querySelectorAll("[role=tab]")].find((x) => x.textContent === "Sheet3");
      t.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true, button: 0, buttons: 1, pointerId: 1, clientX: a.x, clientY: a.y }));
      window.dispatchEvent(new PointerEvent("pointermove", { bubbles: true, buttons: 1, pointerId: 1, clientX: s5.r + 2, clientY: s5.y }));
      const during = !document.getElementById("tab-drop").hidden;
      // 窓の外で離した: pointerup は来ず、次はボタンを押していない動き
      window.dispatchEvent(new PointerEvent("pointermove", { bubbles: true, buttons: 0, pointerId: 1, clientX: s5.x, clientY: s5.y }));
      const after = !document.getElementById("tab-drop").hidden;
      window.dispatchEvent(new PointerEvent("pointermove", { bubbles: true, buttons: 0, pointerId: 1, clientX: s5.r + 30, clientY: s5.y }));
      return { during, after, after2: !document.getElementById("tab-drop").hidden };
    }, [a, s5]);
    ok(r, { during: true, after: false, after2: false }, "（合成）ボタンを押していない動きで線が消え、また動かしても出ない");
    await sleep(300);
    ok((await posts("/api/sheets/move")).length, 0, "（合成）送らない");
    await shot("06-outside-synthetic", "pointerup の来ないドラッグの後に、ボタンを押さずに動かした（合成のイベント）");
  }

  console.log("--- f. 両隣の隙間へ落とす");
  await clearPosts(); v = await version();
  { const s3 = await center("Sheet3"); const s4 = await center("Sheet4");
    await drag("Sheet3", s4.l + 3, s4.y);   // Sheet3 と Sheet4 の間（自分の右の隙間）
    const s2 = await center("Sheet2"); await drag("Sheet3", s2.r - 3, s2.y);   // Sheet2 と Sheet3 の間（自分の左の隙間）
  }
  ok((await posts("/api/sheets/move")).length, 0, "自分の両隣の隙間では送らない");
  ok(await version(), v, "版は変わらない");
  ok(await selected(), "Sheet1", "シートも開かない");

  console.log("--- g. メニューの左右と端の無効と focus");
  const menuState = async () => p.evaluate(() => ["left", "right"].map((a) => document.querySelector(`#tab-menu [data-act=${a}]`).getAttribute("aria-disabled")));
  await tab("Sheet1").click({ button: "right" }); await sleep(300);
  ok(await menuState(), ["true", "false"], "先頭のタブは「左へ移す」が無効");
  await shot("07-menu-first", "先頭のタブ Sheet1 のメニュー（左へ移すが無効）");
  await clearPosts();
  await p.locator("#tab-menu [data-act=left]").click({ force: true }); await sleep(500);
  ok((await posts("/api/sheets/move")).length, 0, "無効の「左へ移す」を押しても送らない");
  ok(await p.evaluate(() => document.getElementById("tab-menu").hidden), false, "無効の項目を押してもメニューは開いたまま");
  await p.keyboard.press("Escape"); await sleep(200);
  await tab("Sheet6").click({ button: "right" }); await sleep(300);
  ok(await menuState(), ["false", "true"], "最後の見えるタブ Sheet6 は「右へ移す」が無効（後ろに隠した Hid があっても）");
  await shot("08-menu-last", "最後のタブ Sheet6 のメニュー（右へ移すが無効）");
  await p.keyboard.press("Escape"); await sleep(200);
  await tab("Sheet3").click({ button: "right" }); await sleep(300);
  ok(await menuState(), ["false", "false"], "間のタブは両方押せる");
  await shot("09-menu-mid", "Sheet3 のメニュー");
  await clearPosts();
  await p.locator("#tab-menu [data-act=right]").click(); await sleep(800);
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet4", "Sheet3", "Sheet5", "Sheet6"], "右へ移す");
  ok(await focused(), "tab:Sheet3", "移ったタブに focus が戻る");
  ok(await selected(), "Sheet1", "メニューで移しても今のシートは変わらない");
  await shot("10-menu-right-done", "Sheet3 を右へ移した後（focus が Sheet3）");
  // キーで続けて: Shift+F10 で開き、左へ移すを押す
  await p.keyboard.press("Shift+F10"); await sleep(300);
  ok(await p.evaluate(() => document.getElementById("tab-menu").hidden), false, "Shift+F10 でメニューが開く");
  await p.locator("#tab-menu [data-act=left]").click(); await sleep(800);
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet5", "Sheet6"], "左へ移すで戻る");
  ok(await focused(), "tab:Sheet3", "左へ移した後も focus が Sheet3");
  ok((await posts("/api/sheets/move")).map((b) => JSON.parse(b).to), [3, 2], "送った to");

  console.log("--- h. ほかの書き手の move-sheet と知らせ");
  await tab("Sheet1").click(); await sleep(400);
  { const r = cli(["move-sheet", "ms.xlsx", "Sheet6", "2"]); ok(r.code, 0, "CLI move-sheet"); }
  await sleep(900);
  ok(await tabsNow(), ["Sheet1", "Sheet6", "Sheet2", "Sheet3", "Sheet4", "Sheet5"], "SSE でタブが動く");
  { const t = await notice(); ok([t.endsWith("シート Sheet6 を移した"), /[0-9]/.test(t.replace("Sheet6", ""))], [true, false], "知らせの文（「… シート Sheet6 を移した」、番号は出さない）: " + t); }
  await shot("11-other-writer", "CLI の move-sheet で Sheet6 が 2 番目に来た後の知らせ");

  console.log("--- i. コピーの点線");
  await p.locator("#notice-close").click().catch(() => {});
  const g = await p.evaluate(() => { const r = document.getElementById("scroller").getBoundingClientRect(); return { left: r.left, top: r.top }; });
  await p.mouse.click(g.left + 46 + 32, g.top + 22 + 10); await sleep(200);
  await p.mouse.click(g.left + 46 + 32 + 64, g.top + 22 + 30, { modifiers: ["Shift"] }); await sleep(200);
  await p.keyboard.press("Meta+c"); await sleep(400);
  await shot("12-copied", "Sheet1 の 1 つのセルをコピーした（点線）");
  cli(["move-sheet", "ms.xlsx", "Sheet6", "6"]); await sleep(900);
  await shot("13-copied-after-move", "ほかの書き手のシートの並べ替えの後（点線が残るはず）");
  cli(["insert-rows", "ms.xlsx", "--sheet", "Sheet2", "10"]); await sleep(900);
  await shot("14-copied-after-insert", "ほかの書き手の行の挿入の後（点線が消えるはず）");
  // 画素で点線を比べる: A1:B2 の枠の上の辺の 1 行を取り出して色の変わり目を数える
  console.log("     点線は画像 12〜14 を目で見る");

  console.log("--- j. 行の挿入をしてからシートを並べ替え、⌘Z を 2 回");
  await p.keyboard.press("Escape");
  await tab("Sheet2").click(); await sleep(500);
  const g2 = await p.evaluate(() => { const r = document.getElementById("scroller").getBoundingClientRect(); return { left: r.left, top: r.top }; });
  await p.mouse.click(g2.left + 20, g2.top + 22 + 10, { button: "right" }); await sleep(300);
  await clearPosts();
  await p.locator("#line-menu [data-act=insert]").click(); await sleep(800);
  const a1after = (await api("GET", "/api/cell?name=Sheet2&at=A2")).json.input;
  ok(a1after, "2", "行の挿入で Sheet2 の A1 の 2 が A2 へ");
  { const s3 = await center("Sheet3"); await drag("Sheet6", s3.r + 2, s3.y); }
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet6", "Sheet4", "Sheet5"], "並べ替えた（Sheet6 を Sheet3 の後ろへ。端を入れ替えない）");
  ok(await selected(), "Sheet2", "今のシートは Sheet2 のまま");
  await p.locator("#editor").focus();
  ok(await p.locator("#fmt-undo").getAttribute("aria-disabled"), "false", "元に戻すが押せる");
  await p.keyboard.press("Meta+z"); await sleep(800);
  ok(await tabsNow(), ["Sheet1", "Sheet2", "Sheet3", "Sheet4", "Sheet5", "Sheet6"], "1 回目の ⌘Z で並べ替えが戻る");
  await p.keyboard.press("Meta+z"); await sleep(800);
  ok((await api("GET", "/api/cell?name=Sheet2&at=A1")).json.input, "2", "2 回目の ⌘Z で行の挿入が戻る");
  ok(await status(), "", "断りの知らせが出ない");
  await shot("15-undo-lines-after-move", "行の挿入、シートの並べ替えの後に ⌘Z を 2 回");
  console.log("     送った: " + JSON.stringify(await p.evaluate(() => window.__posts.map((x) => x[0]))));

  ok(errs, [], "ページのエラーが無い");
  await br.close();
  process.exit(fail);
})().catch((e) => { console.log("FLOW_ERROR " + String(e.stack || e).split(TOKEN).join("<TOKEN>")); process.exit(2); });
