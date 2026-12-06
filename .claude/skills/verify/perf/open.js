async (page) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  const runs = [];
  for (let i = 0; i < 5; i++) {
    await page.reload();
    await page.waitForFunction(() => window.__xcel && window.__xcel.cells_ready_ms !== undefined, null, { timeout: 30000 });
    await page.waitForTimeout(700);
    runs.push(await page.evaluate(() => {
      const c = performance.getEntriesByType("resource").filter(e => e.name.includes("/api/cells?"));
      return { ready_ms: Math.round(window.__xcel.cells_ready_ms), paint_ms: Math.round(window.__xcel.first_paint_ms), cells_fetch: c.length, cells_kb: Math.round(c.reduce((s, e) => s + e.encodedBodySize, 0) / 1024), heap_mb: +(performance.memory.usedJSHeapSize / 1048576).toFixed(1) };
    }));
  }
  return JSON.stringify(runs);
}
