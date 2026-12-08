// covers: web/link_ui.mbt, web/cell_load.mbt
// 項目 2: ⌘-クリックで HYPERLINK を開く（link.xlsx）。返事を遅らせた場合も
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser(); const kb = p.keyboard;
  await x.tab("One");
  const mclick = async (c, r) => { const q = await x.cell(c, r); await kb.down("Meta"); await p.mouse.click(q.x, q.y); await kb.up("Meta"); await sleep(600); };
  const opened = async () => p.evaluate(() => window.__opened.splice(0));
  await x.click(0, 0); x.rec("plain_click", await opened());
  for (const [r, n] of [[0, "A1"], [1, "A2"], [3, "A4"], [5, "A6"]]) { await x.tab("One"); await mclick(0, r); x.rec("meta " + n, { o: await opened(), st: await x.state() }); }
  await x.tab("One"); await mclick(0, 7); x.rec("meta A8", { o: await opened(), st: await x.state() });
  await x.tab("One"); await mclick(0, 2); x.rec("meta A3", { o: await opened(), st: await x.state(), tab: await p.evaluate(() => document.querySelector("#tabs [aria-selected=true]").textContent) });
  await x.tab("One"); await mclick(0, 6); x.rec("meta A7", { st: await x.state(), tab: await p.evaluate(() => document.querySelector("#tabs [aria-selected=true]").textContent) });
  // 返事を遅らせて ⌘-クリック、すぐ別のセルを押す
  await x.tab("One");
  await p.evaluate(() => { window.__delayFn = (u) => (u.includes("/api/cell?") && u.includes("at=A1") ? 1200 : 0); });
  await mclick(0, 0); x.rec("delayed_before", await opened()); await sleep(1200); x.rec("delayed_after", await opened());
  await p.evaluate(() => { window.__delayFn = (u) => (u.includes("/api/cell?") && u.includes("at=A1") ? 1200 : 0); });
  { const q = await x.cell(0, 0); await kb.down("Meta"); await p.mouse.click(q.x, q.y); await kb.up("Meta"); }
  await sleep(100); await x.click(3, 3); await sleep(1500); x.rec("delayed_then_other", { o: await opened(), st: await x.state() });
  // 打っている途中の ⌘-クリック
  await x.click(1, 0); await kb.type("typed"); await mclick(0, 0); x.rec("meta_while_typing", { o: await opened(), st: await x.state(), B1: await x.input("One", "B1") });
});
