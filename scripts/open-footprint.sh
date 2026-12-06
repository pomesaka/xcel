#!/usr/bin/env bash
# open-bench を段ごとに止め、止めた時点の footprint と、そこまでの最大の footprint を vmmap で読む。
# RSS は macOS の圧縮でぶれるので、vmmap の Physical footprint を使う。数字だけを段ごとに 1 行の JSON で出す。
#   scripts/open-footprint.sh <book.xlsx> [段 ...]
# 段の既定は read inflate parse xlsx new。前提: moon build --target native --release を済ませてある。
set -euo pipefail

book="$1"
shift
stages=("$@")
if [ ${#stages[@]} -eq 0 ]; then stages=(read inflate parse xlsx new); fi
root="$(cd "$(dirname "$0")/.." && pwd)"
bin="$root/_build/native/release/build/cmd/open-bench/open-bench.exe"

# vmmap の「Physical footprint:」と「Physical footprint (peak):」の値を MB にする（K、M、G の単位を読む）
to_mb() { awk '{ v=$1; u=substr(v, length(v)); n=substr(v, 1, length(v)-1); if (u=="K") n/=1024; else if (u=="G") n*=1024; printf "%.1f", n }'; }

for stage in "${stages[@]}"; do
  out="$(mktemp)"
  "$bin" "$book" "${FOOTPRINT_N:-1}" "$stage" >"$out" 2>&1 &
  pid=$!
  until rg -q '^ready' "$out"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "open-bench が止まった（段 $stage）:" >&2
      cat "$out" >&2
      exit 1
    fi
    sleep 0.05
  done
  summary="$(vmmap --summary "$pid" 2>/dev/null)"
  kill "$pid"
  now="$(echo "$summary" | rg '^Physical footprint:' | awk '{ print $3 }' | to_mb)"
  peak="$(echo "$summary" | rg '^Physical footprint \(peak\):' | awk '{ print $4 }' | to_mb)"
  info="$(rg -v '^ready' "$out" | head -1)"
  rm -f "$out"
  printf '{"stage": "%s", "footprint_mb": %s, "peak_mb": %s, "info": %s}\n' "$stage" "$now" "$peak" "$info"
done
