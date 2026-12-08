// covers: none
// 確かめの流れ（route/、compare/）が使う、playwright と chrome-headless-shell の置き場。
// playwright-cli の同梱の playwright は、入っていない版の chromium を探して起動できないので、入っている一番新しい
// chrome-headless-shell を executablePath に渡す。
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

// chrome-headless-shell の置き場。XCEL_VERIFY_CHROME が無ければ、ms-playwright の置き場の一番新しい版
function chromePath() {
  if (process.env.XCEL_VERIFY_CHROME) return process.env.XCEL_VERIFY_CHROME;
  const root = path.join(process.env.HOME, "Library/Caches/ms-playwright");
  if (!fs.existsSync(root)) throw new Error("ms-playwright の置き場が無い。XCEL_VERIFY_CHROME で chrome-headless-shell を渡す");
  const shells = fs.readdirSync(root).filter((d) => d.startsWith("chromium_headless_shell-"))
    .sort((a, b) => Number(b.split("-")[1]) - Number(a.split("-")[1]));
  for (const d of shells) {
    for (const sub of fs.readdirSync(path.join(root, d))) {
      const exe = path.join(root, d, sub, "chrome-headless-shell");
      if (fs.existsSync(exe)) return exe;
    }
  }
  throw new Error("chrome-headless-shell が無い。XCEL_VERIFY_CHROME で渡す");
}

// playwright の chromium。XCEL_VERIFY_PLAYWRIGHT（playwright のフォルダ）で渡す。無ければ playwright-cli に同梱のもの
function chromium() {
  const dir = process.env.XCEL_VERIFY_PLAYWRIGHT ||
    path.join(execFileSync("npm", ["root", "-g"], { encoding: "utf8" }).trim(), "@playwright/cli/node_modules/playwright");
  return require(dir).chromium;
}

module.exports = { chromePath, chromium };
