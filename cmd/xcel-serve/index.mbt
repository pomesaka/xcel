///|
/// 画面の HTML。格子は web/ の js が canvas に描き、上の帯にファイル名とシートのタブを置く。
/// 帯の色は ui-design の luma のテーマの header の役割（明暗）の値を写した。
/// FIXME: ui-design の token の CSS を読み込み（ui-design:setup）、ここの写しを消す
const INDEX_HTML : String =
  #|<!doctype html>
  #|<html lang="ja">
  #|<head>
  #|<meta charset="utf-8">
  #|<title>xcel</title>
  #|<style>
  #|  :root {
  #|    --header: #18302b; --header-foreground: #fbf9f3;
  #|    --header-muted-foreground: color-mix(in srgb, var(--header-foreground) 72%, var(--header));
  #|    --header-accent: color-mix(in srgb, var(--header-foreground) 14%, var(--header));
  #|    --header-accent-foreground: var(--header-foreground);
  #|    --ring: #c36c3f;
  #|    --font-control: ui-sans-serif, system-ui, "Hiragino Sans", sans-serif;
  #|    --control-hit-size: 2.75rem;
  #|    --band-h: var(--control-hit-size);
  #|  }
  #|  @media (prefers-color-scheme: dark) {
  #|    :root {
  #|      --header: #243c33; --header-foreground: #e4ece3;
  #|      --header-accent: #355244; --header-accent-foreground: #e4ece3;
  #|      --ring: #e4a276;
  #|    }
  #|  }
  #|  html, body { margin: 0; height: 100%; }
  #|  body { font: 13px var(--font-control); }
  #|  /* 帯は折り返してよい。狭い幅で状態の文がタブを覆わないよう、高さは中身に合わせ、格子の上端（--band-h）を js が合わせる */
  #|  #band { position: absolute; top: 0; left: 0; right: 0; min-height: var(--control-hit-size);
  #|    display: flex; flex-wrap: wrap; align-items: stretch; column-gap: 1rem; padding: 0 0.75rem;
  #|    background: var(--header); color: var(--header-foreground);
  #|    box-shadow: 0 1px 2px rgb(0 0 0 / 0.2); z-index: 1; }
  #|  #file { margin: 0; align-self: center; font-size: 0.875rem; font-weight: 500;
  #|    white-space: nowrap; overflow: hidden; text-overflow: ellipsis; max-width: 30ch; }
  #|  #tabs { display: flex; align-items: stretch; gap: 0.25rem; overflow-x: auto; min-width: 0; height: var(--control-hit-size); }
  #|  #tabs button { all: unset; box-sizing: border-box; padding: 0 0.75rem; white-space: nowrap;
  #|    min-width: var(--control-hit-size); text-align: center; cursor: pointer;
  #|    color: var(--header-muted-foreground); font-weight: 500; }
  #|  #tabs button:hover { color: var(--header-foreground); }
  #|  #tabs button[aria-selected="true"] { background: var(--header-accent); color: var(--header-accent-foreground); }
  #|  #tabs button:focus-visible { outline: 2px solid var(--ring); outline-offset: -2px; }
  #|  #status { flex: 1 1 16rem; margin: 0; padding: 0.5rem 0; align-self: center; text-align: right; }
  #|  #status:empty { display: none; }
  #|  #scroller { position: absolute; top: var(--band-h); left: 0; right: 0; bottom: 0; overflow: auto; }
  #|  /* canvas は見える大きさだけ。スクロールは下の scroller が受け、canvas は描き直すだけ */
  #|  #grid { position: absolute; top: var(--band-h); left: 0; pointer-events: none; }
  #|</style>
  #|</head>
  #|<body>
  #|<header id="band"><h1 id="file"></h1><nav id="tabs" role="tablist" aria-label="シート"></nav><p id="status" role="status"></p></header>
  #|<div id="scroller" role="tabpanel"><div id="spacer"></div></div><canvas id="grid"></canvas>
  #|<script src="/app.js"></script>
  #|</body>
  #|</html>
