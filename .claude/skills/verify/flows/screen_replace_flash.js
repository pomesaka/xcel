// covers: web/flash_ui.mbt, src/view/replace.mbt, src/view/change_event.mbt, cmd/xcel-serve/replace.mbt, cmd/xcel/remote.mbt, cmd/xcel/command.mbt
// 画面で、CLI の xcel replace が見えていないセルを置き換えたときの帯の下の知らせ（「…の語を置き換えた」）と、
// 見えているセルを置き換えたときに知らせを積まないこと、式だけに当たる置き換えの終了コードを見る。
// 前提: make_tbl_book.py で作ったブック（S の H1 "apple pie"、H2 "pineapple"、H3 は式）を、xcel-serve で開いてある。
// 使い方: node screen_replace_flash.js <木> <ポート> <ブックのフォルダ> <ブック名> <出力のフォルダ>
//   <木> は release でビルドした木（_build を持つ）。画像は <出力>/*.png、撮った状態は <出力>/shots.tsv（版は XCEL_VERIFY_REV）。
//   ブックの H 列を書き換えるので、流すたびにブックを作り直してサーバーを起動し直す。
// 出力: PASS/FAIL の行と、最後に ALL PASS か <n> FAILED。トークンは書かない。
const fs = require("fs");
const path = require("path");
const os = require("os");
const { execFileSync } = require("child_process");
const browserPaths = require("../browser_paths.js");

const [tree, port, dir, book, out] = process.argv.slice(2);
if (!out) throw new Error("使い方: node screen_replace_flash.js <木> <ポート> <ブックのフォルダ> <ブック名> <出力のフォルダ>");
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
// 帯の下の知らせ。出ていなければ null
async function notice(page) {
  return page.evaluate(() => {
    const n = document.getElementById("notice");
    return n && !n.hidden ? document.getElementById("notice-text").textContent : null;
  });
}

(async () => {
  const br = await browserPaths.chromium().launch({ executablePath: browserPaths.chromePath() });
  const ctx = await br.newContext({ viewport: { width: 1280, height: 800 } });
  const page = await ctx.newPage();
  await page.goto(`http://127.0.0.1:${port}/#k=${token}`);
  await page.getByRole("tab", { name: "S", exact: true }).click();
  await sleep(1000);
  await page.evaluate(() => document.getElementById("editor") && document.getElementById("editor").blur());

  // 見えている H1:H2 を置き換えると、格子で光らせ、知らせは積まない
  const r1 = cli(["replace", book, "--sheet", "S", "H1:H3", "apple", "pear"]);
  check("replace apple→pear が通る（H3 は式で kept）", r1.code === 0, r1, "code 0");
  await sleep(800);
  check("見えているセルの置き換えは知らせを積まない", (await notice(page)) === null, await notice(page), null);

  // 格子を下へ送り、H1:H2 を見えなくしてから置き換える
  const g = await page.locator("#grid").boundingBox();
  await page.mouse.click(g.x + 40, g.y + 200);
  for (let i = 0; i < 4; i++) { await page.keyboard.press("PageDown"); await sleep(150); }
  await sleep(800);
  const r2 = cli(["replace", book, "--sheet", "S", "H1:H3", "pear", "plum"]);
  check("replace pear→plum が通る", r2.code === 0, r2, "code 0");
  await sleep(1000);
  const text = await notice(page);
  check("見えていない置き換えの知らせ", text !== null && text.includes("H1 など2か所の語を置き換えた"), text, "… H1 など2か所の語を置き換えた");
  await shot(page, "replace-notice", "H1:H2 を見えなくしてから CLI の replace で置き換えた後の帯の下の知らせ");

  // 式だけに当たる置き換えは何も書かず、終了コード 1（kept だけでは 0 にならない）
  const r3 = cli(["replace", book, "--sheet", "S", "H3", "!", "?"]);
  check("式だけに当たる replace は終了コード 1", r3.code === 1, r3, "code 1");

  await br.close();
  console.log(failed === 0 ? "ALL PASS" : `${failed} FAILED`);
  process.exit(failed === 0 ? 0 : 1);
})().catch((e) => { console.error(mask(e.stack || e)); process.exit(2); });
