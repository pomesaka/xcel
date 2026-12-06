async (page) => {
  // 1 シート目を開き直し、縦と横に 1 フレームごとに一定の量だけスクロールして、フレームの間隔、描画の ms、
  // /api/cells の取得の数、JS のヒープを集める。値は読まない（数と時間だけ）。
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.reload();
  await page.waitForFunction(() => window.__xcel && window.__xcel.cells_ready_ms !== undefined, null, { timeout: 30000 });
  await page.waitForTimeout(500);
  const run = async (axis, step) => page.evaluate(async ([axis, step]) => {
    const sc = document.getElementById("scroller");
    const max = axis === "y" ? sc.scrollHeight - sc.clientHeight : sc.scrollWidth - sc.clientWidth;
    const cells0 = performance.getEntriesByType("resource").filter(e => e.name.includes("/api/cells?")).length;
    const draws0 = window.__xcel.draws.length;
    const gaps = [];
    let last = performance.now();
    const set = (v) => { if (axis === "y") sc.scrollTop = v; else sc.scrollLeft = v; };
    const get = () => axis === "y" ? sc.scrollTop : sc.scrollLeft;
    let dir = 1, pos = 0, frames = 0;
    // 端まで行って戻る
    while (frames < 2000) {
      await new Promise(r => requestAnimationFrame(r));
      const t = performance.now(); gaps.push(t - last); last = t;
      pos += dir * step;
      if (pos >= max) { pos = max; dir = -1; }
      if (pos <= 0 && dir < 0) { set(0); break; }
      set(pos);
      frames++;
    }
    // 取りに行った塊が届くまで待つ
    await new Promise(r => setTimeout(r, 1500));
    const draws = window.__xcel.draws.slice(draws0);
    const q = (a, p) => { const s = [...a].sort((x, y) => x - y); return s[Math.min(s.length - 1, Math.floor(p * s.length))]; };
    const cells = performance.getEntriesByType("resource").filter(e => e.name.includes("/api/cells?"));
    const fetched = cells.slice(cells0);
    const uniq = new Set(fetched.map(e => e.name.replace(/[?&]v=\d+/, ""))).size;
    return {
      axis, step, max, frames,
      gap_p50: q(gaps, 0.5), gap_p95: q(gaps, 0.95), gap_max: Math.max(...gaps), long_frames: gaps.filter(g => g > 33).length,
      draw_n: draws.length, draw_p50: q(draws, 0.5), draw_p95: q(draws, 0.95), draw_max: Math.max(...draws),
      cells_fetch: fetched.length, cells_unique: uniq,
      cells_bytes: fetched.reduce((s, e) => s + (e.encodedBodySize || 0), 0),
      heap_mb: performance.memory ? +(performance.memory.usedJSHeapSize / 1048576).toFixed(1) : null,
    };
  }, [axis, step]);
  const load = await page.evaluate(() => ({ layout_ms: window.__xcel.layout_ms, first_paint_ms: window.__xcel.first_paint_ms, cells_ready_ms: window.__xcel.cells_ready_ms, layout_bytes: window.__xcel.layout_bytes, heap_mb: +(performance.memory.usedJSHeapSize / 1048576).toFixed(1) }));
  const y = await run("y", 200);
  const x = await run("x", 300);
  return JSON.stringify({ load, y, x });
}
