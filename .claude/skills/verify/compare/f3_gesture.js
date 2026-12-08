// covers: web/gesture.mbt, web/resize.mbt, web/fill_ui.mbt, web/fill.mbt, web/selection.mbt, web/select_all.mbt
// 項目 3: 列と行の境のドラッグとダブルクリック、フィルのハンドル（格子の端の外も）、見出しのドラッグ（filter.xlsx）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser(); const m = p.mouse;
  const g = await x.grid();
  const drag = async (x0, y0, x1, y1, hold = 0) => { await m.move(x0, y0); await sleep(100); await m.down(); await m.move((x0 + x1) / 2, (y0 + y1) / 2, { steps: 3 }); await m.move(x1, y1, { steps: 3 }); if (hold) await sleep(hold); await m.up(); await sleep(600); };
  const sheet = async () => { const r = await x.api("GET", "/api/sheet?name=S"); const j = r.json; return { col_widths: j.col_widths, row_heights: j.row_heights }; };
  const cursorAt = async (px, py) => { await m.move(px, py); await sleep(100); return x.el("#scroller", "style.cursor"); };
  x.rec("cursor_colborder", await cursorAt(g.left + 46 + 64, g.top + 10));
  x.rec("cursor_rowborder", await cursorAt(g.left + 20, g.top + 22 + 40));
  await x.clearReqs();
  await drag(g.left + 46 + 64, g.top + 10, g.left + 46 + 64 + 40, g.top + 10);
  x.rec("col_drag", { posts: await x.posts(), sheet: await sheet() });
  await x.clearReqs();
  await m.dblclick(g.left + 46 + 64 + 40 + 64, g.top + 10); await sleep(700);
  x.rec("col_dbl", { posts: await x.posts(), sheet: await sheet() });
  await x.clearReqs();
  await drag(g.left + 20, g.top + 22 + 40, g.left + 20, g.top + 22 + 40 + 25);
  x.rec("row_drag", { posts: await x.posts(), sheet: await sheet() });
  await x.clearReqs();
  await drag(g.left + 46 + 64, g.top + 10, g.left + 46 + 64, g.top + 10); // 動かさずに離す
  x.rec("col_nomove", await x.posts());
  // ⌘Z で幅を戻す
  await p.keyboard.press("Meta+z"); await sleep(600); x.rec("undo_size", { posts: await x.posts(), sheet: await sheet() });
  // 見出しのドラッグ（行と列）
  const s1 = await sheet();
  const rowY = (r) => { let y = g.top + 22; const hs = {}; (s1.row_heights || []).forEach(([i, h]) => (hs[i] = Math.round(h * 4 / 3))); for (let i = 0; i < r; i++) y += hs[i] ?? 20; return y + 10; };
  const colX = (c) => { let xx = g.left + 46; const ws = {}; (s1.col_widths || []).forEach(([a, b, w]) => { for (let i = a; i <= b; i++) ws[i] = Math.floor(w * 7 + 5); }); for (let i = 0; i < c; i++) xx += ws[i] ?? 64; return xx + 20; };
  await drag(g.left + 20, rowY(2), g.left + 20, rowY(4)); x.rec("rowhead_drag", await x.state());
  await drag(colX(1), g.top + 10, colX(3), g.top + 10); x.rec("colhead_drag", await x.state());
  await m.click(colX(4), g.top + 10); await sleep(300); x.rec("colhead_click", await x.state());
  // フィル: C2:C3（m2, m3）を C8 まで
  await m.click(colX(2), rowY(1)); await p.keyboard.down("Shift"); await m.click(colX(2), rowY(2)); await p.keyboard.up("Shift"); await sleep(300);
  const hx = colX(3) - 20 - 1, hy = rowY(2) + 10 - 1;
  x.rec("fill_cursor", await cursorAt(hx, hy));
  await x.clearReqs();
  await drag(hx, hy, colX(2), rowY(7));
  x.rec("fill", { posts: await x.posts(), st: await x.state(), C8: await x.input("S", "C8") });
  await p.keyboard.press("Meta+z"); await sleep(600); x.rec("fill_undo", { C8: await x.input("S", "C8"), posts: (await x.posts()).length });
  // フィル: 格子の下の端の外へ引いて待つ
  await m.click(colX(0), rowY(9)); await sleep(300);
  const top0 = await x.el("#scroller", "scrollTop");
  await x.clearReqs();
  const fx = colX(1) - 20 - 1, fy = rowY(9) + 10 - 1;
  await m.move(fx, fy); await sleep(100); await m.down(); await m.move(fx, 700, { steps: 4 }); await m.move(fx, 795, { steps: 3 }); await sleep(1500);
  const topIn = await x.el("#scroller", "scrollTop");
  await m.move(fx, 900, { steps: 3 }); await sleep(1500);
  const topOut = await x.el("#scroller", "scrollTop");
  await x.shot("fill_edge_holding");
  await m.up(); await sleep(700);
  x.rec("fill_edge", { top0, topIn, topOut, topAfter: await x.el("#scroller", "scrollTop"), posts: await x.posts(), st: await x.state() });
  await x.shot("fill_edge_after");
});
