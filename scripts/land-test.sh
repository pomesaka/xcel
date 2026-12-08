#!/bin/sh
# land.sh の止まり方を、使い捨ての jj リポジトリで場面ごとに確かめる。check.sh が呼ぶ。
#   scripts/land-test.sh
# land.sh は main を動かすので、このリポジトリでは試せない。写しを小さなリポジトリに置き、check.sh と install.sh を
# 印を出すだけのものに替えて走らせる。場面ごとに、終わり方（exit）、main が動いたか、止まった後の @ の親が main か、
# 作業コピーに 0 バイトのファイルが残っていないかを見る。
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/land-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
fail=0

# 場面 $1 を作って land.sh を走らせ、期待（$2: stop か land）と比べる
scene() {
  name="$1"
  want="$2"
  r="$tmp/$name/repo"
  w="$tmp/$name/land"
  mkdir -p "$r/scripts" "$r/src"
  cp "$here/land.sh" "$r/scripts/land.sh"
  printf '#!/bin/sh\necho CHECK_RAN\n' >"$r/scripts/check.sh"
  printf '#!/bin/sh\n' >"$r/scripts/install.sh"
  chmod +x "$r"/scripts/*.sh
  echo a >"$r/src/a.txt"
  echo sp >"$r/src/with space.txt"
  echo jp >"$r/src/日本語.txt"
  echo q >"$r/src/q\".txt"
  printf '\0\1\2' >"$r/src/nul.bin"
  (
    cd "$r"
    jj git init --no-colocate --quiet
    jj commit -m base --quiet
    jj bookmark set main -r @- --quiet
    jj workspace add "$w" --quiet
    jj new main --quiet
  )
  # 担当の変更
  case "$name" in
    empty-all) for f in "$r"/src/* "$r"/scripts/*; do : >"$f"; done ;;
    empty-one) : >"$r/src/a.txt" ;;
    empty-space) : >"$r/src/with space.txt" ;;
    empty-jp) : >"$r/src/日本語.txt" ;;
    empty-nul) : >"$r/src/nul.bin" ;;
    empty-quote) : >"$r/src/q\".txt" ;;
    add-empty) : >"$r/src/new.txt" ;;
    delete) rm "$r/src/a.txt" ;;
    *) echo more >>"$r/src/a.txt" ;;
  esac
  (cd "$r" && jj commit -m "work $name" --quiet)
  rev="$(jj -R "$r" log --no-graph -r @- -T 'change_id.short()')"
  main_before="$(jj -R "$r" log --no-graph -r main -T 'commit_id')"
  (cd "$w" && jj new main --quiet)
  if [ "$name" = dirty ]; then
    echo more >>"$w/src/a.txt"
  fi
  set +e
  (cd "$w" && sh scripts/land.sh "$rev") >"$tmp/$name.log" 2>&1
  code=$?
  # 止まった後に打ち直しても、同じく止まる（何も出さずに通らない）
  if [ "$want" = stop ] && [ "$name" != dirty ]; then
    (cd "$w" && sh scripts/land.sh "$rev") >>"$tmp/$name.log" 2>&1
    again=$?
  else
    again=1
  fi
  set -e
  moved=no
  [ "$(jj -R "$r" log --no-graph -r main -T 'commit_id')" = "$main_before" ] || moved=yes
  parent="$(jj -R "$w" log --no-graph -r '@-' -T 'commit_id ++ ","')"
  main_now="$(jj -R "$r" log --no-graph -r main -T 'commit_id')"
  zero="$(cd "$w" && find . -path ./.jj -prune -o -type f -size 0 -print | tr '\n' ' ')"
  ok=yes
  case "$want" in
    stop)
      [ "$code" -ne 0 ] && [ "$again" -ne 0 ] && [ "$moved" = no ] || ok=no
      [ "$name" = dirty ] || [ "$parent" = "$main_now," ] || ok=no
      [ "$name" = dirty ] || [ -z "$zero" ] || ok=no
      # 止まった理由が、この場面で見る段のものか（ほかの段で止まったのを取り違えない）
      case "$name" in
        empty-*) grep -q '0 バイトにする' "$tmp/$name.log" || ok=no ;;
        dirty) grep -q '作業コピー（@）に変更がある' "$tmp/$name.log" || ok=no ;;
      esac
      ;;
    land)
      [ "$code" -eq 0 ] && [ "$moved" = yes ] && [ "$parent" = "$main_now," ] || ok=no
      ;;
  esac
  if [ "$ok" = no ]; then
    fail=1
    echo "land-test: $name は $want のはずが、exit=$code 打ち直し=$again main が動いた=$moved @ の親=$parent 0 バイト=[$zero]" >&2
    sed 's/^/  | /' "$tmp/$name.log" >&2
  fi
}

scene empty-all stop
scene empty-one stop
scene empty-space stop
scene empty-jp stop
scene empty-nul stop
scene empty-quote stop
scene dirty stop
scene delete land
scene add-empty land
scene ok land
if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "land-test: 10 場面 ok"
