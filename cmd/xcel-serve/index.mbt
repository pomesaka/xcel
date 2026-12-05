///|
/// 画面の HTML の頭（テーマの CSS の前まで）。格子は web/ の js が canvas に描き、上の帯にファイル名とシートのタブを置く。
const INDEX_HEAD : String =
  #|<!doctype html>
  #|<html lang="ja">
  #|<head>
  #|<meta charset="utf-8">
  #|<meta name="viewport" content="width=device-width, initial-scale=1">
  #|<title>xcel</title>
  #|<script>
  #|  // 明暗は OS の設定に合わせる（ui-design の luma のテーマ）
  #|  (() => { const q = matchMedia("(prefers-color-scheme: dark)"); const set = () => { document.documentElement.dataset.theme = q.matches ? "luma-dark" : "luma-light"; }; set(); q.addEventListener("change", set); })();
  #|</script>
  #|<style>

///|
/// テーマの後ろの CSS と、本体。帯とコメントのパネルは ui-design の token（theme.mbt）で組む。
/// コメントのパネルの組み立ては、ui-design の案（格子の右に並ぶパネル）のモックを写した。DOM は web/dom_comments.mbt が描く。
const INDEX_TAIL : String =
  #|  html, body { margin: 0; height: 100%; }
  #|  body { background: var(--background); color: var(--foreground);
  #|    font: var(--text-action)/var(--text-action-line-height) var(--font-control); }
  #|  .sr-only { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); white-space: nowrap; }
  #|  :focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: var(--focus-outline-offset); }
  #|  .ico { width: 1em; height: 1em; flex: none; fill: none; stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
  #|  .spinner { display: inline-block; width: 1em; height: 1em; flex: none; box-sizing: border-box; border-radius: var(--radius-full);
  #|    border: 0.12em solid color-mix(in srgb, currentColor 30%, transparent); border-top-color: currentColor; animation: spin 1s linear infinite; }
  #|  @keyframes spin { to { transform: rotate(1turn); } }
  #|  @media (prefers-reduced-motion: reduce) { .spinner { animation: none; } }
  #|  /* 帯は折り返してよい。狭い幅で状態の文がタブを覆わないよう、高さは中身に合わせ、格子の上端（--band-h）を js が合わせる */
  #|  #band { position: absolute; top: 0; left: 0; right: 0; min-height: var(--control-hit-size);
  #|    display: flex; flex-wrap: wrap; align-items: stretch; column-gap: var(--space-4); padding: 0 var(--space-3);
  #|    background: var(--header); color: var(--header-foreground); box-shadow: var(--shadow-sm); z-index: 3; }
  #|  #file { margin: 0; align-self: center; font: var(--weight-control) var(--text-action)/var(--text-action-line-height) var(--font-control);
  #|    white-space: nowrap; overflow: hidden; text-overflow: ellipsis; max-width: 30ch; min-width: 0; flex: 0 1 auto; }
  #|  #tabs { display: flex; align-items: stretch; gap: var(--space-1); overflow-x: auto; min-width: 0; flex: 1 1 0; height: var(--control-hit-size); }
  #|  #tabs button, .band-btn { all: unset; box-sizing: border-box; display: inline-flex; align-items: center; justify-content: center; gap: var(--space-2);
  #|    padding: 0 var(--space-3); white-space: nowrap; min-width: var(--control-hit-size); cursor: pointer; flex: none;
  #|    color: var(--header-muted-foreground); font-weight: var(--weight-control); }
  #|  #tabs button:hover, .band-btn:hover { color: var(--header-foreground); }
  #|  #tabs button[aria-selected="true"], .band-btn[aria-expanded="true"] { background: var(--header-accent); color: var(--header-accent-foreground); }
  #|  #tabs button:focus-visible, .band-btn:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: calc(var(--focus-outline-width) * -1); }
  #|  #status { flex: 1 1 4rem; margin: 0; padding: var(--space-2) 0; align-self: center; text-align: right; }
  #|  #status:empty { display: none; }
  #|  #comments-toggle { height: var(--control-hit-size); margin-left: auto; }
  #|  #comments-toggle .ico { font-size: var(--icon-size-action); }
  #|  .count { display: inline-flex; align-items: center; gap: var(--space-1); padding: 0 var(--space-2); border-radius: var(--radius-full);
  #|    font-variant-numeric: tabular-nums; line-height: var(--text-caption-line-height); }
  #|  .count-reply { background: var(--header-foreground); color: var(--header); }
  #|  .count-unsent { background: var(--warning); color: var(--warning-foreground); }
  #|  .count .ico { width: 0.875em; height: 0.875em; }
  #|  /* 数式バー。帯の 2 行目に置き、帯の高さ（--band-h）に入れる */
  #|  /* 狭い幅と文字の拡大では、数式バーをコメントの入口の下へ折り返す（入力欄の幅が 0 まで縮んで見えなくならないように） */
  #|  #bar { flex: 1 0 100%; min-width: 0; display: flex; flex-wrap: wrap; row-gap: var(--space-1); align-items: center; gap: var(--space-2); padding: 0 0 var(--space-2); }
  #|  #addr { min-width: 4.5rem; font-variant-numeric: tabular-nums; color: var(--header-muted-foreground); font-weight: var(--weight-control); }
  #|  /* 選んだセルにコメントがあるときだけ出る。高さは数式バーに合わせ、帯の 2 行目を高くしない */
  #|  #cell-comment { all: unset; box-sizing: border-box; display: inline-flex; align-items: center; gap: var(--space-1); height: 1.75rem;
  #|    padding: 0 var(--space-2); border-radius: var(--radius-field); cursor: pointer; white-space: nowrap;
  #|    background: var(--header-accent); color: var(--header-accent-foreground); font-weight: var(--weight-control); }
  #|  #cell-comment[hidden] { display: none; }
  #|  #cell-comment:hover { background: color-mix(in srgb, var(--header-foreground) 22%, var(--header)); }
  #|  #cell-comment:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: 1px; }
  #|  #input { flex: 1 1 8rem; min-width: 0; height: 1.75rem; box-sizing: border-box; padding: 0 var(--space-2); border: 0; border-radius: var(--radius-field);
  #|    background: var(--header-foreground); color: var(--header); font: inherit; }
  #|  #input:focus-visible { outline-offset: 1px; }
  #|  @media (max-width: 639px) {
  #|    #file { flex: 1 1 0; max-width: none; }
  #|    #comments-toggle { order: 1; }
  #|    #comments-toggle .label { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
  #|    #tabs { order: 2; flex: 1 0 100%; }
  #|    #status { order: 3; }
  #|    #bar { order: 4; }
  #|  }
  #|  /* セルの上に重ねる入力欄。編集していない間も選んだセルの上に見えない形で置き、打った文字と変換を受ける */
  #|  #editor { position: absolute; z-index: 2; box-sizing: border-box; margin: 0; padding: 0 2px; border: 2px solid #1f7a4d;
  #|    font: 11px ui-sans-serif, system-ui, "Hiragino Sans", sans-serif; background: #fff; color: #000; outline: none;
  #|    opacity: 0; pointer-events: none; }
  #|  #editor.editing { opacity: 1; pointer-events: auto; }
  #|  /* 格子は Excel に似せた白地のまま（明暗で変えない）。パネルを開くと、その幅だけ狭くなる */
  #|  :root { --panel-w: min(24rem, 45vw); --panel-open: 0px; }
  #|  @media (max-width: 1023px) { :root { --panel-w: min(20rem, 45vw); } }
  #|  body.comments-open { --panel-open: var(--panel-w); }
  #|  #scroller { position: absolute; top: var(--band-h); left: 0; right: var(--panel-open); bottom: 0; overflow: auto; background: #fff; }
  #|  /* canvas は見える大きさだけ。スクロールは下の scroller が受け、canvas は描き直すだけ */
  #|  #grid { position: absolute; top: var(--band-h); left: 0; pointer-events: none; }
  #|
  #|  /* コメントのパネル。格子の右に重ねずに並べる。狭い幅では下から出るシート */
  #|  #comments { position: absolute; top: var(--band-h); right: 0; bottom: 0; width: var(--panel-w); z-index: 2;
  #|    display: flex; flex-direction: column; box-sizing: border-box;
  #|    background: var(--card); color: var(--card-foreground); border-left: 1px solid var(--border); }
  #|  #comments[hidden] { display: none; }
  #|  @media (max-width: 639px) {
  #|    body.comments-open { --panel-open: 0px; }
  #|    #comments { position: fixed; top: auto; left: 0; right: 0; bottom: 0; width: auto; height: min(85dvh, max(60dvh, 26rem)); z-index: 4; border-left: 0;
  #|      border-top: 1px solid var(--border); border-radius: var(--radius-drawer) var(--radius-drawer) 0 0; box-shadow: var(--shadow-lg); }
  #|  }
  #|  .view { display: flex; flex-direction: column; min-height: 0; flex: 1; }
  #|  .view[hidden] { display: none; }
  #|  .panel-head { display: flex; flex-wrap: wrap; align-items: center; gap: var(--space-2); padding: var(--space-1) var(--space-1) var(--space-1) var(--space-4);
  #|    border-bottom: 1px solid var(--border); min-height: var(--control-hit-size); }
  #|  .panel-head.back-head { padding-left: var(--space-1); }
  #|  #view-list .panel-head { align-items: flex-start; }
  #|  #view-new .composer { border-top: 0; padding-top: var(--space-4); }
  #|  .panel-body { flex: 1; min-height: 0; overflow: auto; overscroll-behavior: contain; }
  #|  .grow { flex: 1; min-width: 0; }
  #|  .btn { all: unset; box-sizing: border-box; display: inline-flex; align-items: center; justify-content: center; gap: var(--space-2); flex: none;
  #|    height: var(--space-8); padding: 0 var(--space-3); border: 1px solid transparent; border-radius: var(--radius-field); cursor: pointer; white-space: nowrap;
  #|    font: var(--weight-control) var(--text-action)/var(--text-action-line-height) var(--font-control);
  #|    transition: background-color var(--duration-release) var(--ease-release); }
  #|  @media (pointer: coarse) { .btn { height: var(--control-hit-size); } }
  #|  @media (prefers-reduced-motion: reduce) { .btn { transition: none; } }
  #|  .btn:active:not([aria-disabled="true"]) { transform: translateY(var(--press-depth)); }
  #|  .btn.primary { background: var(--primary); color: var(--primary-foreground); }
  #|  .btn.primary:hover { background: var(--primary-hover); }
  #|  .btn.secondary { background: var(--secondary); color: var(--secondary-foreground); }
  #|  .btn.secondary:hover { background: var(--secondary-hover); }
  #|  .btn.ghost { background: transparent; color: var(--control-foreground); }
  #|  .btn.ghost:hover { background: var(--accent); color: var(--accent-foreground); }
  #|  .btn.icon { width: var(--control-hit-size); height: var(--control-hit-size); padding: 0; }
  #|  .btn.icon .ico { font-size: var(--icon-size-action); }
  #|  .btn[aria-busy="true"] { cursor: progress; }
  #|  .filters { display: flex; flex-wrap: wrap; align-items: center; gap: var(--space-2); flex: 1; min-width: 0; padding: var(--space-1) 0; }
  #|  .seg { display: inline-flex; border: 1px solid var(--input); border-radius: var(--radius-field); overflow: hidden; }
  #|  .seg button, .toggle { all: unset; box-sizing: border-box; display: inline-flex; align-items: center; gap: var(--space-1); height: var(--space-8);
  #|    padding: 0 var(--space-3); cursor: pointer; white-space: nowrap; color: var(--control-foreground); font-weight: var(--weight-control); }
  #|  @media (pointer: coarse) { .seg button, .toggle { height: var(--control-hit-size); } }
  #|  .seg button + button { border-left: 1px solid var(--input); }
  #|  .seg button[aria-checked="true"], .toggle[aria-pressed="true"] { background: var(--selected); color: var(--selected-foreground); box-shadow: inset 0 0 0 1px var(--selected-border); }
  #|  .seg button:focus-visible, .toggle:focus-visible { outline-offset: calc(var(--focus-outline-width) * -1); }
  #|  .seg .n { font-variant-numeric: tabular-nums; color: var(--reading-secondary); font-weight: var(--weight-body); }
  #|  .toggle { border: 1px solid var(--input); border-radius: var(--radius-field); }
  #|  .toggle .ico { visibility: hidden; }
  #|  .toggle[aria-pressed="true"] .ico { visibility: visible; }
  #|  .group-name { margin: 0; padding: var(--space-3) var(--space-4) var(--space-1); font: var(--weight-control) var(--text-caption)/var(--text-caption-line-height) var(--font-control);
  #|    color: var(--reading-secondary); overflow-wrap: anywhere; }
  #|  .rows { list-style: none; margin: 0; padding: 0; }
  #|  .row { all: unset; box-sizing: border-box; display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: var(--space-1) var(--space-3); width: 100%;
  #|    padding: var(--space-3) var(--space-4); border-bottom: 1px solid var(--border); cursor: pointer; }
  #|  .row:hover { background: var(--muted); }
  #|  .row[aria-current="true"] { background: var(--selected); box-shadow: inset 0 0 0 1px var(--selected-border); }
  #|  .row:focus-visible { outline-offset: calc(var(--focus-outline-width) * -1); }
  #|  .addr { font-variant-numeric: tabular-nums; font-weight: var(--weight-control); overflow-wrap: anywhere; }
  #|  .excerpt { grid-column: 1 / -1; margin: 0; font: var(--weight-body) var(--text-body)/var(--text-body-line-height) var(--font-body);
  #|    display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; overflow-wrap: anywhere; }
  #|  .row.is-resolved .excerpt, .row.is-resolved .addr { color: var(--reading-secondary); }
  #|  .state { display: inline-flex; align-items: center; gap: var(--space-1); white-space: nowrap; font: var(--weight-control) var(--text-caption)/var(--text-caption-line-height) var(--font-control); }
  #|  .state.reply { color: var(--info); }
  #|  .state.unsent { color: var(--warning); }
  #|  .state.waiting { color: var(--reading-secondary); }
  #|  .state.resolved { color: var(--success); }
  #|  .empty { padding: var(--space-6) var(--space-4); display: flex; flex-direction: column; align-items: flex-start; gap: var(--space-3); }
  #|  .empty p { margin: 0; color: var(--muted-foreground); font: var(--text-body)/var(--text-body-line-height) var(--font-body); }
  #|  .loading { display: flex; align-items: center; gap: var(--space-2); padding: var(--space-6) var(--space-4); color: var(--reading-secondary); }
  #|  .msgbox { display: flex; flex-wrap: wrap; align-items: flex-start; gap: var(--space-2) var(--space-3); margin: var(--space-3) var(--space-4) 0;
  #|    padding: var(--space-3); border: 1px solid; border-radius: var(--radius-card); background: var(--card); color: var(--card-foreground); }
  #|  .msgbox.warning { border-color: var(--warning); }
  #|  .msgbox.error { border-color: var(--destructive); }
  #|  .msgbox.info { border-color: var(--info); }
  #|  .msgbox .mb-main { display: flex; gap: var(--space-3); flex: 1 1 10rem; min-width: 0; }
  #|  .msgbox.stack .mb-actions { flex: 1 0 100%; box-sizing: border-box; margin-left: 0; padding-left: calc(var(--icon-size-action) + var(--space-3)); }
  #|  .mb-body code.cmd { display: block; margin: var(--space-1) 0; padding: var(--space-1) var(--space-2); }
  #|  .msgbox .mb-main > .ico { margin-top: var(--space-1); font-size: var(--icon-size-action); }
  #|  .msgbox.warning .mb-main > .ico, .msgbox.warning .mb-title { color: var(--warning); }
  #|  .msgbox.error .mb-main > .ico, .msgbox.error .mb-title { color: var(--destructive); }
  #|  .msgbox.info .mb-main > .ico, .msgbox.info .mb-title { color: var(--info); }
  #|  .mb-text { display: flex; flex-direction: column; gap: var(--space-1); min-width: 0; }
  #|  .mb-title { margin: 0; font: var(--weight-control) var(--text-body)/var(--text-body-line-height) var(--font-control); }
  #|  .mb-body { margin: 0; font: var(--weight-body) var(--text-body)/var(--text-body-line-height) var(--font-body); overflow-wrap: anywhere; }
  #|  .mb-body code { font: var(--text-caption)/var(--text-caption-line-height) var(--font-mono); background: var(--muted); color: var(--foreground); padding: 0 var(--space-1); border-radius: var(--radius-field); overflow-wrap: anywhere; }
  #|  .mb-actions { display: flex; align-items: center; gap: var(--space-1); margin-left: auto; }
  #|  [tabindex="-1"]:focus { outline: none; }
  #|  .thread-title { flex: 1 1 4rem; margin: 0; font: var(--weight-heading) var(--text-section)/var(--text-section-line-height) var(--font-heading); display: flex; align-items: baseline; gap: var(--space-2); min-width: 0; }
  #|  .thread-title .sheetname { font: var(--weight-control) var(--text-caption)/var(--text-caption-line-height) var(--font-control); color: var(--reading-secondary);
  #|    overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; }
  #|  .thread-title .range { font-variant-numeric: tabular-nums; white-space: nowrap; }
  #|  .thread { list-style: none; margin: 0; padding: var(--space-4); display: flex; flex-direction: column; gap: var(--space-4); }
  #|  .msg { display: flex; flex-direction: column; gap: var(--space-1); }
  #|  .msg.human { margin-left: var(--space-8); padding: var(--space-3); border-radius: var(--radius-card); background: var(--background); color: var(--foreground); }
  #|  .meta { display: flex; flex-wrap: wrap; align-items: center; gap: var(--space-2); font: var(--text-caption)/var(--text-caption-line-height) var(--font-control); color: var(--reading-secondary); }
  #|  .meta .who { font-weight: var(--weight-control); color: var(--foreground); }
  #|  .meta .state { font-size: inherit; }
  #|  .text { margin: 0; font: var(--weight-body) var(--text-body)/var(--text-body-line-height) var(--font-body); white-space: pre-wrap; overflow-wrap: anywhere; }
  #|  .resolved-line { display: flex; align-items: center; gap: var(--space-2); padding: 0 var(--space-4) var(--space-4); }
  #|  .composer { display: flex; flex-direction: column; gap: var(--space-2); padding: var(--space-3) var(--space-4); border-top: 1px solid var(--border); }
  #|  .composer .msgbox { margin: 0; }
  #|  .composer label { font: var(--weight-control) var(--text-caption)/var(--text-caption-line-height) var(--font-control); }
  #|  .composer textarea { box-sizing: border-box; width: 100%; min-height: 4.5rem; max-height: 40dvh; resize: vertical; padding: var(--space-2) var(--space-3);
  #|    border: 1px solid var(--input); border-radius: var(--radius-field); background: var(--card); color: var(--card-foreground);
  #|    font: var(--weight-body) var(--text-body)/var(--text-body-line-height) var(--font-body); }
  #|  .composer textarea:focus-visible { outline-offset: 1px; }
  #|  .composer textarea[readonly] { color: var(--reading-secondary); }
  #|  .composer .actions { display: flex; justify-content: flex-end; gap: var(--space-2); }
  #|  .composer[hidden] { display: none; }
  #|  /* やりとりと書く欄を 1 つの scroll に入れ、書く欄だけを下に留める */
  #|  .composer.sticky { position: sticky; bottom: 0; background: var(--card); }
  #|  #reply-unsent:not(:empty) { padding: 0 var(--space-4) var(--space-4); }
  #|  #reply-unsent .msgbox { margin: 0; }
  #|  /* 狭い幅の下から出るシートでは、下に留めた書く欄がやりとりを覆わないよう、送るを書く欄の横に置いて低くする */
  #|  @media (max-width: 639px) {
  #|    #reply-form { display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: end; column-gap: var(--space-2); }
  #|    #reply-form > #reply-error, #reply-form > label { grid-column: 1 / -1; }
  #|    #reply-form textarea { height: 3.5rem; min-height: var(--control-hit-size); max-height: 25dvh; }
  #|  }
  #|</style>
  #|</head>
  #|<body>
  #|<header id="band"><h1 id="file"></h1><nav id="tabs" role="tablist" aria-label="シート"></nav><p id="status" role="status"></p>
  #|<button id="comments-toggle" class="band-btn" type="button" aria-controls="comments" aria-expanded="false" aria-keyshortcuts="Meta+Alt+M Control+Alt+M"></button>
  #|<div id="bar"><span id="addr" aria-hidden="true"></span><button id="cell-comment" type="button" hidden></button><input id="input" aria-label="数式バー" autocomplete="off" spellcheck="false"></div></header>
  #|<div id="scroller" data-theme="luma-light" role="tabpanel" tabindex="-1"><div id="spacer"></div></div><canvas id="grid"></canvas>
  #|<input id="editor" autocomplete="off" spellcheck="false">
  #|<aside id="comments" aria-label="コメント" hidden>
  #|  <div id="panel-banner"></div>
  #|  <section id="view-list" class="view" aria-label="コメントの一覧">
  #|    <div class="panel-head">
  #|      <div class="filters">
  #|        <div class="seg" role="radiogroup" aria-label="状態で絞り込む" id="seg"></div>
  #|        <button class="toggle" id="this-sheet" type="button" aria-pressed="false"></button>
  #|      </div>
  #|      <button class="btn ghost icon close" type="button" aria-label="コメントを閉じる"></button>
  #|    </div>
  #|    <div id="undo"></div>
  #|    <div class="panel-body" id="list"></div>
  #|  </section>
  #|  <section id="view-thread" class="view" hidden aria-labelledby="thread-title">
  #|    <div class="panel-head back-head">
  #|      <button class="btn ghost icon" id="back" type="button" aria-label="一覧に戻る"></button>
  #|      <h2 class="thread-title grow" id="thread-title" tabindex="-1"></h2>
  #|      <button class="btn secondary" id="resolve" type="button"></button>
  #|      <button class="btn ghost icon close" type="button" aria-label="コメントを閉じる"></button>
  #|    </div>
  #|    <div class="panel-body">
  #|      <div id="thread-body"></div>
  #|      <div id="reply-unsent"></div>
  #|      <form class="composer sticky" id="reply-form">
  #|        <div id="reply-error"></div>
  #|        <label for="reply-text">続けて書く</label>
  #|        <textarea id="reply-text" rows="3" aria-keyshortcuts="Meta+Enter Control+Enter"></textarea>
  #|        <div class="actions"><button class="btn primary" type="submit" id="reply-send">送る</button></div>
  #|      </form>
  #|    </div>
  #|  </section>
  #|  <section id="view-new" class="view" hidden aria-labelledby="new-title">
  #|    <div class="panel-head">
  #|      <h2 class="thread-title grow" id="new-title" tabindex="-1"></h2>
  #|      <button class="btn ghost icon close" type="button" aria-label="コメントを閉じる"></button>
  #|    </div>
  #|    <form class="composer" id="new-form">
  #|      <div id="new-error"></div>
  #|      <label for="new-text">Claude に頼むこと</label>
  #|      <textarea id="new-text" rows="4" aria-keyshortcuts="Meta+Enter Control+Enter"></textarea>
  #|      <div class="actions">
  #|        <button class="btn secondary" type="button" id="new-cancel">やめる</button>
  #|        <button class="btn primary" type="submit" id="new-send">送る</button>
  #|      </div>
  #|    </form>
  #|  </section>
  #|</aside>
  #|<div class="sr-only" aria-live="polite" id="live-polite"></div>
  #|<div class="sr-only" aria-live="assertive" id="live-assertive"></div>
  #|<script src="/app.js"></script>
  #|</body>
  #|</html>

///|
/// 画面の HTML。
let index_html : String = INDEX_HEAD + "\n" + theme_css + "\n" + INDEX_TAIL
