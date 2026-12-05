///|
/// 画面の HTML。中身は web/ の js が canvas に描く。
const INDEX_HTML : String =
  #|<!doctype html>
  #|<html lang="ja">
  #|<head>
  #|<meta charset="utf-8">
  #|<title>xcel</title>
  #|<style>
  #|  html, body { margin: 0; height: 100%; font: 13px "Hiragino Sans", "Yu Gothic UI", sans-serif; }
  #|  #scroller { position: absolute; inset: 0; overflow: auto; }
  #|  /* canvas は見える大きさだけ。スクロールは下の scroller が受け、canvas は描き直すだけ */
  #|  #grid { position: absolute; top: 0; left: 0; pointer-events: none; }
  #|</style>
  #|</head>
  #|<body>
  #|<div id="scroller"><div id="spacer"></div></div><canvas id="grid"></canvas>
  #|<script src="/app.js"></script>
  #|</body>
  #|</html>
