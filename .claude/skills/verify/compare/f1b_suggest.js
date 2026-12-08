// covers: web/suggest_ui.mbt, web/edit.mbt
// 項目 1 の補い: 関数の候補を、キーごとに待ってから読む
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser(); const kb = p.keyboard;
  await x.tab("One");
  const sug = async () => p.evaluate(() => { const s = document.getElementById("fn-suggest"); const o = [...s.querySelectorAll("[role=option]")]; const h = document.querySelector(".fn-hint"); const cs = getComputedStyle(s); return { hiddenAttr: s.hidden, display: cs.display, rect: Math.round(s.getBoundingClientRect().height), n: o.length, sel: o.findIndex((e) => e.getAttribute("aria-selected") === "true"), first: o[0] && o[0].textContent.slice(0, 20), hint: h ? (h.hidden ? "(hidden)" : h.textContent) : null, ed: document.getElementById("editor").value }; });
  await x.click(7, 2);
  for (const k of ["=", "s", "u", "ArrowDown", "ArrowDown", "ArrowUp", "Tab", "A", "1", ",", "S", "U", "Escape", "B", "Escape"]) {
    if (k.length === 1) await kb.type(k); else await kb.press(k);
    await sleep(300); x.rec("k " + k, await sug());
  }
  await x.shot("suggest_end");
});
