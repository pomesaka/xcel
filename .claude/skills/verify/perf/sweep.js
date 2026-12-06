async (page) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.reload();
  await page.waitForFunction(() => window.__xcel && window.__xcel.cells_ready_ms !== undefined, null, { timeout: 30000 });
  const cdp = await page.context().newCDPSession(page);
  const heap = async () => { await cdp.send("HeapProfiler.collectGarbage"); return +((await cdp.send("Runtime.getHeapUsage")).usedSize / 1048576).toFixed(1); };
  const h0 = await heap();
  // 縦に 400px ずつ下りながら、行ごとに横を端まで行って戻る（シート全体を見る）
  const t0 = Date.now();
  await page.evaluate(async () => {
    const sc = document.getElementById("scroller");
    const fr = () => new Promise(r => requestAnimationFrame(r));
    for (let y = 0; y <= sc.scrollHeight; y += 800) {
      sc.scrollTop = y;
      for (let x = 0; x <= sc.scrollWidth; x += 600) { sc.scrollLeft = x; await fr(); }
      sc.scrollLeft = 0; await fr();
    }
    await new Promise(r => setTimeout(r, 2000));
  });
  const h1 = await heap();
  const n = await page.evaluate(() => { const c = performance.getEntriesByType("resource").filter(e => e.name.includes("/api/cells?")); return [c.length, Math.round(c.reduce((s, e) => s + e.encodedBodySize, 0) / 1024)]; });
  return JSON.stringify({ heap_open_mb: h0, heap_after_mb: h1, cells_fetch: n[0], cells_kb: n[1], sweep_s: (Date.now() - t0) / 1000 });
}
