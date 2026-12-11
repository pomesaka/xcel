// covers: web/sheets_ui.mbt, web/main.mbt, web/history.mbt, web/dom_sheets.mbt, cmd/xcel-serve/sheets.mbt
// 画面と CLI で並べ替えたときと、CLI で 3D 参照の端のシートを消したときに、今のシートの式（3D 参照、SHEET）の値が変わったら、格子が値を取り直すか。CLI の並べ替え（ほかの書き手）と比べる。
// 判定は /api/cells の取得の数（performance の resource）と、画像（格子の A 列）。
// 使い方: node f6_refresh.js <ビルドした木> <ポート> <ブックのフォルダ> <出力のフォルダ>（ms.xlsx を作り直した直後に開いたサーバー）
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
const ok = (got, want, what) => { const g = JSON.stringify(got), w = JSON.stringify(want); if (g === w) console.log(`OK   ${what} (${g})`); else { console.log(`NG   ${what}: got ${g} want ${w}`); fail = 1; } };
const api = (p) => new Promise((resolve) => { http.get(`http://127.0.0.1:${PORT}${p}`, { headers: { "x-xcel-token": TOKEN } }, (r) => { let b = ""; r.on("data", (c) => (b += c)); r.on("end", () => resolve(JSON.parse(b))); }); });
const values = async () => (await api("/api/cells?name=Sheet1&r=0&c=0")).cells.filter((c) => c[1] === 0).map((c) => c[2]);
(async () => {
  const br = await bp.chromium().launch({ executablePath: bp.chromePath() });
  const p = await (await br.newContext({ viewport: { width: 1280, height: 800 } })).newPage();
  await p.goto(`http://127.0.0.1:${PORT}/#k=${TOKEN}`);
  await p.waitForSelector("#tabs [role=tab]"); await sleep(800);
  const tab = (n) => p.getByRole("tab", { name: n, exact: true });
  const cellsGets = () => p.evaluate(() => performance.getEntriesByType("resource").filter((e) => e.name.includes("/api/cells?name=Sheet1")).length);
  const shot = async (name, state) => { const f = path.join(OUT, name + ".png"); await p.screenshot({ path: f, clip: { x: 0, y: 0, width: 640, height: 300 } }); fs.appendFileSync(path.join(OUT, "shots.tsv"), `${f}\t${REV}\t${state}\n`); };
  await tab("Sheet1").click(); await sleep(500);
  // 1. CLI（ほかの書き手）で Sheet6 を 5 番目へ: A2 20→15、A5 5→6、A7 12→18
  let n = await cellsGets();
  execFileSync(path.join(TREE, "_build/native/release/build/cmd/xcel/xcel.exe"), ["move-sheet", "ms.xlsx", "Sheet6", "5"], { cwd: DIR, env: { ...process.env, XCEL_PORT: PORT } });
  await sleep(2500);
  console.log("     サーバーの値: " + JSON.stringify(await values()));
  ok((await cellsGets()) > n, true, "CLI の並べ替えの後に Sheet1 の塊を取り直す");
  await shot("40-cli-move-grid", "CLI で Sheet6 を Sheet4 の後ろへ移して 2.5 秒後の Sheet1 の格子（サーバーは A2 15、A5 6、A7 18）");
  // 2. 画面で Sheet6 を末尾（Sheet5 の後ろ）へ戻す: A2 15→20、A5 6→5、A7 18→12
  n = await cellsGets();
  const a = await tab("Sheet6").boundingBox(), b = await tab("Sheet5").boundingBox();
  await p.mouse.move(a.x + a.width / 2, a.y + a.height / 2); await p.mouse.down();
  await p.mouse.move(b.x + b.width + 2, b.y + b.height / 2, { steps: 8 }); await p.mouse.up(); await sleep(2500);
  console.log("     サーバーの値: " + JSON.stringify(await values()));
  ok((await cellsGets()) > n, true, "画面のドラッグの後に Sheet1 の塊を取り直す");
  await shot("41-own-move-grid", "画面で Sheet6 を Sheet5 の後ろへ戻して 2.5 秒後の Sheet1 の格子（サーバーは A2 20、A5 5、A7 12）");
  // 3. CLI で 3D 参照の端のシート Sheet6 を消す: A2 Sheet2:Sheet6 は Sheet2:Sheet5 に寄り 20→14、SHEETS() 7→6
  n = await cellsGets();
  execFileSync(path.join(TREE, "_build/native/release/build/cmd/xcel/xcel.exe"), ["delete-sheet", "ms.xlsx", "Sheet6"], { cwd: DIR, env: { ...process.env, XCEL_PORT: PORT } });
  await sleep(2500);
  console.log("     サーバーの値: " + JSON.stringify(await values()));
  ok((await cellsGets()) > n, true, "端のシートの削除の後に Sheet1 の塊を取り直す");
  await shot("42-delete-endpoint-grid", "CLI で Sheet6（3D 参照の端）を消して 2.5 秒後の Sheet1 の格子（サーバーは A2 14、A4 6）");
  await br.close(); process.exit(fail);
})().catch((e) => { console.log("FLOW_ERROR " + String(e.stack || e).split(TOKEN).join("<TOKEN>")); process.exit(2); });
