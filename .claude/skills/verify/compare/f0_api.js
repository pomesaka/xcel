// covers: cmd/xcel-serve/main.mbt, src/view/route.mbt, src/url/*.mbt
// SKILL.md の「確かめること」の API の状態コード、URL の逃がし方の違いを持つ要求（sort.xlsx）
const { run, sleep } = require("./lib.js");
const http = require("http");
run(async (x) => {
  const raw = (path, headers) => new Promise((res) => { const r = http.request({ host: "127.0.0.1", port: x.port, path, headers }, (s) => { let b = ""; s.on("data", (c) => (b += c)); s.on("end", () => res(s.statusCode)); }); r.on("error", (e) => res(String(e))); r.end(); });
  x.rec("no_token", await raw("/api/book", {}));
  x.rec("bad_host", await raw("/api/book", { "x-xcel-token": x.token, host: "evil.example:1" }));
  x.rec("bad_origin", await raw("/api/book", { "x-xcel-token": x.token, origin: "http://evil.example" }));
  for (const p of ["/api/sheet?name=S", "/api/sheet?name=Nope", "/api/cells?name=S&r=0&c=0", "/api/cells?name=S&r=-1&c=0", "/api/table?name=S&range=A1:E9&header_rows=1", "/api/table?name=S&range=ZZZ", "/api/table?name=Nope&range=A1:B2",
    "/api/cell?name=S&at=A1", "/api/cell?name=S&at=%41%31", "/api/cell?name=%53&at=A1", "/api/cell?name=S&at=A1:B2", "/api/find?name=S&q=1", "/api/find?name=S&q=", "/api/find?name=S&q=a+b", "/api/find?name=S&q=a%2Fb", "/api/find?name=S&q=%E3%81%82",
    "/api/edge?name=S&at=A1&dir=down", "/api/edge?name=S&at=A1&dir=bogus", "/api/region?name=S&at=A1", "/api/range?name=S&range=A1%3AB2", "/api/range?name=S&range=A1:B2", "/api/fill-down?name=S&range=A2", "/api/nope", "/api/cell?name=S&at=A1&name=T"]) {
    const r = await x.api("GET", p); x.rec(p, [r.status, r.body.length > 300 ? r.body.slice(0, 300) : r.body]);
  }
  // 並べ替え（SKILL の期待）
  const ids = async () => { const r = x.cli(["read", "sort.xlsx", "--sheet", "S", "--range", "A2:A9"]); return JSON.parse(r.out).cells.map((c) => c.text).join(","); };
  x.rec("sort_B", [x.cli(["sort", "sort.xlsx", "--sheet", "S", "A1:E9", "--key", "B", "--header"]).code, await ids()]);
  x.rec("sort_Bdesc", [x.cli(["sort", "sort.xlsx", "--sheet", "S", "A1:E9", "--key", "B:desc", "--header"]).code, await ids()]);
  const r = x.cli(["sort", "sort.xlsx", "--sheet", "S", "A1:E9", "--key", "E,B:desc", "--header"]); x.rec("sort_EB", [r.code, await ids()]);
  const undo = JSON.parse(r.out).undo; const u = await x.api("POST", "/api/sort", undo); x.rec("sort_undo", [u.status, await ids()]);
  const u2 = await x.api("POST", "/api/sort", undo); x.rec("sort_undo_again", u2.status);
  x.rec("sort_merge", [x.cli(["sort", "sort.xlsx", "--sheet", "M", "A1:B4", "--key", "A"]).code]);
  x.rec("sort_outside", [x.cli(["sort", "sort.xlsx", "--sheet", "S", "A1:E9", "--key", "G"]).code]);
  x.rec("G_after", x.cli(["read", "sort.xlsx", "--sheet", "S", "--range", "G1:G4"]).out.slice(0, 400));
});
