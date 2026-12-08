// covers: web/context.mbt, web/context_ui.mbt, web/dom_context.mbt, web/flash_ui.mbt, web/agent_ui.mbt
// 項目 5: 右クリックのメニュー（2 段目、閉じる）、CLI の書き込みの知らせ（filter.xlsx）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser(); const m = p.mouse; const kb = p.keyboard;
  const g = await x.grid();
  const menu = async () => p.evaluate(() => { const e = document.getElementById("line-menu"); if (!e || e.hidden) return "closed"; return [...e.querySelectorAll("[data-act]")].map((b) => b.getAttribute("data-act") + ":" + b.textContent.trim().slice(0, 14)); });
  const c = await x.cell(1, 2);
  await m.click(c.x, c.y); await sleep(300);
  await m.click(c.x, c.y, { button: "right" }); await sleep(300); x.rec("cell_menu", await menu()); await x.shot("menu1");
  await p.locator("#line-menu [data-act=insert]").click(); await sleep(300); x.rec("insert_lvl2", await menu()); await x.shot("menu2");
  await kb.press("Escape"); await sleep(300); x.rec("after_esc", { m: await menu(), active: await p.evaluate(() => document.activeElement.id) });
  await m.click(c.x, c.y, { button: "right" }); await sleep(300); await p.locator("#line-menu [data-act=delete]").click(); await sleep(300); x.rec("delete_lvl2", await menu());
  await m.click(g.left + 600, g.top + 500); await sleep(300); x.rec("after_outside", await menu());
  // 2 段目から行を足す
  await x.clearReqs();
  await m.click(c.x, c.y, { button: "right" }); await sleep(300); await p.locator("#line-menu [data-act=insert]").click(); await sleep(300);
  await p.locator("#line-menu [data-act=rows]").click(); await sleep(700);
  x.rec("insert_rows", { posts: await x.posts(), A3: await x.input("S", "A3"), A4: await x.input("S", "A4"), m: await menu() });
  await m.click(c.x, c.y, { button: "right" }); await sleep(300); await p.locator("#line-menu [data-act=delete]").click(); await sleep(300);
  await p.locator("#line-menu [data-act=cols]").click(); await sleep(700);
  x.rec("delete_cols", { posts: (await x.posts()).slice(1), B3: await x.input("S", "B4") });
  // 行の見出しの右クリック
  await m.click(g.left + 20, g.top + 22 + 90, { button: "right" }); await sleep(300); x.rec("row_menu", await menu()); await kb.press("Escape");
  await m.click(g.left + 46 + 160, g.top + 10, { button: "right" }); await sleep(300); x.rec("col_menu", await menu()); await kb.press("Escape");
  // Shift+F10
  await m.click(c.x, c.y); await kb.press("Shift+F10"); await sleep(300); x.rec("shift_f10", { m: await menu(), active: await p.evaluate(() => document.activeElement.getAttribute("data-act")) }); await kb.press("Escape");
  // 知らせ
  const notice = async () => p.evaluate(() => { const n = document.getElementById("notice"); return { hidden: n.hidden, text: (document.getElementById("notice-text") || {}).textContent, go: (document.getElementById("notice-go") || {}).textContent, agent: document.getElementById("agent-toggle").getAttribute("aria-label"), band: document.getElementById("band").offsetHeight, top: document.getElementById("scroller").scrollTop }; });
  x.rec("notice0", await notice());
  x.cli(["set", "filter.xlsx", "--sheet", "S", "A300", "far"]); await sleep(800); x.rec("notice_far", await notice()); await x.shot("notice_far");
  x.cli(["set", "filter.xlsx", "--sheet", "S", "B5", "near"]); await sleep(800); x.rec("notice_near", await notice());
  x.cli(["set", "filter.xlsx", "--sheet", "S", "A301", "far2"]); await sleep(800); x.rec("notice_far2", await notice());
  x.cli(["delete-rows", "filter.xlsx", "--sheet", "S", "250"]); await sleep(800); x.rec("notice_del", await notice());
  await p.getByRole("button", { name: "知らせを閉じる" }).click(); await sleep(300); x.rec("notice_closed", await notice());
  x.cli(["set", "filter.xlsx", "--sheet", "S", "A280", "far3"]); await sleep(800);
  await p.locator("#notice-go").click(); await sleep(800); x.rec("notice_go", { n: await notice(), st: await x.state() });
  // 光る（見えているセルの変更）: 画素で比べるのは難しいので、flash の印を DOM で見る
  x.rec("posts_total", (await x.posts()).length);
});
