// covers: web/main.mbt, web/clipboard_ui.mbt, web/context_ui.mbt, cmd/xcel-serve/lines.mbt, cmd/xcel-serve/moves.mbt, cmd/xcel-serve/sort.mbt, cmd/xcel-serve/book_edit.mbt, web/history.mbt, web/writes.mbt, web/control.mbt
// 項目 9: 画面で並べ替え、行の挿入、行の削除、範囲の移動、別のシートへの移動を行い、⌘Z と ⌘⇧Z で行き来し、保存して開き直す（move.xlsx）
const { run, sleep } = require("./lib.js");
const { execFileSync } = require("child_process");
run(async (x) => {
  const p = await x.browser(); const kb = p.keyboard; const m = p.mouse;
  await p.context().grantPermissions(["clipboard-read", "clipboard-write"]);
  const snap = () => { const o = {}; for (const s of ["S", "T"]) { const r = x.cli(["read", "move.xlsx", "--sheet", s, "--range", "A1:L12"]); try { const j = JSON.parse(r.out); o[s] = j.cells.map((c) => `${c.ref}=${c.formula ? "=" + c.formula : ""}|${c.text}`).join(" ") + " M:" + j.merged.join(","); } catch { o[s] = r.err; } } return o; };
  const g = await x.grid();
  const status = async () => (await x.state()).status;
  await x.tab("S");
  x.rec("s0", snap());
  // 1 並べ替え A1:A4 降順
  await x.click(0, 0); await kb.down("Shift"); await x.click(0, 3); await kb.up("Shift");
  const a2 = await x.cell(0, 1); await m.click(a2.x, a2.y, { button: "right" }); await sleep(300);
  await p.locator("#line-menu [data-act=sort-desc]").click(); await sleep(800); x.rec("s1_sort", { s: snap(), st: await status() });
  // 2 行 2 の上に挿入
  await m.click(g.left + 20, g.top + 22 + 30, { button: "right" }); await sleep(300); await p.locator("#line-menu [data-act=insert]").click(); await sleep(800);
  x.rec("s2_insert", { s: snap(), st: await status() });
  // 3 行 6 を削除
  await m.click(g.left + 20, g.top + 22 + 110, { button: "right" }); await sleep(300); await p.locator("#line-menu [data-act=delete]").click(); await sleep(800);
  x.rec("s3_delete", { s: snap(), st: await status() });
  // 4 A1:A2 を J1 へ切り取りと貼り付け
  await x.click(0, 0); await kb.down("Shift"); await x.click(0, 1); await kb.up("Shift");
  await kb.press("Meta+x"); await sleep(300); await x.click(9, 0); await kb.press("Meta+v"); await sleep(900);
  x.rec("s4_move", { s: snap(), st: await status() });
  // 5 G1 を T!D1 へ
  await x.click(6, 0); await kb.press("Meta+x"); await sleep(300); await x.tab("T"); await x.click(3, 0); await kb.press("Meta+v"); await sleep(900);
  x.rec("s5_xmove", { s: snap(), st: await status() });
  // ⌘Z を 5 回
  for (let i = 1; i <= 5; i++) { await kb.press("Meta+z"); await sleep(900); x.rec("undo" + i, { s: snap(), st: await status(), tab: await p.evaluate(() => document.querySelector("#tabs [aria-selected=true]").textContent) }); }
  await kb.press("Meta+z"); await sleep(700); x.rec("undo6_extra", { st: await status() });
  for (let i = 1; i <= 5; i++) { await kb.press("Meta+Shift+z"); await sleep(900); x.rec("redo" + i, { s: snap(), st: await status() }); }
  await kb.press("Meta+z"); await sleep(900); await kb.press("Meta+z"); await sleep(900); x.rec("undo_again2", { s: snap(), st: await status() });
  const posts = await x.posts(); x.rec("posts", posts.map((r) => r[1] + " " + String(r[2]).replace(/"client":"[^"]*"/, "").slice(0, 300)));
  // 保存
  const sv = await x.api("POST", "/api/save", {}); x.rec("save", [sv.status, sv.json && Object.keys(sv.json)]);
  // 起動し直して読む
  x.stop(); for (let i = 0; i < 50; i++) { try { execFileSync("lsof", ["-t", "-nP", `-iTCP:${x.port}`, "-sTCP:LISTEN"]); await sleep(100); } catch { break; } }
  const file = {}; for (const s of ["S", "T", "H"]) { const r = x.cli(["read", "move.xlsx", "--sheet", s], { file: true }); file[s] = r.out ? JSON.parse(r.out).cells.map((c) => `${c.ref}=${c.formula ? "=" + c.formula : ""}|${c.text}`).join(" ") : r.err; }
  x.rec("saved_file", file);
  x.start(); await sleep(500); x.rec("reopen", snap());
});
