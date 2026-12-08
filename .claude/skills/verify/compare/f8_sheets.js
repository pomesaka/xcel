// covers: cmd/xcel-serve/sheets.mbt, cmd/xcel-serve/book_edit.mbt, src/calc/edits.mbt, web/sheets_ui.mbt
// 項目 8: シートの足し、名前の変更、削除（CLI と HTTP）、断り、循環参照の印（sheets.xlsx）
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const p = await x.browser();
  const tabs = async () => p.evaluate(() => [...document.querySelectorAll("#tabs [role=tab]")].map((t) => t.textContent + (t.getAttribute("aria-selected") === "true" ? "*" : "")));
  const book = async () => { const r = await x.api("GET", "/api/book"); return { v: r.json.version, sheets: r.json.sheets.map((s) => (typeof s === "string" ? s : s.name)), circular: r.json.circular }; };
  const short = (r) => ({ code: r.code, out: (r.out || "").slice(0, 200), err: (r.err || "").slice(0, 200) });
  x.rec("start", { b: await book(), t: await tabs() });
  // 循環参照
  x.rec("circ_set", short(x.cli(["set", "sheets.xlsx", "--sheet", "Calc", "Z1", "=Z1+1"])));
  x.rec("circ_book", await book());
  x.rec("add", short(x.cli(["add-sheet", "sheets.xlsx", "New"]))); await sleep(500); x.rec("add_tabs", await tabs());
  x.rec("rename", short(x.cli(["rename-sheet", "sheets.xlsx", "空白 入り", "Sp 2"]))); await sleep(500); x.rec("rename_tabs", await tabs());
  x.rec("rename_calc", short(x.cli(["rename-sheet", "sheets.xlsx", "Calc", "Calc2"]))); await sleep(500);
  x.rec("circ_after_rename", await book());
  { const r = await x.api("GET", "/api/cells?name=Calc2&r=0&c=0"); x.rec("circ_chunk_has_Z1", r.status + " " + /Z1|#/.test(r.body)); }
  x.rec("delete", short(x.cli(["delete-sheet", "sheets.xlsx", "Data"]))); await sleep(500); x.rec("delete_tabs", { t: await tabs(), b: await book() });
  // HTTP の断り
  const h = async (path, body) => { const r = await x.api("POST", path, body); return [r.status, r.json && (r.json.error || "").slice(0, 80)]; };
  x.rec("http_dup", await h("/api/sheets/rename", { sheet: "New", name: "calc2" }));
  x.rec("http_bad", await h("/api/sheets/rename", { sheet: "New", name: "a/b" }));
  x.rec("http_nosheet", await h("/api/sheets/rename", { sheet: "Nope", name: "Z" }));
  x.rec("http_add_dup", await h("/api/sheets/add", { name: "NEW" }));
  x.rec("http_del_nosheet", await h("/api/sheets/delete", { sheet: "Nope" }));
  x.rec("del_new", await h("/api/sheets/delete", { sheet: "New" }));
  x.rec("del_sp2", await h("/api/sheets/delete", { sheet: "Sp 2" }));
  x.rec("del_last", await h("/api/sheets/delete", { sheet: "Calc2" }));
  x.rec("end", { b: await book(), t: await tabs() });
  await x.shot("sheets_end");
  // 画面のタブで名前を変える
  await p.locator("#tabs [role=tab]", { hasText: /^Calc2$/ }).dblclick(); await sleep(300);
  await p.keyboard.press("Meta+a"); await p.keyboard.type("C3"); await p.keyboard.press("Enter"); await sleep(600);
  x.rec("ui_rename_C3", { t: await tabs(), st: (await x.state()).status, b: await book() });
  await p.locator("#tabs [role=tab]").first().dblclick(); await sleep(300);
  await p.keyboard.press("Meta+a"); await p.keyboard.type("Calc9"); await p.keyboard.press("Enter"); await sleep(600);
  x.rec("ui_rename", { t: await tabs(), b: await book() });
  await p.click("#sheet-add"); await sleep(600); x.rec("ui_add", { t: await tabs(), b: await book() });
});
