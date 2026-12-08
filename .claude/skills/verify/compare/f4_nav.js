// covers: web/selection.mbt, web/main.mbt, web/gesture.mbt, web/keys.mbt
// 項目 4: ⌘矢印で端へ、返事を待つ間に押したキー（nav.xlsx）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser(); const kb = p.keyboard;
  const addr = async () => x.el("#addr", "textContent");
  const settle = async () => { let a = await addr(); for (let i = 0; i < 20; i++) { await sleep(300); const b = await addr(); if (a === b) return b; a = b; } return a; };
  await x.click(0, 0); const seq = [];
  for (let i = 0; i < 7; i++) { await kb.press("Meta+ArrowDown"); seq.push(await settle()); }
  x.rec("cmd_down_seq", seq);
  await kb.press("Meta+ArrowUp"); x.rec("cmd_up", await settle());
  await x.click(0, 0); const seqr = [];
  for (let i = 0; i < 5; i++) { await kb.press("Meta+ArrowRight"); seqr.push(await settle()); }
  x.rec("cmd_right_seq", seqr);
  await kb.press("Meta+Home"); await settle(); x.rec("cmd_home", await addr());
  await kb.press("Control+ArrowDown"); x.rec("ctrl_down", await settle());
  // ⌘⇧
  await x.click(0, 0); await kb.press("Meta+Home"); await settle();
  await kb.press("Meta+Shift+ArrowDown"); await settle(); await kb.press("Meta+Shift+ArrowDown"); x.rec("cmd_shift_down2", await settle());
  // 控え: /api/edge を 800ms 遅らせる
  await p.evaluate(() => { window.__delay = "/api/edge"; window.__delayMs = 800; });
  await kb.press("Meta+Home"); await sleep(1200); await settle();
  await kb.press("Meta+ArrowDown"); await kb.press("ArrowRight"); x.rec("q1_immediate", await addr()); await sleep(1500); x.rec("q1_after", await settle());
  await kb.press("Meta+Home"); await sleep(1200); await settle();
  await kb.press("Meta+ArrowDown"); await kb.press("Meta+ArrowUp"); await kb.press("ArrowRight"); x.rec("q2_immediate", await addr()); await sleep(2500); x.rec("q2_after", await settle());
  await kb.press("Meta+Home"); await sleep(1200); await settle();
  await kb.press("Meta+ArrowDown"); await kb.press("Shift+ArrowRight"); await kb.press("Enter"); await kb.press("Tab"); await sleep(1500); x.rec("q3_after", await x.state());
  await kb.press("Meta+Home"); await sleep(1200); await settle();
  await kb.press("Meta+ArrowDown"); await kb.press("Meta+ArrowDown"); await kb.press("Meta+ArrowDown"); x.rec("q4_immediate", await addr()); await sleep(3500); x.rec("q4_after", await settle());
  // 待つ間にセルを押す
  await kb.press("Meta+Home"); await sleep(1200); await settle();
  await kb.press("Meta+ArrowDown"); await kb.press("ArrowRight"); await x.click(4, 5); await sleep(1500); x.rec("q5_click", await settle());
  // 待つ間に打つ
  await kb.press("Meta+ArrowDown"); await kb.type("z"); await sleep(1500); x.rec("q6_type", await x.state()); await kb.press("Escape"); await sleep(300);
  // 失敗
  await p.evaluate(() => { window.__delay = null; window.__fail = "/api/edge"; });
  await kb.press("Meta+ArrowDown"); await sleep(600); x.rec("fail", await x.state());
  await p.evaluate(() => { window.__fail = null; });
  await kb.press("ArrowDown"); await sleep(400); x.rec("fail_cleared", await x.state());
  // 打っている間の ⌘↓
  await x.click(2, 2); await kb.type("abc"); await kb.press("Meta+ArrowDown"); await kb.press("Meta+ArrowLeft"); await sleep(400);
  x.rec("typing_cmd", { st: await x.state(), sel: await x.el("#editor", "selectionStart") }); await kb.press("Escape");
});
