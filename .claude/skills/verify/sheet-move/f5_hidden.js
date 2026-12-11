// covers: web/sheets_ui.mbt, web/dom_sheets.mbt, web/history.mbt, cmd/xcel-serve/sheets.mbt
// 隠したシートのあるブック（hid.xlsx: A H1 B C H2 D、H1 と H2 を隠す）で、タブのドラッグとメニューの落とし先と ⌘Z。
// 使い方: node f5_hidden.js <ビルドした木> <ポート> <ブックのフォルダ> <出力のフォルダ>（hid.xlsx を作り直した直後に開いたサーバー）
const fs = require("fs");
const path = require("path");
const http = require("http");
const [TREE, PORT, DIR, OUT] = process.argv.slice(2);
const bp = require(path.join(TREE, ".claude/skills/verify/browser_paths.js"));
const TOKEN = fs.readFileSync(process.env.XCEL_TOKEN_FILE || path.join(process.env.HOME, ".cache/xcel/token"), "utf8").trim();
const REV = process.env.XCEL_VERIFY_REV || "unknown";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
fs.mkdirSync(OUT, { recursive: true });
let fail = 0;
const ok = (got, want, what) => { const g = JSON.stringify(got), w = JSON.stringify(want); if (g === w) console.log(`OK   ${what} (${g})`); else { console.log(`NG   ${what}: got ${g} want ${w}`); fail = 1; } };
const api = (p) => new Promise((resolve) => { http.get(`http://127.0.0.1:${PORT}${p}`, { headers: { "x-xcel-token": TOKEN } }, (r) => { let b = ""; r.on("data", (c) => (b += c)); r.on("end", () => resolve(JSON.parse(b))); }); });
const order = async () => (await api("/api/book")).sheets.map((s) => s.name).join(" ");
(async () => {
  const br = await bp.chromium().launch({ executablePath: bp.chromePath() });
  const ctx = await br.newContext({ viewport: { width: 1280, height: 800 } });
  await ctx.addInitScript(() => { if (window.__wrapped) return; window.__wrapped = true; window.__posts = []; const f = window.fetch; window.fetch = (u, o) => { if (o && o.method && o.method !== "GET") window.__posts.push([String(u).replace(/^https?:\/\/[^/]+/, ""), o.body]); return f(u, o); }; });
  const p = await ctx.newPage();
  await p.goto(`http://127.0.0.1:${PORT}/#k=${TOKEN}`);
  await p.waitForSelector("#tabs [role=tab]"); await sleep(800);
  const tab = (n) => p.getByRole("tab", { name: n, exact: true });
  const tabs = () => p.evaluate(() => [...document.getElementById("tabs").querySelectorAll("[role=tab]")].map((t) => t.textContent).join(" "));
  const shot = async (name, state) => { const f = path.join(OUT, name + ".png"); await p.screenshot({ path: f }); fs.appendFileSync(path.join(OUT, "shots.tsv"), `${f}\t${REV}\t${state}\n`); };
  const moves = () => p.evaluate(() => window.__posts.filter((x) => x[0].includes("/api/sheets/move")).map((x) => JSON.parse(x[1]).to));
  // タブ from を、タブ at の左端（side "l"）か右端（"r"）の外へドラッグ
  const drag = async (from, at, side) => {
    const a = await tab(from).boundingBox(), b = await tab(at).boundingBox();
    await p.mouse.move(a.x + a.width / 2, a.y + a.height / 2); await p.mouse.down();
    const x = side === "l" ? b.x + 3 : b.x + b.width - 3;
    await p.mouse.move(x, b.y + b.height / 2, { steps: 8 }); await sleep(100);
    return async () => { await p.mouse.up(); await sleep(800); };
  };
  await tab("A").click(); await sleep(300);
  ok(await tabs(), "A B C D", "タブは見えるシートだけ");
  ok(await order(), "A H1 B C H2 D", "全部の並び");
  // D を A と B の間へ → A の直後 → A D H1 B C H2
  let up = await drag("D", "B", "l"); await shot("30-hidden-drag", "hid.xlsx で D を A と B の間へドラッグ中"); await up();
  ok(await order(), "A D H1 B C H2", "D を A と B の間へ: 前の見えるタブ A のすぐ後（H1 の前）");
  ok(await tabs(), "A D B C", "タブ");
  await p.locator("#editor").focus(); await p.keyboard.press("Meta+z"); await sleep(800);
  ok(await order(), "A H1 B C H2 D", "⌘Z で元の全部の並び");
  // A を先頭のさらに左（B の前でなく、自分の左）→ 送らない。B を A の前（先頭）へ → B A H1 C H2 D
  up = await drag("B", "A", "l"); await up();
  ok(await order(), "B A H1 C H2 D", "B を先頭へ: 次の見えるタブ A のすぐ前");
  // ドラッグの直後（focus を動かさない）に ⌘Z を押す
  const focus = await p.evaluate(() => { const a = document.activeElement; return a.getAttribute("role") === "tab" ? "tab:" + a.textContent : a.id || a.tagName; });
  ok(focus, "tab:B", "ドラッグの直後の focus は移したタブ B");
  await p.keyboard.press("Meta+z"); await sleep(800);
  ok(await order(), "A H1 B C H2 D", "ドラッグの直後の ⌘Z（focus はそのまま）で戻る");
  await shot("32-hidden-undo-right-after-drag", "B を先頭へドラッグした直後に ⌘Z を押した後");
  await p.keyboard.press("Meta+Shift+z"); await sleep(800);
  ok(await order(), "B A H1 C H2 D", "続けて ⌘⇧Z（focus はタブ）でまた移る");
  await p.keyboard.press("Meta+z"); await sleep(800);
  ok(await order(), "A H1 B C H2 D", "もう一度 ⌘Z で戻す");
  // C を B の左の隙間（自分の左隣）へ → 送らない
  const before = (await moves()).length;
  up = await drag("C", "B", "r"); await up();
  ok((await moves()).length, before, "C を自分の左の隙間へ: 送らない（H1、H2 との前後だけを変える送りをしない）");
  // A を末尾（D の後）へ → H1 B C H2 D A
  up = await drag("A", "D", "r"); await up();
  ok(await order(), "H1 B C H2 D A", "A を末尾へ");
  await p.locator("#editor").focus(); await p.keyboard.press("Meta+z"); await sleep(800);
  ok(await order(), "A H1 B C H2 D", "⌘Z で戻る");
  // メニュー: B の「右へ移す」→ A H1 C B H2 D、C の「左へ移す」は… B の「左へ移す」→ B A H1 C H2 D
  await tab("B").click({ button: "right" }); await sleep(300);
  await p.locator("#tab-menu [data-act=right]").click(); await sleep(800);
  ok(await order(), "A H1 C B H2 D", "B の右へ移す: C の直後（H2 の前）");
  await shot("31-hidden-menu-right", "hid.xlsx で B を右へ移した後");
  console.log("     メニューの後の ⌘Z（focus は移したタブ）");
  await p.keyboard.press("Meta+z"); await sleep(800);
  ok(await order(), "A H1 B C H2 D", "メニューの直後の ⌘Z（focus は移したタブ）で戻る");
  await p.keyboard.press("Control+y"); await sleep(800);
  ok(await order(), "A H1 C B H2 D", "続けて Ctrl+Y（focus はタブ）でやり直す");
  await p.keyboard.press("Meta+z"); await sleep(800);
  ok(await order(), "A H1 B C H2 D", "⌘Z で戻す");
  await tab("B").click({ button: "right" }); await sleep(300);
  await p.locator("#tab-menu [data-act=left]").click(); await sleep(800);
  ok(await order(), "B A H1 C H2 D", "B の左へ移す: A の前");
  await tab("D").click({ button: "right" }); await sleep(300);
  ok(await p.locator("#tab-menu [data-act=right]").getAttribute("aria-disabled"), "true", "D（最後のタブ）は右へ移すが無効");
  await p.keyboard.press("Escape");
  console.log("     送った to: " + JSON.stringify(await moves()));
  await br.close(); process.exit(fail);
})().catch((e) => { console.log("FLOW_ERROR " + String(e.stack || e).split(TOKEN).join("<TOKEN>")); process.exit(2); });
