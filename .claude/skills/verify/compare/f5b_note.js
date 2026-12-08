// covers: web/note_ui.mbt, web/cell_load.mbt
// 項目 2 と 5: メモの札（ポインタを載せる、選んだセル）（placed.xlsx）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser(); const m = p.mouse;
  const card = async () => p.evaluate(() => { const c = document.getElementById("note-card"); if (!c) return "(none)"; const cs = getComputedStyle(c); return { vis: !c.hidden && cs.display !== "none" && cs.visibility !== "hidden", text: c.textContent.slice(0, 60), z: cs.zIndex }; });
  x.rec("card0", await card());
  const d4 = await x.cell(3, 3); await m.move(d4.x, d4.y); await sleep(800); x.rec("hover_D4", await card()); await x.shot("hover_D4");
  const d10 = await x.cell(3, 9); await m.move(d10.x, d10.y); await sleep(800); x.rec("hover_D10", await card());
  const f8 = await x.cell(5, 7); await m.move(f8.x, f8.y); await sleep(800); x.rec("hover_none", await card());
  await m.click(d4.x, d4.y); await sleep(600); x.rec("select_D4", { c: await card(), st: await x.state() });
  await m.move(f8.x, f8.y); await sleep(800); x.rec("select_D4_pointer_away", await card());
  // 遅らせて D4 → D5 と選ぶ
  await p.evaluate(() => { window.__delayFn = (u) => (u.includes("/api/cell?") && u.includes("at=D4") ? 1200 : 0); });
  const d5 = await x.cell(3, 4);
  await m.click(d4.x, d4.y); await sleep(30); await m.click(d5.x, d5.y); await sleep(1600);
  x.rec("fast_D4_D5", { c: await card(), st: await x.state() });
});
