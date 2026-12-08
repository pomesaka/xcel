// covers: none
// 2 つの版を比べる流れ（compare/f*.js）の共通: サーバーの起動と停止、API、CLI、ブラウザ。トークンは出力に書かない。
// 置き場 XCEL_COMPARE_DIR の下に、版ごとの写した木 <版>/（release でビルドしたもの）と HOME の home-<版>/ を置く。
// 流れの使い方: node <流れ>.js <版> <ポート> <ブックのフォルダ> <ブック> <出力のフォルダ>。<出力>/obs.json を書く。
const fs = require("fs");
const path = require("path");
const http = require("http");
const { execFileSync } = require("child_process");
const browserPaths = require("../browser_paths.js");
const D = process.env.XCEL_COMPARE_DIR;
if (!D) throw new Error("XCEL_COMPARE_DIR に、版ごとの木と home-<版> を置いたフォルダを渡す");
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

class Ctx {
  constructor(v, port, dir, book, out) {
    this.v = v; this.port = port; this.dir = dir; this.book = book; this.out = out;
    this.obs = []; this.pids = [];
    fs.mkdirSync(out, { recursive: true });
  }
  start() {
    const pid = execFileSync(path.join(__dirname, "serve.sh"), [this.v, String(this.port), this.dir, this.book], { encoding: "utf8" }).trim();
    if (!/^[1-9][0-9]*$/.test(pid)) throw new Error("start failed: " + pid);
    this.pid = Number(pid); this.pids.push(this.pid);
    this.token = fs.readFileSync(path.join(D, "home-" + this.v, ".cache/xcel/token"), "utf8").trim();
    return this.pid;
  }
  stop() {
    if (!this.pid) return;
    try { process.kill(this.pid); } catch {}
    this.pid = null;
    execFileSync(path.join(__dirname, "mask_log.sh"), [path.join(this.dir, `serve-${this.port}.log`)]);
  }
  mask(s) { s = String(s); return this.token ? s.split(this.token).join("<TOKEN>") : s; }
  rec(name, value) { this.obs.push({ name, value }); }
  api(method, p, body, headers = {}) {
    return new Promise((resolve) => {
      const req = http.request(`http://127.0.0.1:${this.port}${p}`, { method, headers: { "x-xcel-token": this.token, "content-type": "application/json", ...headers } }, (r) => {
        let b = ""; r.on("data", (c) => (b += c)); r.on("end", () => { let j = null; try { j = JSON.parse(b); } catch {} resolve({ status: r.statusCode, body: b, json: j }); });
      });
      req.on("error", (e) => resolve({ status: -1, body: String(e), json: null }));
      if (body) req.write(typeof body === "string" ? body : JSON.stringify(body));
      req.end();
    });
  }
  async input(sheet, at) { const r = await this.api("GET", `/api/cell?name=${encodeURIComponent(sheet)}&at=${at}`); return r.json ? r.json.input : r.status; }
  cli(args, opts = {}) {
    const exe = path.join(D, this.v, "_build/native/release/build/cmd/xcel/xcel.exe");
    const env = { ...process.env, HOME: path.join(D, "home-" + this.v) };
    if (!opts.file) env.XCEL_PORT = String(this.port);
    try { const o = execFileSync(exe, args, { cwd: this.dir, env, encoding: "utf8", input: opts.input }); return { code: 0, out: this.mask(o) }; }
    catch (e) { return { code: e.status, out: this.mask(e.stdout || ""), err: this.mask(e.stderr || "") }; }
  }
  async browser(w = 1280, h = 800) {
    this.br = await browserPaths.chromium().launch({ executablePath: browserPaths.chromePath() });
    this.context = await this.br.newContext({ viewport: { width: w, height: h } });
    await this.context.grantPermissions(["clipboard-read", "clipboard-write"]);
    await this.context.addInitScript(INIT);
    const page = await this.context.newPage();
    this.consoleErrs = [];
    page.on("console", (m) => { if (m.type() === "error") this.consoleErrs.push(this.mask(m.text()).slice(0, 200)); });
    page.on("pageerror", (e) => this.consoleErrs.push("pageerror " + this.mask(String(e)).slice(0, 200)));
    this.page = page;
    await page.goto(`http://127.0.0.1:${this.port}/#k=${this.token}`);
    await page.waitForSelector("#tabs [role=tab]");
    await sleep(700);
    return page;
  }
  async shot(name) { await this.page.screenshot({ path: path.join(this.out, name + ".png") }); }
  async el(sel, prop) { return this.page.evaluate(([s, p]) => { const e = document.querySelector(s); if (!e) return null; return p.split(".").reduce((o, k) => (o == null ? o : o[k]), e); }, [sel, prop]); }
  async attr(sel, a) { return this.page.evaluate(([s, a]) => { const e = document.querySelector(s); return e ? e.getAttribute(a) : "(none)"; }, [sel, a]); }
  async visible(sel) { return this.page.evaluate((s) => { const e = document.querySelector(s); if (!e) return "(none)"; if (e.hidden) return false; const cs = getComputedStyle(e); if (cs.display === "none" || cs.visibility === "hidden") return false; const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; }, sel); }
  async state() { return this.page.evaluate(() => { const g = (id) => document.getElementById(id); const ed = g("editor"); return { addr: g("addr") && g("addr").textContent, input: g("input") && g("input").value, editing: ed ? ed.className : null, editor: ed ? ed.value : null, active: document.activeElement && (document.activeElement.id || document.activeElement.className), status: g("status") && !g("status").hidden ? (g("status-text") || g("status")).textContent : "" }; }); }
  async posts(filter) { return this.page.evaluate((f) => window.__reqs.filter((r) => r[0] !== "GET" && (!f || r[1].includes(f))).map((r) => [r[0], r[1].replace(/^https?:\/\/[^/]+/, ""), r[2]]), filter || ""); }
  async clearReqs() { await this.page.evaluate(() => { window.__reqs.length = 0; }); }
  async grid() { return this.page.evaluate(() => { const r = document.getElementById("scroller").getBoundingClientRect(); return { left: r.left, top: r.top }; }); }
  async cell(c, r, w = 64) { const g = await this.grid(); return { x: g.left + 46 + w * c + w / 2, y: g.top + 22 + 20 * r + 10 }; }
  async click(c, r, opts) { const p = await this.cell(c, r); await this.page.mouse.click(p.x, p.y, opts); await sleep(250); }
  async tab(name) { await this.page.getByRole("tab", { name, exact: true }).click(); await sleep(500); }
  async finish() {
    this.rec("console_errors", this.consoleErrs);
    try { if (this.br) await this.br.close(); } catch {}
    this.stop();
    fs.writeFileSync(path.join(this.out, "obs.json"), JSON.stringify(this.obs, null, 1));
  }
}

const INIT = () => {
  if (window.__wrapped) return; window.__wrapped = true;
  window.__reqs = []; window.__opened = []; window.__st = [];
  const f = window.fetch;
  window.fetch = (u, o) => {
    const m = (o && o.method) || "GET"; const s = String(u);
    window.__reqs.push([m, s, o && o.body]);
    let d = window.__delayFn ? window.__delayFn(s, m) : 0;
    if (window.__delay && s.includes(window.__delay)) d = Math.max(d, window.__delayMs || 800);
    if (window.__fail && s.includes(window.__fail)) return Promise.resolve(new Response('{"error":"boom"}', { status: 500 }));
    return d ? new Promise((r) => setTimeout(r, d)).then(() => f(u, o)) : f(u, o);
  };
  window.open = (u, t) => { window.__opened.push(["open", String(u), t]); return null; };
  HTMLAnchorElement.prototype.click = function () { window.__opened.push(["a", this.href]); };
  document.addEventListener("DOMContentLoaded", () => {
    const st = document.getElementById("status");
    if (st) new MutationObserver(() => { const t = st.hidden ? "" : st.textContent; if (window.__st[window.__st.length - 1] !== t) window.__st.push(t); }).observe(st, { subtree: true, childList: true, characterData: true, attributes: true });
  });
};

async function run(main) {
  const [v, port, dir, book, out] = process.argv.slice(2);
  const ctx = new Ctx(v, Number(port), dir, book, out);
  try { ctx.start(); await main(ctx); }
  catch (e) { ctx.rec("FLOW_ERROR", ctx.mask(String(e.stack || e)).slice(0, 800)); }
  finally { await ctx.finish(); console.log("done " + v); }
}
module.exports = { run, sleep, D };
