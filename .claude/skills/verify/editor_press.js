// covers: web/dom.mbt（setup_editing の editor の押し）
// Enter で編集を終えた直後、描画が editor を外す前に前のセルを押しても、そのセルが選ばれ、続けて打った値がそのセルに書かれるか。
// rAF を RAF_DELAY ms 遅らせて、押しが前のセルの上に残った editor に当たる形を毎回作る。/api/validate の返事は 1.5 秒遅らせる。
// make_validation_book.py の valid.xlsx を開いたサーバーで: node editor_press.js <port> <token のファイル> [回数]
// 1 回ごとに「選んだセル 書いたセル 押しを受けた要素」を出す。直っていれば毎回「B3 B3=未着手 editor」で、ほかの行が 1 つでも
// 出たら終了コード 1。3 列目が editor でない回は、遅れの形を作れず何も確かめていないので、それも失敗に数える
// （RAF_DELAY を延ばす。確かめの返事の遅れ 1500ms は RAF_DELAY より長くする。短いと、押しの前に断りの dialog が開く）。
const fs = require("fs");
const http = require("http");
const bp = require("./browser_paths.js");
const [port, tokenFile, times = "5"] = process.argv.slice(2);
const token = fs.readFileSync(tokenFile, "utf8").trim();
const rafDelay = process.env.RAF_DELAY || "500";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const req = (method, p, body) => new Promise((res) => {
  const q = http.request(`http://127.0.0.1:${port}${p}`, { method, headers: { "x-xcel-token": token, "content-type": "application/json" } }, (r) => {
    let b = ""; r.on("data", (c) => (b += c)); r.on("end", () => res(JSON.parse(b || "{}")));
  });
  if (body) q.write(JSON.stringify(body));
  q.end();
});
(async () => {
  const br = await bp.chromium().launch({ executablePath: bp.chromePath() });
  let failed = 0;
  for (let n = 0; n < Number(times); n++) {
    await req("POST", "/api/set", { sheet: "V", cells: ["B3", "B4"].map((at) => ({ at, value: null })) });
    const ctx = await br.newContext({ viewport: { width: 1280, height: 800 } });
    await ctx.addInitScript((d) => {
      const raf = window.requestAnimationFrame.bind(window);
      window.requestAnimationFrame = (f) => raf((t) => setTimeout(() => f(t), Number(d)));
      document.addEventListener("mousedown", (e) => { window.__pressed = e.target.id || e.target.tagName; }, true);
      // 確かめの返事を遅らせる（返事が先に届くと、断りの dialog が押しを受ける）
      const f = window.fetch;
      window.fetch = (u, o) => String(u).includes("/api/validate") ? new Promise((r) => setTimeout(r, 1500)).then(() => f(u, o)) : f(u, o);
    }, rafDelay);
    const page = await ctx.newPage();
    const errs = [];
    page.on("pageerror", (e) => errs.push(String(e).slice(0, 120)));
    await page.goto(`http://127.0.0.1:${port}/#k=${token}`);
    await page.waitForSelector("#tabs [role=tab]");
    await sleep(1500);
    const b = await page.evaluate(() => { const x = document.getElementById("scroller").getBoundingClientRect(); return { left: x.left, top: x.top }; });
    const b3 = [b.left + 46 + 64 + 32, b.top + 22 + 40 + 10];
    await page.mouse.click(...b3); await sleep(1500);
    // 打って editor が .editing で B3 の上に出るまで待ち、Enter の直後（次の描画の前）に B3 を押す
    await page.keyboard.type("無い"); await sleep(1500);
    await page.keyboard.press("Enter");
    await page.mouse.click(...b3);
    const addr = await page.evaluate(() => document.getElementById("addr").textContent);
    await page.keyboard.type("未着手"); await page.keyboard.press("Enter");
    // 確かめの返事と書き込みを待つ（Date.now で待つと、機械が眠ったときに返事の前に読む）
    let cells = {};
    for (let i = 0; i < 60; i++) {
      await sleep(250);
      cells = { B3: (await req("GET", "/api/cell?name=V&at=B3")).input, B4: (await req("GET", "/api/cell?name=V&at=B4")).input };
      if (cells.B3 || cells.B4) break;
    }
    const pressed = await page.evaluate(() => window.__pressed);
    const line = [addr, Object.entries(cells).filter(([, v]) => v).map(([k, v]) => `${k}=${v}`).join(",") || "-", pressed, errs.length ? "errors=" + errs.join("|") : ""].join(" ").trim();
    if (line !== "B3 B3=未着手 editor") failed++;
    console.log(line);
    await ctx.close();
  }
  await br.close();
  process.exit(failed ? 1 : 0);
})();
