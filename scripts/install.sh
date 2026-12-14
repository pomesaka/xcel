#!/bin/sh
# main からビルドした xcel と xcel-serve を、どのフォルダからも打てるように ~/.local/bin に置く。
# ほかのプロジェクトのセッションは、xcel のスキルからこれを使う。land.sh が main を進めるたびに呼ぶ。
#   scripts/install.sh
set -eu
cd "$(dirname "$0")/.."
share="$HOME/.local/share/xcel"
bin="$HOME/.local/bin"
moon build --target native --release >/dev/null
moon build --target js --release >/dev/null
mkdir -p "$share" "$bin"
# WHY 別の名前に写してから rename: 動いている xcel-serve の実行ファイルを上書きすると、macOS ではそのプロセスが落ちることがある。
# rename なら、動いているプロセスは古い中身のまま走り続ける。
# WHY 中身が同じなら置き換えない: xcel channels の stale は、起動の後にファイルが更新されたかで古いチャネルとサーバーを
# 見分ける（cmd/local の process_stale）。中身の変わらない入れ直し（文書だけの land）で更新すると、全部が古いと出る。
# 置き換えたら 0、中身が同じで飛ばしたら 1 を返す。if と || の中で呼ぶと set -e が効かないので、写せなければ exit で止める。
put() {
  if cmp -s "$1" "$2"; then
    return 1
  fi
  cp "$1" "$2.new" || exit 1
  mv -f "$2.new" "$2" || exit 1
}
put _build/native/release/build/cmd/xcel/xcel.exe "$share/xcel" || true
put _build/native/release/build/cmd/xcel-serve/xcel-serve.exe "$share/xcel-serve" || true
# xcel-serve は画面の js を起動したときに 1 回だけ読むので、js だけが変わっても動いているサーバーは古い。
# 本体の更新時刻を進め、process_stale がそのサーバーを古いと見るようにする（動いているプロセスの中身は変わらない）
if put _build/js/release/build/web/web.js "$share/web.js"; then
  touch "$share/xcel-serve"
fi
# xcel のスキルは、置いたコマンドと同じ版の使い方をここで読む
put docs/agent-guide.md "$share/agent-guide.md" || true
ln -sf "$share/xcel" "$bin/xcel"
# xcel-serve は画面の js を XCEL_WEB_JS か作業フォルダの _build から読むので、置いた web.js を渡して起動する
cat >"$bin/xcel-serve.new" <<WRAP
#!/bin/sh
XCEL_WEB_JS="\${XCEL_WEB_JS:-$share/web.js}" exec "$share/xcel-serve" "\$@"
WRAP
chmod +x "$bin/xcel-serve.new"
mv -f "$bin/xcel-serve.new" "$bin/xcel-serve"
# コメントを受けるセッションは `claude --mcp-config <この JSON> --dangerously-load-development-channels server:xcel` で起動する。
# 届け先は起動したフォルダ（--root の既定）。プロジェクトごとに .mcp.json を置かずに済む
cat >"$share/channel.mcp.json.new" <<JSON
{ "mcpServers": { "xcel": { "command": "$bin/xcel", "args": ["channel"] } } }
JSON
mv -f "$share/channel.mcp.json.new" "$share/channel.mcp.json"
echo "install: $bin/xcel と $bin/xcel-serve を置いた"
