// covers: web/**/*.mbt, src/view/route.mbt, cmd/xcel-serve/*.mbt, cmd/xcel/*.mbt
// 使い方: node route_sse_flow.js <版の名前> <ポート> <ブックのフォルダ> <xcel.exe> <出力のフォルダ> [<サーバーの PID>]
// サーバーの PID（起こしたときに控えた $!）を渡せば、流れが失敗しても終わりに止める。
// make_special_book.py の special.xlsx を開いた xcel-serve に対し、A（記号の名前のシート）、B（CLI からの変更と SSE）、
// C（コピーの点線）、D（画面が送った要求）を流し、<出力>/result.json と画像を書く。トークンは書き出さない。
const fs = require("fs");
const path = require("path");
const http = require("http");
const { execFileSync } = require("child_process");

const [label, port, bookDir, xcelExe, outDir, serverPid] = process.argv.slice(2);
// 止めるのは起こしたときに控えた PID だけ。0 と負の数はプロセスグループを指すので、正の整数のほかは断る
if (serverPid !== undefined && !/^[1-9][0-9]*$/.test(serverPid)) {
  console.log(`サーバーの PID が正の整数でない: ${serverPid}`);
  process.exit(2);
}
// トークンと playwright は流れの中で読む（読めずに落ちても finally でサーバーを止める）
let token = null;
let chromium = null;
const base = `http://127.0.0.1:${port}`;
const mask = (s) => (token ? s.split(token).join("<TOKEN>") : s);
const book = "special.xlsx";
const res = { label, steps: [], requests: [], console: [], sse: [] };
const step = (name, data) => { res.steps.push({ name, ...data }); };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function api(method, p, body) {
  return new Promise((resolve) => {
    const req = http.request(base + p, { method, headers: { "x-xcel-token": token, "content-type": "application/json" } }, (r) => {
      let b = ""; r.on("data", (c) => (b += c)); r.on("end", () => resolve({ status: r.statusCode, body: b }));
    });
    req.on("error", (e) => resolve({ status: -1, body: String(e) }));
    if (body) req.write(JSON.stringify(body));
    req.end();
  });
}
async function cellInput(sheet, at) {
  const r = await api("GET", `/api/cell?name=${encodeURIComponent(sheet)}&at=${at}`);
  try { const j = JSON.parse(r.body); return j.input ?? j; } catch { return `${r.status} ${r.body.slice(0, 120)}`; }
}
async function sheetNames() {
  const r = await api("GET", "/api/book");
  return JSON.parse(r.body).sheets.map((s) => (typeof s === "string" ? s : s.name));
}
function cli(args) {
  try {
    const out = execFileSync(xcelExe, args, { cwd: bookDir, env: { ...process.env, XCEL_PORT: port }, encoding: "utf8" });
    return { code: 0, out: mask(out).slice(0, 300) };
  } catch (e) { return { code: e.status, out: mask(String(e.stdout || "")).slice(0, 200), err: mask(String(e.stderr || "")).slice(0, 300) }; }
}

// SSE を Node で聞き、event の名前と data の主な欄を記録する
function listenSse() {
  const req = http.get(`${base}/api/events?k=${token}`, (r) => {
    let buf = "";
    r.on("data", (c) => {
      buf += c;
      let i;
      while ((i = buf.indexOf("\n\n")) >= 0) {
        const frame = buf.slice(0, i); buf = buf.slice(i + 2);
        const ev = (frame.match(/^event: (.*)$/m) || [])[1] || "(none)";
        const data = (frame.match(/^data: (.*)$/m) || [])[1] || "";
        res.sse.push({ ev, data: mask(data).slice(0, 200) });
      }
    });
  });
  return req;
}

// chrome-headless-shell の置き場。XCEL_VERIFY_CHROME が無ければ、ms-playwright の置き場の一番新しい版
function chromePath() {
  if (process.env.XCEL_VERIFY_CHROME) return process.env.XCEL_VERIFY_CHROME;
  const root = path.join(process.env.HOME, "Library/Caches/ms-playwright");
  if (!fs.existsSync(root)) throw new Error("ms-playwright の置き場が無い。XCEL_VERIFY_CHROME で chrome-headless-shell を渡す");
  const shells = fs.readdirSync(root).filter((d) => d.startsWith("chromium_headless_shell-"))
    .sort((a, b) => Number(b.split("-")[1]) - Number(a.split("-")[1]));
  for (const d of shells) {
    for (const sub of fs.readdirSync(path.join(root, d))) {
      const exe = path.join(root, d, sub, "chrome-headless-shell");
      if (fs.existsSync(exe)) return exe;
    }
  }
  throw new Error("chrome-headless-shell が無い。XCEL_VERIFY_CHROME で渡す");
}

let sse = null;
let browser = null;
(async () => {
  fs.mkdirSync(outDir, { recursive: true });
  token = fs.readFileSync(path.join(process.env.HOME, ".cache/xcel/token"), "utf8").trim();
  // playwright は XCEL_VERIFY_PLAYWRIGHT（playwright のフォルダ）で渡す。無ければ playwright-cli に同梱のものを使う
  ({ chromium } = require(process.env.XCEL_VERIFY_PLAYWRIGHT || path.join(execFileSync("npm", ["root", "-g"], { encoding: "utf8" }).trim(), "@playwright/cli/node_modules/playwright")));
  sse = listenSse();
  browser = await chromium.launch({ executablePath: chromePath() });
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
  await ctx.grantPermissions(["clipboard-read", "clipboard-write"], { origin: base });
  const page = await ctx.newPage();
  page.on("request", (r) => {
    const u = r.url();
    if (!u.startsWith(base)) return;
    const p = mask(u.slice(base.length));
    if (p === "/app.js" || p === "/" || p.startsWith("/#")) return;
    res.requests.push(r.method() === "POST" ? `POST ${p} ${mask(r.postData() || "")}` : `GET ${p}`);
  });
  page.on("console", (m) => { if (m.type() === "error" || m.type() === "warning") res.console.push(`${m.type()}: ${mask(m.text())}`); });
  page.on("pageerror", (e) => res.console.push(`pageerror: ${mask(String(e))}`));
  page.on("response", (r) => { if (r.url().startsWith(base) && r.status() >= 400) res.console.push(`http ${r.status()} ${mask(r.url().slice(base.length))}`); });

  await page.goto(`${base}/#k=${token}`);
  await page.getByRole("tab", { name: "A&B", exact: true }).waitFor();
  await sleep(800);
  const shot = async (name) => { await page.screenshot({ path: path.join(outDir, `${name}.png`) }); };
  const sc = async () => page.evaluate(() => { const r = document.getElementById("scroller").getBoundingClientRect(); return { x: r.left, y: r.top }; });
  const cellXY = async (c, r) => { const s = await sc(); return [s.x + 46 + 64 * c + 32, s.y + 22 + 20 * (r - 1) + 10]; };
  const rowHead = async (r) => { const s = await sc(); return [s.x + 20, s.y + 22 + 20 * (r - 1) + 10]; };
  const clickCell = async (c, r) => { const [x, y] = await cellXY(c, r); await page.mouse.click(x, y); await sleep(250); };
  const text = async (sel) => page.evaluate((s) => { const e = document.querySelector(s); return e ? (e.value !== undefined && e.tagName === "INPUT" ? e.value : e.textContent.trim()) : null; }, sel);
  const tab = (n) => page.getByRole("tab", { name: n, exact: true });
  const mark = (name) => res.requests.push(`---- ${name}`);

  // ---------- A ----------
  const names = ["A&B", "売上 2024", "q#%+", "it's (1)!", "😀 絵"];
  for (let i = 0; i < names.length; i++) {
    const n = names[i], k = i + 1;
    mark(`A open ${n}`);
    await tab(n).click(); await sleep(600);
    await clickCell(0, 1);
    const a1 = await text("#addr");
    const input1 = await page.locator("#input").inputValue().catch(() => null);
    await page.evaluate(() => { document.getElementById("scroller").scrollTop = 2900; }); await sleep(600);
    await page.evaluate(() => { document.getElementById("scroller").scrollLeft = 1700; }); await sleep(600);
    await page.evaluate(() => { const s = document.getElementById("scroller"); s.scrollTop = 0; s.scrollLeft = 0; }); await sleep(400);
    mark(`A edit ${n}`);
    await clickCell(3, 1);
    await page.keyboard.type(`w${k}&#+`); await page.keyboard.press("Enter"); await sleep(500);
    const d1 = await cellInput(n, "D1");
    mark(`A insert row ${n}`);
    let [hx, hy] = await rowHead(2);
    await page.mouse.click(hx, hy, { button: "right" }); await sleep(300);
    await page.locator("#line-menu [data-act=insert]").click(); await sleep(600);
    const a3After = await cellInput(n, "A3");
    mark(`A delete row ${n}`);
    [hx, hy] = await rowHead(2);
    await page.mouse.click(hx, hy, { button: "right" }); await sleep(300);
    await page.locator("#line-menu [data-act=delete]").click(); await sleep(600);
    const a2After = await cellInput(n, "A2");
    const a150 = await cellInput(n, "A150");
    step(`A ${n}`, { selected: await tab(n).getAttribute("aria-selected"), addr: a1, input_A1: input1, D1: d1, A3_after_insert: a3After, A2_after_delete: a2After, A150: a150 });
    await shot(`A-${k}`);
  }
  // 名前の変更
  mark("A rename");
  await tab("q#%+").dblclick(); await sleep(300);
  await page.keyboard.press("Meta+a"); await page.keyboard.type("q#%+ r&n"); await page.keyboard.press("Enter"); await sleep(800);
  await tab("q#%+ r&n").click(); await sleep(500);
  await clickCell(4, 1); await page.keyboard.type("after-rename"); await page.keyboard.press("Enter"); await sleep(500);
  step("A rename", { sheets: await sheetNames(), E1: await cellInput("q#%+ r&n", "E1"), status: await text("#status-text") });
  await shot("A-rename");
  // 検索と置換
  mark("A find");
  await tab("A&B").click(); await sleep(500); await clickCell(5, 6);
  await page.keyboard.press("Meta+f"); await sleep(200);
  await page.locator("#find-q").fill("apple"); await sleep(400); await page.keyboard.press("Enter"); await sleep(500);
  const findCount = await text("#find-count"); const findAddr = await text("#addr");
  await page.locator("#find-q").fill("w1&#+"); await sleep(400); await page.keyboard.press("Enter"); await sleep(500);
  const findCount2 = await text("#find-count"); const findAddr2 = await text("#addr");
  mark("A replace");
  await page.locator("#find-q").fill("apple"); await sleep(300);
  await page.locator("#find-q").press("Control+h"); await sleep(300);
  await page.locator("#find-with").fill("pear+&"); await sleep(200);
  await page.locator("#find-replace-all").click(); await sleep(700);
  step("A find/replace", { findCount, findAddr, findCount2, findAddr2, status: await text("#status-text"), B2: await cellInput("A&B", "B2"), other_B2: await cellInput("売上 2024", "B2") });
  await shot("A-replace");
  // `/` と `?` と `%` を含む探す文字（Route::url は `/` を逃がさない）
  mark("A find slash");
  await api("POST", "/api/set", { sheet: "A&B", cells: [{ at: "B5", value: "x/y?z% #" }] }); await sleep(500);
  await page.locator("#find-close").click().catch(() => {}); await sleep(200);
  await clickCell(5, 6);
  await page.keyboard.press("Meta+f"); await sleep(200);
  await page.locator("#find-q").fill("x/y?z%"); await sleep(400); await page.keyboard.press("Enter"); await sleep(600);
  const slashAddr = await text("#addr"), slashCount = await text("#find-count");
  await clickCell(5, 6);
  await page.locator("#find-q").fill("/"); await sleep(400); await page.keyboard.press("Enter"); await sleep(600);
  step("A find slash", { slashAddr, slashCount, slashOnlyAddr: await text("#addr"), slashOnlyCount: await text("#find-count"), status: await text("#status-text") });
  await shot("A-find-slash");
  await page.keyboard.press("Escape"); await page.locator("#find-close").click().catch(() => {}); await sleep(300);

  // ---------- B ----------
  const S = "売上 2024";
  await tab(S).click(); await sleep(600); await clickCell(5, 10);
  const snap = async () => page.evaluate(() => ({
    notice: document.getElementById("notice")?.hidden ? null : document.getElementById("notice-text")?.textContent,
    agent: document.getElementById("agent-toggle")?.getAttribute("aria-label"),
    save: document.querySelector("#save .label")?.textContent,
    title: document.title.slice(0, 2),
    comments: document.getElementById("comments-toggle")?.textContent.trim(),
    status: document.getElementById("status")?.hidden ? null : document.getElementById("status-text")?.textContent,
  }));
  const bstep = async (name, args) => {
    mark(`B ${name}`);
    const before = res.requests.length;
    const r = cli(args); await sleep(900);
    const got = await snap();
    const fetched = res.requests.slice(before).filter((x) => x.startsWith("GET")).map((x) => x.replace(/\?.*/, "")).reduce((m, x) => ((m[x] = (m[x] || 0) + 1), m), {});
    step(`B ${name}`, { cli: r.code, ...got, fetched });
    await shot(`B-${name}`);
  };
  await bstep("set-visible", ["set", book, "--sheet", S, "B1", "vis"]);
  step("B set-visible value", { B1: await cellInput(S, "B1"), input_bar: await page.locator("#input").inputValue().catch(() => null) });
  await bstep("set-far", ["set", book, "--sheet", S, "A300", "far-x"]);
  await bstep("insert-rows", ["insert-rows", book, "--sheet", S, "1"]);
  await bstep("move", ["move", book, "--sheet", S, "A2:A4", "H2"]);
  await bstep("sort", ["sort", book, "--sheet", S, "H2:H4", "--key", "H:desc"]);
  // コメント（画面と同じ口に人として付け、CLI で返事）
  mark("B comment add");
  const cr = await api("POST", "/api/comments", { sheet: S, range: "C3", text: "見て" });
  let cid = null; try { const j = JSON.parse(cr.body); cid = j.id || (j.comment && j.comment.id); } catch {}
  await sleep(700);
  step("B comment add", { status: cr.status, cid: cid ? "ok" : cr.body.slice(0, 200), ...(await snap()) });
  await bstep("reply", ["reply", book, cid || "c1", "C3 を直した"]);
  await page.locator("#comments-toggle").click(); await sleep(600);
  step("B comment panel", { list: (await text("#comments"))?.slice(0, 200) });
  await shot("B-comments");
  await page.locator("#comments-toggle").click(); await sleep(300);
  await bstep("save", ["save", book]);
  await page.locator("#agent-toggle").click(); await sleep(700);
  step("B agent list", { list: (await text("#agent-list"))?.slice(0, 400) });
  await shot("B-agent");
  await page.locator("#agent-toggle").click(); await sleep(300);

  // ---------- C ----------
  await tab("A&B").click(); await sleep(600);
  await page.evaluate(() => { const s = document.getElementById("scroller"); s.scrollTop = 0; s.scrollLeft = 0; }); await sleep(300);
  const edge = async () => page.evaluate(() => {
    const g = document.getElementById("grid"), s = document.getElementById("scroller").getBoundingClientRect(), gr = g.getBoundingClientRect();
    const sx = g.width / gr.width, sy = g.height / gr.height;
    const y = Math.round((s.top + 22 + 20 * 5 - gr.top) * sy); // 6 行目の上の辺
    const x0 = Math.round((s.left + 46 + 64 * 1 - gr.left) * sx), x1 = Math.round((s.left + 46 + 64 * 3 - gr.left) * sx);
    const d = g.getContext("2d").getImageData(x0, y - 1, x1 - x0, 9).data;
    return Array.from(d).join(",");
  });
  const diff = (a, b) => { const x = a.split(","), y = b.split(","); let n = 0; for (let i = 0; i < x.length; i += 4) if (x[i] !== y[i] || x[i + 1] !== y[i + 1] || x[i + 2] !== y[i + 2]) n++; return n; };
  await clickCell(5, 12); await sleep(300);
  const base0 = await edge();
  const copyRange = async () => {
    await clickCell(1, 6);
    await page.keyboard.down("Shift"); await clickCell(2, 7); await page.keyboard.up("Shift");
    await page.keyboard.press("Meta+c"); await sleep(300); await clickCell(5, 12); await sleep(300);
  };
  const cases = [
    ["set", ["set", book, "--sheet", "A&B", "--cells", JSON.stringify({ A20: "z", J30: "m", J40: "2", J41: "1" })]],
    ["format", ["format", book, "--sheet", "A&B", "H20", "--bold"]],
    ["set-other-sheet", ["set", book, "--sheet", S, "A20", "z"]],
    ["insert-rows-below", ["insert-rows", book, "--sheet", "A&B", "30"]],
    ["move", ["move", book, "--sheet", "A&B", "J30", "K30"]],
    ["sort", ["sort", book, "--sheet", "A&B", "J40:J41", "--key", "J"]],
    ["merge", ["merge", book, "--sheet", "A&B", "M1:N1"]],
    ["col-width", ["col-width", book, "--sheet", "A&B", "P", "15"]],
    ["hide-rows", ["hide-rows", book, "--sheet", "A&B", "40"]],
    ["add-sheet", ["add-sheet", book, "New&#"]],
  ];
  const cres = {};
  for (const [nm, args] of cases) {
    mark(`C ${nm}`);
    await copyRange();
    const withClip = diff(base0, await edge());
    const r = cli(args); await sleep(900);
    cres[nm] = { cli: r.code, err: r.err, marquee_before: withClip, marquee_after: diff(base0, await edge()) };
    await page.keyboard.press("Escape"); await sleep(200);
  }
  step("C marquee", cres);
  await copyRange(); await shot("C-copied");

  res.sseCount = res.sse.length;
  await sleep(500);
  fs.writeFileSync(path.join(outDir, "result.json"), JSON.stringify(res, null, 1));
  console.log("done", label);
})()
  .catch((e) => {
    console.log("fatal", mask(String(e)));
    process.exitCode = 1;
    try { fs.writeFileSync(path.join(outDir, "result.json"), JSON.stringify({ ...res, fatal: mask(String(e.stack || e)) }, null, 1)); } catch (w) { console.log("result.json を書けなかった:", String(w)); }
  })
  .finally(async () => {
    // 成功でも失敗でも、SSE、ブラウザ、渡されたサーバーを止める（サーバーは控えた PID だけを止める）
    if (sse) sse.destroy();
    if (browser) await browser.close().catch(() => {});
    if (serverPid !== undefined) { try { process.kill(Number(serverPid)); } catch (e) { console.log("サーバーを止められなかった:", String(e)); } }
  });
