// covers: web/fill_ui.mbt, web/sheets_ui.mbt
// 意図した変更: フィルのハンドルのダブルクリックで、範囲を聞いている間にシートの名前が変わったら書かない（filter.xlsx）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  x.cli(["set", "filter.xlsx", "--sheet", "S", "D2", "x"]);
  const p = await x.browser(); const m = p.mouse;
  const g = await x.grid();
  const hx = g.left + 46 + 64 * 4 - 1, hy = g.top + 22 + 40 - 1;
  // 素直なダブルクリック
  await x.click(3, 1); await x.clearReqs(); await m.dblclick(hx, hy); await sleep(800);
  x.rec("plain", { posts: (await x.posts()).map((r) => r[1] + " " + String(r[2]).slice(0, 120)), D10: await x.input("S", "D10"), st: await x.state() });
  await p.keyboard.press("Meta+z"); await sleep(700); x.rec("plain_undo_D10", await x.input("S", "D10"));
  // 聞いている間に名前を変える
  await x.click(3, 1); await x.clearReqs();
  await p.evaluate(() => { window.__delay = "/api/fill-down"; window.__delayMs = 1500; });
  await m.dblclick(hx, hy); await sleep(200);
  x.rec("rename", x.cli(["rename-sheet", "filter.xlsx", "S", "S2"]).code);
  await sleep(2000);
  x.rec("renamed_wait", { posts: (await x.posts()).map((r) => r[1] + " " + String(r[2]).slice(0, 120)), D10: await x.input("S2", "D10"), st: await x.state(), tabs: await p.evaluate(() => [...document.querySelectorAll("#tabs [role=tab]")].map((t) => t.textContent)) });
  // 名前を変えずに、聞いている間に別のセルを選ぶ
  await x.click(3, 1); await x.clearReqs(); await m.dblclick(hx, hy); await sleep(200); await x.click(5, 5); await sleep(2000);
  x.rec("reselect_wait", { posts: (await x.posts()).length, D10: await x.input("S2", "D10") });
});
