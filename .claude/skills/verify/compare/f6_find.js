// covers: web/find_ui.mbt, web/find.mbt, web/dom_find.mbt, web/main.mbt
// 項目 6: 検索の件数、CLI の書き込みの後、サーバーを起動し直した後（find.xlsx）
const { run, sleep } = require("./lib.js");
const { execFileSync } = require("child_process");
run(async (x) => {
  const p = await x.browser(); const kb = p.keyboard;
  await x.tab("S");
  const cnt = async () => x.el("#find-count", "textContent");
  const series = async (ms, step = 50) => { const out = []; const t0 = Date.now(); while (Date.now() - t0 < ms) { const c = await cnt(); if (out[out.length - 1] !== c) out.push(c); await sleep(step); } return out; };
  await x.click(0, 0); await kb.press("Meta+f"); await sleep(200); x.rec("open", { vis: await x.visible("#find"), active: await p.evaluate(() => document.activeElement.id) });
  await kb.type("apple"); await sleep(600); x.rec("count_typed", await cnt());
  await kb.press("Enter"); await sleep(500); x.rec("enter1", { c: await cnt(), a: await x.el("#addr", "textContent") });
  await kb.press("Enter"); await sleep(400); x.rec("enter2", { c: await cnt(), a: await x.el("#addr", "textContent") });
  await kb.press("Shift+Enter"); await sleep(400); x.rec("shift_enter", { c: await cnt(), a: await x.el("#addr", "textContent") });
  x.cli(["set", "find.xlsx", "--sheet", "S", "C5", "apple tart"]);
  x.rec("after_cli_series", await series(1500)); x.rec("after_cli", await cnt());
  await p.click("#find-case"); await sleep(600); x.rec("case", await cnt()); await p.click("#find-case"); await sleep(600);
  // サーバーを起動し直す
  x.stop();
  for (let i = 0; i < 50; i++) { try { execFileSync("lsof", ["-t", "-nP", `-iTCP:${x.port}`, "-sTCP:LISTEN"]); await sleep(100); } catch { break; } }
  await sleep(800); x.rec("down_count", await cnt());
  x.rec("down_status", (await x.state()).status);
  x.start();
  x.rec("restart_series", await series(6000, 100)); x.rec("restart_count", await cnt());
  x.rec("restart_status", (await x.state()).status);
  await kb.press("Enter"); await sleep(500); x.rec("enter_after_restart", { c: await cnt(), a: await x.el("#addr", "textContent") });
  await kb.press("Escape"); await sleep(300); x.rec("closed", { vis: await x.visible("#find"), active: await p.evaluate(() => document.activeElement.id) });
  x.rec("find_gets", await p.evaluate(() => window.__reqs.filter((r) => r[1].includes("/api/find?")).length));
});
