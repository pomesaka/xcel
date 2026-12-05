#!/bin/sh
# マージの前に通す検査。整形、公開インターフェース（.mbti）の更新、native と js の両方でのテスト。
# src/ のパッケージはブラウザ（js）でも動かすので、native だけで通しても足りない。
# .mbti が変わったら、その差分も一緒にコミットする（公開 API の変化をレビューで読むため）。
set -eu
cd "$(dirname "$0")/.."
moon fmt --check
moon info
moon test --target native
moon test --target js
