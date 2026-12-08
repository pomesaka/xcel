// covers: cmd/xcel-serve/sheets.mbt, cmd/xcel-serve/book_edit.mbt
// 項目 8: 読めない式を持つブックのシートの編集の断り（bad.xlsx）。500 でなく 400 か 409 か
const { run, sleep } = require("./lib.js");
run(async (x) => {
  const h = async (path, body) => { const r = await x.api("POST", path, body); return [r.status, r.json && String(r.json.error || "").slice(0, 100)]; };
  const book = async () => { const r = await x.api("GET", "/api/book"); return { v: r.json.version, sheets: r.json.sheets.map((s) => (typeof s === "string" ? s : s.name)) }; };
  x.rec("start", await book());
  x.rec("rename_B", await h("/api/sheets/rename", { sheet: "B", name: "BB" }));
  x.rec("rename_A", await h("/api/sheets/rename", { sheet: "A", name: "AA" }));
  x.rec("delete_B", await h("/api/sheets/delete", { sheet: "B" }));
  x.rec("add", await h("/api/sheets/add", { name: "C" }));
  x.rec("cli_rename", (() => { const r = x.cli(["rename-sheet", "bad.xlsx", "B", "BB"]); return [r.code, (r.err || r.out).slice(0, 120)]; })());
  x.rec("end", await book());
  x.rec("server_alive", (await x.api("GET", "/api/book")).status);
});
