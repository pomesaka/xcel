// covers: web/cell_load.mbt, web/format_ui.mbt, web/main.mbt, web/selection.mbt
// 項目 2: 素早く選び直したときに、数式バーと書式のボタンが最後に選んだセルの中身を出すか（styled.xlsx）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  x.rec("prep", [
    x.cli(["set", "styled.xlsx", "A30", "a30"]).code, x.cli(["set", "styled.xlsx", "B30", "b30"]).code, x.cli(["set", "styled.xlsx", "C30", "=1+1"]).code,
    x.cli(["format", "styled.xlsx", "A30", "--bold", "--fill", "#FFFF00"]).code]);
  const p = await x.browser(1280, 900);
  const g = await x.grid();
  const at = (c, r) => ({ x: g.left + 46 + 89 * c + 44, y: g.top + 22 + 20 * r + 10 });
  const look = async () => p.evaluate(() => ({ addr: document.getElementById("addr").textContent, input: document.getElementById("input").value, bold: document.getElementById("fmt-bold").getAttribute("aria-pressed"), fill: document.getElementById("fmt-fill").getAttribute("aria-label") }));
  // 素直に選ぶ
  for (const [c, n] of [[0, "A30"], [1, "B30"], [2, "C30"]]) { const q = at(c, 29); await p.mouse.click(q.x, q.y); await sleep(400); x.rec("plain " + n, await look()); }
  // 前の返事を遅らせる: A30 1500ms、B30 700ms、C30 は遅らせない
  await p.evaluate(() => { window.__delayFn = (u) => (u.includes("/api/cell?") && u.includes("at=A30") ? 1500 : u.includes("/api/cell?") && u.includes("at=B30") ? 700 : 0); });
  for (const c of [0, 1, 2]) { const q = at(c, 29); await p.mouse.click(q.x, q.y); await sleep(30); }
  x.rec("fast_immediate", await look()); await sleep(300); x.rec("fast_300", await look());
  await sleep(900); x.rec("fast_1200", await look()); await sleep(800); x.rec("fast_2000", await look());
  // 逆の順: C30 を遅らせ、A30 で止まる
  await p.evaluate(() => { window.__delayFn = (u) => (u.includes("/api/cell?") && u.includes("at=C30") ? 1500 : u.includes("/api/cell?") && u.includes("at=B30") ? 700 : 0); });
  for (const c of [2, 1, 0]) { const q = at(c, 29); await p.mouse.click(q.x, q.y); await sleep(30); }
  x.rec("rev_immediate", await look()); await sleep(2000); x.rec("rev_2000", await look());
  // 矢印で素早く
  await p.evaluate(() => { window.__delayFn = (u) => (u.includes("/api/cell?") && u.includes("at=A30") ? 1200 : 0); });
  { const q = at(2, 29); await p.mouse.click(q.x, q.y); await sleep(300); }
  await p.keyboard.press("ArrowLeft"); await p.keyboard.press("ArrowLeft"); await p.keyboard.press("ArrowRight"); await sleep(1600);
  x.rec("arrows", await look());
  // 待っている間に打つ: A30 を遅らせ、押してすぐ打つ
  { const q = at(0, 29); await p.mouse.click(q.x, q.y); }
  await p.keyboard.type("Q"); x.rec("type_while_loading", { ...(await look()), ed: await x.el("#editor", "value") });
  await sleep(1500); x.rec("type_after_arrival", { ...(await look()), ed: await x.el("#editor", "value") });
  await p.keyboard.press("Escape"); await sleep(300);
  x.rec("A30", await x.input("S", "A30"));
});
