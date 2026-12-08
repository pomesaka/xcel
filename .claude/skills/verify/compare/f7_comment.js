// covers: web/comment_ui.mbt, web/comment_panel.mbt, web/comments.mbt, web/dom_comments.mbt
// 項目 7: コメントを送る、状態（届いていない、返事待ち、返事あり）、読み込み直し（cb.xlsx、チャネル無し）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser(); const kb = p.keyboard;
  await x.tab("One");
  const look = async () => p.evaluate(() => ({ cell: document.getElementById("cell-comment").textContent.trim(), toggle: document.getElementById("comments-toggle").getAttribute("aria-label"), panel: !document.getElementById("comments").hidden }));
  const api = async () => { const r = await x.api("GET", "/api/comments"); return (r.json.comments || r.json).map((c) => [c.id, c.sheet, c.range, c.unsent, c.waiting, c.resolved, c.thread.length]); };
  x.rec("start", { l: await look(), a: await api() });
  for (const [c, r, n] of [[1, 2, "B3"], [4, 7, "E8"], [3, 3, "D4"]]) { await x.click(c, r); await sleep(300); x.rec("cell " + n, await look()); }
  await kb.press("Meta+Alt+KeyM"); await sleep(300); x.rec("compose", { label: await x.el("#new-label", "textContent"), active: await p.evaluate(() => document.activeElement.id) });
  await kb.type("見てほしい"); await kb.press("Meta+Enter"); await sleep(800);
  x.rec("sent", { l: await look(), active: await p.evaluate(() => document.activeElement.id), a: await api(), posts: (await x.posts()).map((r) => r[1] + " " + r[2]) });
  // 返事を CLI で書く
  const ids = await api(); const mine = ids.find((c) => c[2] === "D4")[0];
  x.rec("reply_cli", x.cli(["reply", "cb.xlsx", mine, "直した"]).code); await sleep(800);
  x.rec("after_reply", { l: await look(), a: await api() });
  // やりとりを開いて続けて書く
  await p.click("#cell-comment"); await sleep(500); x.rec("thread_open", await look());
  await p.fill("#reply-text", "もう一度"); await p.click("#reply-send"); await sleep(800);
  x.rec("after_follow", { l: await look(), a: await api() });
  await x.shot("thread");
  // 解決と元に戻す
  await p.click("#resolve"); await sleep(700); x.rec("resolved", { l: await look(), undo: await x.el("#undo", "textContent"), a: await api() });
  await p.locator("#undo button, #undo [role=button]").first().click().catch(() => {}); await sleep(700); x.rec("reopened", { a: await api() });
  // 読み込み直し
  await p.reload(); await p.waitForSelector("#tabs [role=tab]"); await sleep(1000); await x.tab("One");
  await x.click(3, 3); await sleep(400); x.rec("reload D4", await look());
  await x.click(4, 7); await sleep(400); x.rec("reload E8", await look());
});
