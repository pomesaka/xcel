// covers: web/**, src/core/border.mbt, src/core/style.mbt, src/view/format.mbt, src/view/book_reply.mbt, src/view/change_event.mbt, cmd/xcel-serve/**, cmd/xcel/**
// 画面で、罫線の色（--border-color）、リンクのセルの左下の三角、rename-book の後の帯とタブの題を見る。
// 前提: make_tbl_book.py で作ったブック（S の E10:E12 に HYPERLINK、H1 に文字）を、xcel-serve で開いてある。
// 使い方: node screen_border_link_rename.js <木> <ポート> <ブックのフォルダ> <ブック名> <出力のフォルダ>
//   <木> は release でビルドした木（_build を持つ）。画像は <出力>/*.png、撮った状態は <出力>/shots.tsv（版は XCEL_VERIFY_REV）。
//   ブックの名前を <ブック名の頭>-renamed.xlsx に変えるので、流すたびにブックを作り直してサーバーを起動し直す。
// 出力: PASS/FAIL の行と、最後に ALL PASS か <n> FAILED。トークンは書かない。
const fs = require("fs");
const path = require("path");
const os = require("os");
const { execFileSync } = require("child_process");
const browserPaths = require("../browser_paths.js");

const [tree, port, dir, book, out] = process.argv.slice(2);
if (!out) throw new Error("使い方: node screen_border_link_rename.js <木> <ポート> <ブックのフォルダ> <ブック名> <出力のフォルダ>");
fs.mkdirSync(out, { recursive: true });
const token = fs.readFileSync(process.env.XCEL_TOKEN_FILE || path.join(os.homedir(), ".cache/xcel/token"), "utf8").trim();
const mask = (s) => String(s).split(token).join("<TOKEN>");
const exe = path.join(tree, "_build/native/release/build/cmd/xcel/xcel.exe");
const rev = process.env.XCEL_VERIFY_REV || "unknown";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failed = 0;
function check(name, ok, got, want) {
  if (ok) console.log(`PASS ${name}`);
  else { failed++; console.log(`FAIL ${name} got=${mask(JSON.stringify(got))} want=${JSON.stringify(want)}`); }
}
function cli(args) {
  // XCEL_PORT を付けない。ブックのパスからサーバーを見つける
  const env = { ...process.env }; delete env.XCEL_PORT;
  try { return { code: 0, out: execFileSync(exe, args, { cwd: dir, env, encoding: "utf8" }) }; }
  catch (e) { return { code: e.status, out: mask(e.stdout || ""), err: mask(e.stderr || "") }; }
}
async function shot(page, name, state) {
  const p = path.join(out, name + ".png");
  await page.screenshot({ path: p });
  fs.appendFileSync(path.join(out, "shots.tsv"), `${p}\t${rev}\t${state}\n`);
}

// 0 から数えた列 c、行 r のセルの、canvas の上の CSS の矩形。列は 64px、行は 20px（make_tbl_book.py は幅と高さを決めない）
async function cellRect(page, c, r) {
  return page.evaluate(([c, r]) => {
    const s = document.getElementById("scroller").getBoundingClientRect();
    const g = document.getElementById("grid").getBoundingClientRect();
    const x = s.left + 46 + 64 * c - g.left, y = s.top + 22 + 20 * r - g.top;
    return { x, y, w: 64, h: 20 };
  }, [c, r]);
}
// canvas の矩形の画素を数える。pred は [r,g,b] を受ける関数の綴り
async function count(page, rect, pred) {
  return page.evaluate(([rect, pred]) => {
    const cv = document.getElementById("grid");
    const k = cv.width / cv.getBoundingClientRect().width;
    const d = cv.getContext("2d").getImageData(Math.round(rect.x * k), Math.round(rect.y * k), Math.max(1, Math.round(rect.w * k)), Math.max(1, Math.round(rect.h * k))).data;
    const f = new Function("r", "g", "b", "return " + pred);
    let n = 0;
    for (let i = 0; i < d.length; i += 4) if (f(d[i], d[i + 1], d[i + 2])) n++;
    return n;
  }, [rect, pred]);
}

(async () => {
  // 罫線の色を CLI で引く（グレーの格子と、赤の太い外枠）
  const f1 = cli(["format", book, "--sheet", "S", "K2:M3", "--border", "all", "--border-color", "#D9D9D9"]);
  check("format --border-color #D9D9D9", f1.code === 0, f1, "code 0");
  const f2 = cli(["format", book, "--sheet", "S", "K6:L7", "--border", "outside", "--line", "medium", "--border-color", "#FF0000"]);
  check("format outside medium #FF0000", f2.code === 0, f2, "code 0");

  const br = await browserPaths.chromium().launch({ executablePath: browserPaths.chromePath() });
  const ctx = await br.newContext({ viewport: { width: 1280, height: 800 } });
  const page = await ctx.newPage();
  await page.goto(`http://127.0.0.1:${port}/#k=${token}`);
  await page.getByRole("tab", { name: "S", exact: true }).click();
  await sleep(1000);
  await page.evaluate(() => document.getElementById("editor") && document.getElementById("editor").blur());
  // 選択の枠が印に掛からないよう、離れたセル（A20）を選ぶ
  const a20 = await cellRect(page, 0, 19);
  const g = await page.locator("#grid").boundingBox();
  await page.mouse.click(g.x + a20.x + 32, g.y + a20.y + 10);
  await sleep(500);

  // 罫線の色: L2 の下の辺（L2 と L3 の境）の 1 本の線を、横に 40px 読む
  const L = 11;
  const l2 = await cellRect(page, L, 1);
  const gray = await count(page, { x: l2.x + 12, y: l2.y + l2.h - 2, w: 40, h: 4 }, "Math.abs(r-217)<=6 && Math.abs(g-217)<=6 && Math.abs(b-217)<=6");
  // 比べる所: 罫線の無い L15 の下の辺（目盛り線）
  const l15 = await cellRect(page, L, 14);
  const grayNo = await count(page, { x: l15.x + 12, y: l15.y + l15.h - 2, w: 40, h: 4 }, "Math.abs(r-217)<=6 && Math.abs(g-217)<=6 && Math.abs(b-217)<=6");
  const gridLine = await count(page, { x: l15.x + 12, y: l15.y + l15.h - 2, w: 40, h: 4 }, "r<250");
  check("L2 の下の辺に #D9D9D9 の線", gray >= 30, { gray, grayNo, gridLine }, "gray >= 30");
  check("目盛り線は #D9D9D9 と違う色（比べる所）", grayNo < 10 && gridLine >= 30, { grayNo, gridLine }, "grayNo < 10, gridLine >= 30");
  const k6 = await cellRect(page, 10, 5);
  const red = await count(page, { x: k6.x + 10, y: k6.y - 2, w: 100, h: 4 }, "r>200 && g<60 && b<60");
  check("K6 の上の辺に赤の線", red >= 80, { red }, ">= 80");

  // リンクの三角: E10:E12（列 4、行 9..11）の左下の 6px 四方の青の画素
  const blue = "b>150 && b-r>60";
  const tri = [];
  for (const r of [9, 10, 11]) {
    const e = await cellRect(page, 4, r);
    tri.push(await count(page, { x: e.x, y: e.y + e.h - 6, w: 6, h: 6 }, blue));
  }
  check("E10（書式なし）に三角", tri[0] >= 6, tri, "each >= 6");
  check("E11（色だけ）に三角", tri[1] >= 6, tri, "each >= 6");
  check("E12（下線あり）にも三角（書式で変えない）", tri[2] >= 6, tri, "each >= 6");
  const h1 = await cellRect(page, 7, 0);
  const noTri = await count(page, { x: h1.x, y: h1.y + h1.h - 6, w: 6, h: 6 }, blue);
  check("リンクでない H1 に三角が無い", noTri === 0, noTri, 0);
  await shot(page, "border-link", "K2:M3 に #D9D9D9 の格子、K6:L7 に赤の太い外枠、E10:E12 のリンクに左下の三角");

  // 撮った画像の K1:M8 と E9:E13 を拡大して見られるよう、切り出しも撮る
  await page.screenshot({ path: path.join(out, "border-zoom.png"), clip: { x: g.x + l2.x - 64 - 10, y: g.y + l2.y - 30, width: 230, height: 180 } });
  fs.appendFileSync(path.join(out, "shots.tsv"), `${path.join(out, "border-zoom.png")}\t${rev}\tK1:M8 の切り出し\n`);
  const e10 = await cellRect(page, 4, 9);
  await page.screenshot({ path: path.join(out, "link-zoom.png"), clip: { x: g.x + e10.x - 10, y: g.y + e10.y - 10, width: 90, height: 80 } });
  fs.appendFileSync(path.join(out, "shots.tsv"), `${path.join(out, "link-zoom.png")}\t${rev}\tE10:E12 の切り出し\n`);

  // rename-book: 開いたままの画面の帯（#file）とタブの題（document.title）が変わる
  const before = { file: await page.locator("#file").textContent(), title: await page.title() };
  const newName = book.replace(/\.xlsx$/, "") + "-renamed.xlsx";
  const rn = cli(["rename-book", book, newName]);
  check("rename-book の終了コード 0", rn.code === 0, rn, "code 0");
  await sleep(1000);
  const after = { file: await page.locator("#file").textContent(), title: await page.title() };
  check("帯のファイル名が新しい名前", after.file === newName, { before, after }, newName);
  check("タブの題に新しい名前が入り、元の名前が無い", after.title.includes(newName) && !after.title.includes(book + " ") && after.title !== before.title, { before, after }, newName);
  await shot(page, "renamed", `rename-book ${book} → ${newName} の後`);
  // 名前を変えた後も、画面から書ける（同じサーバーにつながったまま）
  const c1 = await cellRect(page, 0, 24);
  await page.mouse.click(g.x + c1.x + 32, g.y + c1.y + 10);
  await page.keyboard.type("after-rename");
  await page.keyboard.press("Enter");
  await sleep(800);
  const rd = cli(["read", newName, "--sheet", "S", "--range", "A25"]);
  check("画面で書いた値が、新しいパスの xcel read に出る（source server）", rd.code === 0 && rd.out.includes("after-rename") && rd.out.includes('"source":"server"'), rd, "after-rename, server");
  await shot(page, "renamed-typed", "名前を変えた後に A25 へ打って Enter");
  await br.close();
  console.log(failed ? `${failed} FAILED` : "ALL PASS");
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.log("FAIL exception " + mask(e.stack || e)); process.exit(1); });
