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
put() {
  cp "$1" "$2.new"
  mv -f "$2.new" "$2"
}
put _build/native/release/build/cmd/xcel/xcel.exe "$share/xcel"
put _build/native/release/build/cmd/xcel-serve/xcel-serve.exe "$share/xcel-serve"
put _build/js/release/build/web/web.js "$share/web.js"
# xcel のスキルは、置いたコマンドと同じ版の使い方をここで読む
put docs/agent-guide.md "$share/agent-guide.md"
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
