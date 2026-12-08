// covers: web/keys.mbt, web/edit_state.mbt, web/point_ui.mbt, web/suggest_ui.mbt, web/refs_ui.mbt, web/clash_ui.mbt, web/sheets_ui.mbt, web/main.mbt
// 項目 1: link.xlsx で、打つ、F2、ダブルクリック、数式バー、矢印の参照、F4、候補、Esc、打っている間の衝突とシートを開く
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser();
  const kb = p.keyboard;
  await x.tab("One");
  // a 打って Enter
  await x.click(4, 4); await kb.type("hello"); x.rec("a_typing", await x.state()); await kb.press("Enter"); await sleep(400);
  x.rec("a_after_enter", await x.state()); x.rec("a_E5", await x.input("One", "E5"));
  // b F2
  await x.click(4, 4); await kb.press("F2"); await kb.type("X"); x.rec("b_f2", await x.state()); await kb.press("Enter"); await sleep(400);
  x.rec("b_E5", await x.input("One", "E5"));
  // c ダブルクリックして Esc
  const e5 = await x.cell(4, 4); await p.mouse.dblclick(e5.x, e5.y); await sleep(200); await kb.press("End"); await kb.type("Y");
  x.rec("c_dbl", await x.state()); await kb.press("Escape"); await sleep(300); x.rec("c_esc", await x.state()); x.rec("c_E5", await x.input("One", "E5"));
  // d 数式バー
  await x.click(5, 4); await p.click("#input"); await kb.type("fb"); x.rec("d_bar", await x.state()); await kb.press("Enter"); await sleep(400);
  x.rec("d_after", await x.state()); x.rec("d_F5", await x.input("One", "F5"));
  // e 矢印で参照、F4
  await x.click(6, 6); await kb.type("="); await kb.press("ArrowUp"); await kb.press("ArrowLeft"); x.rec("e_arrow", await x.state());
  await kb.down("Shift"); await kb.press("ArrowDown"); await kb.press("ArrowRight"); await kb.up("Shift"); x.rec("e_shift", await x.state());
  await kb.type("+"); await x.click(1, 1); x.rec("e_click", await x.state());
  await kb.press("F4"); x.rec("e_f4a", await x.state()); await kb.press("F4"); x.rec("e_f4b", await x.state());
  await kb.press("Enter"); await sleep(400); x.rec("e_G7", await x.input("One", "G7"));
  // f 関数の候補
  await x.click(7, 2); await kb.type("=su"); await sleep(200);
  const sug = async () => p.evaluate(() => { const s = document.getElementById("fn-suggest"); if (!s) return null; const o = [...s.querySelectorAll("[role=option]")]; const h = document.querySelector(".fn-hint"); return { hidden: s.hidden || getComputedStyle(s).display === "none", n: o.length, sel: o.findIndex((e) => e.getAttribute("aria-selected") === "true"), first: o[0] && o[0].textContent, hint: h && !h.hidden && getComputedStyle(h).display !== "none" ? h.textContent : null }; });
  x.rec("f_su", await sug()); await kb.press("ArrowDown"); x.rec("f_down", await sug()); await kb.press("ArrowUp"); x.rec("f_up", await sug());
  await kb.press("Tab"); await sleep(100); x.rec("f_tab", { s: await sug(), st: await x.state() });
  await kb.type("A1,"); x.rec("f_arg", await sug());
  await kb.type("SU"); await sleep(100); x.rec("f_su2", await sug()); await kb.press("Escape"); await sleep(100); x.rec("f_esc1", { s: await sug(), st: await x.state() });
  await kb.press("Escape"); await sleep(200); x.rec("f_esc2", await x.state()); x.rec("f_H3", await x.input("One", "H3"));
  // g Esc で取り消す
  await x.click(3, 11); await kb.type("zz"); await kb.press("Escape"); await sleep(300); x.rec("g_esc", await x.state()); x.rec("g_D12", await x.input("One", "D12"));
  // h 打っている間に CLI が同じセルを書く → 札 → 別のシートを開く
  await x.click(2, 9); await kb.type("x"); await sleep(200);
  x.rec("h_cli", x.cli(["set", "link.xlsx", "--sheet", "One", "C10", "y"]).code); await sleep(800);
  const clash = async () => ({ vis: await x.visible("#clash"), text: await x.el("#clash", "textContent"), title: await x.attr("#clash", "title") });
  x.rec("h_clash", await clash()); x.rec("h_state", await x.state()); await x.shot("h_clash");
  await x.tab("Two"); await sleep(500);
  x.rec("h_after_tab_clash", await clash()); x.rec("h_after_tab_state", await x.state()); await x.shot("h_after_tab");
  x.rec("h_C10", await x.input("One", "C10"));
  await x.tab("One"); await sleep(400); x.rec("h_back_clash", await clash()); x.rec("h_back_state", await x.state());
  // i 衝突の後に Enter（文を変えない → 断る、もう一度で上書き）
  await x.click(2, 12); await kb.type("p"); await sleep(200); x.cli(["set", "link.xlsx", "--sheet", "One", "C13", "q"]); await sleep(800);
  await kb.press("Enter"); await sleep(400); x.rec("i_enter1", { s: await x.state(), c: await x.input("One", "C13"), clash: await clash() });
  await kb.press("Enter"); await sleep(400); x.rec("i_enter2", { s: await x.state(), c: await x.input("One", "C13"), clash: await clash() });
  x.rec("posts", await x.posts());
});
