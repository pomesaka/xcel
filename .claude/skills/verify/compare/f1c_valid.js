// covers: web/validation_ui.mbt, web/dom_validation.mbt, web/edit.mbt, web/cell_load.mbt
// 項目 1: 入力規則のセル（▼、断り、再試行、いいえ、はい）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser(); const kb = p.keyboard;
  const dlg = async () => p.evaluate(() => { const d = document.getElementById("rule-dialog"); return { open: d.open, title: (document.getElementById("rule-dialog-title") || {}).textContent, buttons: [...d.querySelectorAll("#rule-dialog-actions button")].map((b) => b.textContent) }; });
  const ed = async () => p.evaluate(() => { const e = document.getElementById("editor"); return { cls: e.className, v: e.value, s: e.selectionStart, e: e.selectionEnd, addr: document.getElementById("addr").textContent }; });
  await x.click(1, 2); await sleep(300);
  x.rec("dd_btn", await x.visible("#dd-btn"));
  await p.click("#dd-btn"); await sleep(300);
  x.rec("dd_list", await p.evaluate(() => [...document.querySelectorAll("#dd-list [role=option]")].map((o) => [o.textContent, o.getAttribute("aria-selected")])));
  await kb.press("ArrowDown"); await kb.press("Enter"); await sleep(500);
  x.rec("dd_after", { st: await x.state(), B3: await x.input("V", "B3") });
  // 断り（停止）→ 再試行
  await x.click(1, 3); await kb.type("無い"); await kb.press("Enter"); await sleep(600);
  x.rec("stop_dlg", await dlg()); await x.shot("stop_dlg");
  await p.locator("#rule-dialog").getByRole("button", { name: "再試行" }).click(); await sleep(300);
  x.rec("retry", await ed());
  await kb.type("完了"); await kb.press("Enter"); await sleep(600);
  x.rec("retry_typed", { d: await dlg(), B4: await x.input("V", "B4"), st: await x.state() });
  // キャンセル
  await x.click(1, 4); await kb.type("zzz"); await kb.press("Enter"); await sleep(600);
  await p.locator("#rule-dialog").getByRole("button", { name: "キャンセル" }).click(); await sleep(300);
  x.rec("cancel", { ed: await ed(), B5: await x.input("V", "B5") });
  // 注意 → いいえ、はい
  await x.click(2, 2); await kb.type("zz"); await kb.press("Enter"); await sleep(600);
  x.rec("warn_dlg", await dlg());
  await p.locator("#rule-dialog").getByRole("button", { name: "いいえ" }).click(); await sleep(300);
  x.rec("no", await ed());
  await kb.press("Enter"); await sleep(600);
  await p.locator("#rule-dialog").getByRole("button", { name: "はい" }).click(); await sleep(500);
  x.rec("yes", { C3: await x.input("V", "C3"), st: await x.state() });
  // 情報
  await x.click(3, 2); await kb.type("20"); await kb.press("Enter"); await sleep(600); x.rec("info_dlg", await dlg());
  await kb.press("Escape"); await sleep(300);
  x.rec("posts", (await x.posts()).map((r) => r[1] + " " + r[2]));
  x.rec("validate_gets", await p.evaluate(() => window.__reqs.filter((r) => r[1].includes("/api/validate")).length));
});
