// covers: web/history.mbt, web/sheets_ui.mbt, web/dom_sheets.mbt, cmd/xcel-serve/sheets.mbt, src/view/sheets.mbt, src/core/book_edit.mbt, src/formula/sheets.mbt, src/calc/edits.mbt, src/core/sheets.mbt
// 3D 参照の端を入れ替えて式を書き換えた並べ替えは元に戻すの歩を積まず（undoable が偽）、帯に知らせ、⌘Z はその前の歩を戻すか。
// 端を入れ替えない並べ替えは、⌘Z で並びも値も元に戻るか。
// 使い方: node f4_undo_3d.js <ビルドした木> <ポート> <ブックのフォルダ> <出力のフォルダ>（ms.xlsx を作り直した直後に開いたサーバー）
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
const formulas = async () => { const o = {}; for (const a of ["A1", "A2", "A6"]) o[a] = (await api(`/api/cell?name=Sheet1&at=${a}`)).input; return o; };
const values = async () => (await api("/api/cells?name=Sheet1&r=0&c=0")).cells.filter((c) => c[1] === 0).map((c) => c[2]);
const order = async () => (await api("/api/book")).sheets.map((s) => s.name).join(" ");
(async () => {
  const br = await bp.chromium().launch({ executablePath: bp.chromePath() });
  const ctx = await br.newContext({ viewport: { width: 1280, height: 800 } });
  await ctx.addInitScript(() => { if (window.__wrapped) return; window.__wrapped = true; window.__posts = []; const f = window.fetch; window.fetch = (u, o) => { if (o && o.method && o.method !== "GET") window.__posts.push([String(u).replace(/^https?:\/\/[^/]+/, ""), o.body]); return f(u, o); }; });
  const p = await ctx.newPage();
  await p.goto(`http://127.0.0.1:${PORT}/#k=${TOKEN}`);
  await p.waitForSelector("#tabs [role=tab]"); await sleep(800);
  const tab = (n) => p.getByRole("tab", { name: n, exact: true });
  const status = () => p.evaluate(() => { const s = document.getElementById("status"); return s.hidden ? "" : document.getElementById("status-text").textContent; });
  const moves = () => p.evaluate(() => window.__posts.filter((x) => x[0].includes("/api/sheets/move")).map((x) => JSON.parse(x[1])));
  const shot = async (name, state) => { const f = path.join(OUT, name + ".png"); await p.screenshot({ path: f }); fs.appendFileSync(path.join(OUT, "shots.tsv"), `${f}\t${REV}\t${state}\n`); };
  const drag = async (from, after) => {
    const a = await tab(from).boundingBox(), b = await tab(after).boundingBox();
    await p.mouse.move(a.x + a.width / 2, a.y + a.height / 2); await p.mouse.down();
    await p.mouse.move(b.x + b.width + 2, b.y + b.height / 2, { steps: 8 }); await p.mouse.up(); await sleep(900);
  };
  await tab("Sheet1").click(); await sleep(400);
  const f0 = await formulas(), v0 = await values(), o0 = await order();
  console.log("前: " + JSON.stringify(f0) + " " + JSON.stringify(v0));

  console.log("--- 1. 前の歩（Sheet1 の C1 に 5 を打つ）の後に、端を入れ替える並べ替え");
  const g = await p.evaluate(() => { const r = document.getElementById("scroller").getBoundingClientRect(); return { left: r.left, top: r.top }; });
  await p.mouse.click(g.left + 46 + 64 * 2 + 32, g.top + 22 + 10); await sleep(200);
  await p.keyboard.type("5"); await p.keyboard.press("Enter"); await sleep(700);
  ok((await api("/api/cell?name=Sheet1&at=C1")).input, "5", "C1 に 5");
  await drag("Sheet2", "Sheet6");
  ok(await order(), "Sheet1 Sheet3 Sheet4 Sheet5 Sheet6 Sheet2 Hid", "Sheet2 を Sheet6 の後ろへ");
  const f1 = await formulas();
  ok(f1, { A1: "=SUM(Sheet3:Sheet4!A1)", A2: "=SUM(Sheet3:Sheet6!A1)", A6: "=SHEETS(Sheet3:Sheet4!A1)" }, "端を隣に替えた");
  { const st = await status(); ok(st.includes("元に戻せない"), true, "帯に元に戻せない知らせ: " + st); }
  await shot("21-unundoable-notice", "Sheet2 を Sheet6 の後ろへドラッグした後の、元に戻せない知らせ");
  const n = (await moves()).length;
  // ドラッグの直後（focus はタブ）の ⌘Z
  await p.keyboard.press("Meta+z"); await sleep(900);
  ok((await moves()).length, n, "⌘Z でシートの並べ替えを送らない");
  ok(await order(), "Sheet1 Sheet3 Sheet4 Sheet5 Sheet6 Sheet2 Hid", "並びは変わらない");
  ok((await api("/api/cell?name=Sheet1&at=C1")).input, "", "その前の歩（C1 の 5）が戻る");
  ok(await formulas(), f1, "式は書き換えた後のまま");
  await shot("22-undo-skips-move", "元に戻せない並べ替えの後に ⌘Z（C1 の書き込みが戻る）");

  console.log("--- 2. 端を入れ替えない並べ替え（Sheet4 を Sheet5 の後ろへ）は戻る");
  // 1 で書き換えた式は戻らないので、ブックの状態を測り直す
  const f2 = await formulas(), v2 = await values(), o2 = await order();
  await drag("Sheet4", "Sheet5");
  ok(await order(), "Sheet1 Sheet3 Sheet5 Sheet4 Sheet6 Sheet2 Hid", "Sheet4 を Sheet5 の後ろへ");
  const v3 = await values();
  console.log("     並べ替えた後の値: " + JSON.stringify(v3) + "（前 " + JSON.stringify(v2) + "）");
  ok(JSON.stringify(v3) !== JSON.stringify(v2), true, "値が変わる（Sheet3:Sheet4 に Sheet5 が入る）");
  ok(await formulas(), f2, "式の綴りは変えない");
  ok(await status(), "", "知らせは出ない");
  await p.keyboard.press("Meta+z"); await sleep(900);
  ok(await order(), o2, "⌘Z で並びが戻る");
  ok(await values(), v2, "⌘Z で値も戻る");
  ok(await formulas(), f2, "式も同じ");
  await shot("23-undo-plain-move", "端を入れ替えない並べ替えを ⌘Z で戻した後");
  await p.keyboard.press("Meta+Shift+z"); await sleep(900);
  ok(await order(), "Sheet1 Sheet3 Sheet5 Sheet4 Sheet6 Sheet2 Hid", "⌘⇧Z でまた移る");
  ok(await values(), v3, "やり直した値");
  console.log("     送った move: " + JSON.stringify(await moves()));
  await br.close(); process.exit(fail);
})().catch((e) => { console.log("FLOW_ERROR " + String(e.stack || e).split(TOKEN).join("<TOKEN>")); process.exit(2); });
