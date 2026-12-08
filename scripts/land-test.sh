#!/bin/sh
# land.sh の止まり方を、使い捨ての jj リポジトリで場面ごとに確かめる。check.sh が呼ぶ。
#   scripts/land-test.sh
# land.sh は main を動かすので、このリポジトリでは試せない。写しを小さなリポジトリに置き、check.sh と install.sh を
# 印を出すだけのものに替えて走らせる。場面ごとに、終わり方（exit）、main が動いたか、止まった後の @ の親が main か、
# 作業コピーに 0 バイトのファイルが残っていないか、ロックが外れたかを見る。
# 検査の間に作業コピーが動く場面は、印を出すだけの check.sh に LAND_TEST_HOOK で jj を打たせて作る。
# moon は、PATH の先に置いた偽物（.mbti を書くか、LAND_TEST_MOON=fail で落ちる）に替える。
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/land-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
fail=0
# PM は scripts/land.sh を直に打つ。下の場面は sh で走らせるので、実行権が外れても通ってしまう。ここで見る
if [ ! -x "$here/land.sh" ]; then
  echo "land-test: scripts/land.sh に実行権が無い（chmod +x）" >&2
  fail=1
fi
mkdir -p "$tmp/bin"
cat >"$tmp/bin/moon" <<'EOS'
#!/bin/sh
if [ "${LAND_TEST_MOON:-}" = fail ]; then
  echo "moon: 落とす" >&2
  exit 1
fi
printf 'resolved\n' >src/pkg.generated.mbti
EOS
chmod +x "$tmp/bin/moon"

# 場面 $1 を作って land.sh を走らせ、期待（$2: stop か land）と比べる
scene() {
  name="$1"
  want="$2"
  r="$tmp/$name/repo"
  w="$tmp/$name/land"
  mkdir -p "$r/scripts" "$r/src"
  cp "$here/land.sh" "$r/scripts/land.sh"
  cat >"$r/scripts/check.sh" <<'EOS'
#!/bin/sh
echo CHECK_RAN
case "${LAND_TEST_HOOK:-}" in
  (moved) jj new main --quiet ;;
  (conflict) jj new "$LAND_TEST_REV" "$LAND_TEST_OTHER" --quiet ;;
  (child) jj new --quiet ;;
  (main-moved) jj bookmark set main -r "$LAND_TEST_OTHER" --quiet ;;
  (write) echo x >src/written.txt ;;
  (check-fail) exit 1 ;;
esac
EOS
  printf '#!/bin/sh\n' >"$r/scripts/install.sh"
  chmod +x "$r"/scripts/*.sh
  echo a >"$r/src/a.txt"
  echo sp >"$r/src/with space.txt"
  echo jp >"$r/src/日本語.txt"
  echo q >"$r/src/q\".txt"
  printf '\0\1\2' >"$r/src/nul.bin"
  echo base >"$r/src/pkg.generated.mbti"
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
    mbti | moon-fail) echo rev >"$r/src/pkg.generated.mbti" ;;
    *) echo more >>"$r/src/a.txt" ;;
  esac
  (cd "$r" && jj commit -m "work $name" --quiet)
  rev="$(jj -R "$r" log --no-graph -r @- -T 'change_id.short()')"
  # rev と同じ行を違う中身にした、main の上の別の変更（衝突の場面で使う）
  (cd "$r" && jj new main --quiet && echo other >"$r/src/a.txt" && jj commit -m other --quiet)
  other="$(jj -R "$r" log --no-graph -r @- -T 'change_id.short()')"
  # .mbti だけが衝突する場面は、main を、.mbti を rev と違う中身にした変更へ進める
  case "$name" in
    (mbti | moon-fail)
      (cd "$r" && jj new main --quiet && echo main >"$r/src/pkg.generated.mbti" &&
        jj commit -m main-mbti --quiet && jj bookmark set main -r @- --quiet) ;;
  esac
  lock="$r/.jj/repo/land-lock"
  main_before="$(jj -R "$r" log --no-graph -r main -T 'commit_id')"
  # main-moved は検査のフックが main を other へ動かす。land.sh がそこから先へ動かさないかを見る
  if [ "$name" = main-moved ]; then
    main_before="$(jj -R "$r" log --no-graph -r "$other" -T 'commit_id')"
  fi
  # 取り込む変更が main と衝突する場面は、main を、同じ行を違う中身にした other へ進めておく
  if [ "$name" = conflict-early ]; then
    jj -R "$r" bookmark set main -r "$other" --quiet
    main_before="$(jj -R "$r" log --no-graph -r main -T 'commit_id')"
  fi
  rev_commit="$(jj -R "$r" log --no-graph -r "$rev" -T 'commit_id')"
  (cd "$w" && jj new main --quiet)
  # 既定のワークスペース（.git がある）の場面は、land.sh を走らせる間だけ .git を置く
  if [ "$name" = colocated ]; then
    mkdir "$w/.git"
  fi
  if [ "$name" = dirty ]; then
    echo more >>"$w/src/a.txt"
  fi
  if [ "$name" = locked ]; then
    mkdir "$lock"
  fi
  hook=""
  case "$name" in
    (moved | conflict | child | main-moved | write | check-fail) hook="$name" ;;
  esac
  moon_mode=""
  [ "$name" != moon-fail ] || moon_mode=fail
  set +e
  (cd "$w" && PATH="$tmp/bin:$PATH" LAND_TEST_MOON="$moon_mode" LAND_TEST_HOOK="$hook" LAND_TEST_REV="$rev" LAND_TEST_OTHER="$other" sh scripts/land.sh "$rev") >"$tmp/$name.log" 2>&1
  code=$?
  # 止まった後に打ち直しても、同じく止まる（何も出さずに通らない）
  if [ "$want" = stop ] && [ "$name" != dirty ]; then
    (cd "$w" && PATH="$tmp/bin:$PATH" LAND_TEST_MOON="$moon_mode" LAND_TEST_HOOK="$hook" LAND_TEST_REV="$rev" LAND_TEST_OTHER="$other" sh scripts/land.sh "$rev") >>"$tmp/$name.log" 2>&1
    again=$?
  else
    again=1
  fi
  set -e
  [ "$name" != colocated ] || rmdir "$w/.git"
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
      # land が作ったマージを捨てたか（見えるヘッドに merge: が残らない）
      [ -z "$(jj -R "$r" log --no-graph -r 'visible_heads()' -T 'description.first_line() ++ "\n"' | grep '^merge:')" ] || ok=no
      # 止まった理由が、この場面で見る段のものか（ほかの段で止まったのを取り違えない）。land.sh が出す理由の印で照らす
      case "$name" in
        empty-*) key=emptied ;;
        moved | child) key=target-replaced ;;
        conflict) key=target-conflict ;;
        conflict-early) key=conflict ;;
        moon-fail) key=crashed ;;
        write) key=written ;;
        check-fail) key=check ;;
        *) key="$name" ;;
      esac
      grep -qF "land: [$key]" "$tmp/$name.log" || ok=no
      ;;
    land)
      [ "$code" -eq 0 ] && [ "$moved" = yes ] && [ "$parent" = "$main_now," ] || ok=no
      # 入った main は、前の main と rev を親にするマージ
      [ "$(jj -R "$r" log --no-graph -r 'parents(main)' -T 'commit_id ++ "\n"' | sort)" = "$(printf '%s\n' "$main_before" "$rev_commit" | sort)" ] || ok=no
      # .mbti だけの衝突は、moon info（偽物は resolved と書く）で作り直した中身で入る
      if [ "$name" = mbti ]; then
        [ "$(jj -R "$r" file show -r main 'root-file:"src/pkg.generated.mbti"')" = resolved ] || ok=no
      fi
      ;;
  esac
  # ロックは、走った land.sh が外す。ほかの land.sh が持っている場面（locked）は残す
  if [ "$name" = locked ]; then
    [ -d "$lock" ] || ok=no
  else
    [ ! -e "$lock" ] || ok=no
  fi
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
scene locked stop
scene moved stop
scene conflict stop
scene child stop
scene main-moved stop
scene moon-fail stop
scene check-fail stop
scene conflict-early stop
scene colocated stop
scene write stop
scene dirty stop
scene delete land
scene add-empty land
scene ok land
scene mbti land
if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "land-test: 21 場面 ok"
