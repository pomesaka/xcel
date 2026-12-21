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
  #|  /* xcel が luma のテーマから変える token。theme/ は ui-design の写しで写し直すと上書きされるので、ここで上書きする。
  #|   * secondary: luma の値は card と 1.10:1（暗）、1.20:1（明）で、パネルの secondary のボタンが面に沈む。
  #|   * card と 1.53:1、文字と 6.44:1（暗）、card と 1.43:1、文字と 9.30:1（明）にした。FIXME: ui-design の luma に返す */
  #|  [data-theme="luma-light"] { --secondary: #c2d8c5; }
  #|  [data-theme="luma-dark"] { --secondary: #38594c; }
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
  #|  #tabs-wrap { display: flex; align-items: stretch; min-width: 0; flex: 1 1 0; }
  #|  #tabs { display: flex; align-items: stretch; gap: var(--space-1); overflow-x: auto; min-width: 0; flex: 0 1 auto; height: var(--control-hit-size); }
  #|  #sheet-add { height: var(--control-hit-size); padding: 0; }
  #|  #sheet-add .ico { font-size: var(--icon-size-action); }
  #|  .tab-rename { box-sizing: border-box; width: 12ch; height: var(--space-8); align-self: center; padding: 0 var(--space-2); border: 0;
  #|    border-radius: var(--radius-field); background: var(--header-foreground); color: var(--header); font: inherit; }
  #|  .tab-rename:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: 1px; }
  #|  #tab-menu { position: fixed; top: 0; left: 0; right: auto; min-width: 10rem; }
  #|  .menu-sep { height: 1px; margin: var(--space-1) 0; border: 0; background: var(--border); }
  #|  .fmt-item.danger { color: var(--destructive); }
  #|  .fmt-item.danger:hover, .fmt-item.danger:focus-visible { background: var(--destructive-subtle); color: var(--destructive-subtle-foreground); }
  #|  #line-menu { position: fixed; top: 0; left: 0; right: auto; min-width: 12rem; }
  #|  #size-dialog { box-sizing: border-box; width: min(20rem, calc(100vw - 2 * var(--space-4))); padding: var(--space-6); border: 1px solid var(--border);
  #|    border-radius: var(--radius-card); background: var(--popover); color: var(--popover-foreground); box-shadow: var(--shadow-md); }
  #|  #size-dialog h2 { margin: 0 0 var(--space-4); font: var(--weight-heading) var(--text-action)/var(--text-action-line-height) var(--font-control); }
  #|  #size-dialog label { display: flex; flex-direction: column; gap: var(--space-1); margin-bottom: var(--space-6); }
  #|  #size-dialog input { height: var(--space-8); box-sizing: border-box; padding: 0 var(--space-2); border: 1px solid var(--input);
  #|    border-radius: var(--radius-field); background: var(--card); color: var(--card-foreground); font: inherit; }
  #|  #size-dialog .actions { display: flex; justify-content: flex-end; gap: var(--space-2); }
  #|  #sheet-dialog, #rule-dialog { box-sizing: border-box; width: min(28rem, calc(100vw - 2 * var(--space-4))); padding: var(--space-6); border: 1px solid var(--border);
  #|    border-radius: var(--radius-dialog); background: var(--popover); color: var(--popover-foreground); box-shadow: var(--shadow-lg); }
  #|  #sheet-dialog::backdrop, #rule-dialog::backdrop { background: rgb(0 0 0 / 0.32); }
  #|  #sheet-dialog h2, #rule-dialog h2 { margin: 0 0 var(--space-2); font: var(--weight-heading) var(--text-action)/var(--text-action-line-height) var(--font-control); }
  #|  #sheet-dialog p, #rule-dialog p { margin: 0 0 var(--space-6); }
  #|  #rule-dialog p { white-space: pre-line; overflow-wrap: anywhere; }
  #|  #sheet-dialog .actions, #rule-dialog .actions { display: flex; justify-content: flex-end; gap: var(--space-2); }
  #|  .btn.destructive { background: var(--destructive); color: var(--destructive-foreground); }
  #|  .btn.destructive:hover { background: var(--destructive-hover); }
  #|  .btn:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: 2px; }
  #|  #tabs button, .band-btn { all: unset; box-sizing: border-box; display: inline-flex; align-items: center; justify-content: center; gap: var(--space-2);
  #|    padding: 0 var(--space-3); white-space: nowrap; min-width: var(--control-hit-size); cursor: pointer; flex: none;
  #|    color: var(--header-muted-foreground); font-weight: var(--weight-control); }
  #|  #tabs button:hover, .band-btn:hover { color: var(--header-foreground); }
  #|  #tabs button[aria-selected="true"], .band-btn[aria-expanded="true"] { background: var(--header-accent); color: var(--header-accent-foreground); }
  #|  /* タブのドラッグ（web/dom_sheets.mbt）。落とす所の縦の線は帯の上に重ねる。ドラッグの間はタブの文字を選ばない */
  #|  #tabs { user-select: none; }
  #|  #tabs.dragging, #tabs.dragging button { cursor: grabbing; }
  #|  #tabs button[data-dragging] { opacity: var(--disabled-opacity); }
  #|  #tab-drop { position: fixed; z-index: 6; width: 2px; background: var(--ring); pointer-events: none; }
  #|  #tab-drop[hidden] { display: none; }
  #|  #tabs button:focus-visible, .band-btn:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: calc(var(--focus-outline-width) * -1); }
  #|  /* 状態と断りの文は帯の流れに入れず、帯の下の右に重ねる。長い文で帯が伸びて格子がずれないように。
  #|  右のパネルが開いていれば、その左に置く（重なるとパネルの見出しのボタンを覆う）。帯の外に置き、帯（3）と、狭い幅で下から出る
  #|  パネル（4）より上に描く。帯の中に置くと、帯の z-index の中に閉じ込められ、狭い幅のパネルに隠れる */
  #|  #status { position: absolute; top: calc(var(--band-h) + var(--space-1)); right: calc(var(--panel-open) + var(--space-3)); z-index: 5; box-sizing: border-box;
  #|    max-width: min(40rem, calc(100% - var(--panel-open) - 2 * var(--space-3))); margin: 0; padding: var(--space-2) var(--space-3);
  #|    border: 1px solid var(--border); border-radius: var(--radius-card); background: var(--popover); color: var(--popover-foreground);
  #|    box-shadow: var(--shadow-md); display: flex; align-items: flex-start; gap: var(--space-1); padding-right: 0; }
  #|  #status[hidden] { display: none; }
  #|  /* 文は縮めて折り返す。長いパスで縮まないと、閉じるボタンを吹き出しと画面の外へ押し出す */
  #|  #status-text { flex: 1 1 auto; min-width: 0; margin: 0; padding-top: var(--space-1); overflow-wrap: anywhere; }
  #|  /* 断りは次の操作まで残るので、人が閉じられるようにする。色は帯でなく吹き出しの対 */
  #|  #status-close { all: unset; box-sizing: border-box; display: inline-flex; align-items: center; justify-content: center; flex: none;
  #|    width: var(--control-hit-size); height: var(--control-hit-size); margin: calc(var(--space-2) * -1) 0; cursor: pointer; color: var(--muted-foreground); }
  #|  #status-close:hover { color: var(--popover-foreground); }
  #|  #status-close:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: calc(var(--focus-outline-width) * -1); }
  #|  #status-close .ico { font-size: var(--icon-size-action); }
  #|  /* 狭い幅では文が折り返して高くなり、帯の下に置くと格子の上の行（選んだセルのことが多い）を覆うので、画面の下に置く。
  #|  下から出るパネルを開いている間は、パネルの上端の上に置く（パネルの下の行を覆わない） */
  #|  @media (max-width: 639px) {
  #|    #status { position: fixed; top: auto; bottom: var(--space-3); left: var(--space-3); right: var(--space-3); max-width: none; z-index: 5; }
  #|    body.comments-open #status, body.agent-open #status { bottom: calc(var(--sheet-h) + var(--space-3)); }
  #|  }
  #|  /* ほかの書き手（CLI、ほかの画面）が見えていない所を変えた知らせ（flash_ui.mbt）。帯の流れに入れず、格子の下の左に浮かせる
  #|  （帯に入れると、出るたびに帯が伸びて格子がずれる。格子の上に置くと、選んだセルの多い上の行と見出しを覆う）。
  #|  人が移るか閉じるまで残す。出来事の文と、移るか一覧を開くボタン、閉じるボタンを分ける。色は吹き出しの対（popover） */
  #|  #notice { position: absolute; bottom: var(--space-3); left: var(--space-3); z-index: 5; box-sizing: border-box;
  #|    max-width: min(36rem, calc(100% - var(--panel-open) - 2 * var(--space-3))); padding: 0 0 0 var(--space-3);
  #|    border: 1px solid var(--border); border-radius: var(--radius-card); background: var(--popover); color: var(--popover-foreground);
  #|    box-shadow: var(--shadow-md); display: flex; align-items: center; gap: var(--space-1); min-width: 0; }
  #|  #notice[hidden] { display: none; }
  #|  #notice-text { flex: 1 1 auto; min-width: 8ch; padding: var(--space-2) var(--space-1) var(--space-2) 0; white-space: normal; overflow-wrap: anywhere; }
  #|  #notice .band-btn { color: var(--muted-foreground); }
  #|  #notice .band-btn:hover { color: var(--popover-foreground); }
  #|  #notice #notice-go { height: var(--control-hit-size); color: var(--popover-foreground); text-decoration: underline; text-underline-offset: 3px; }
  #|  #notice-go[hidden] { display: none; }
  #|  #notice-close { height: var(--control-hit-size); padding: 0; }
  #|  #notice-close .ico { font-size: var(--icon-size-action); }
  #|  #comments-toggle, #agent-toggle, #save { height: var(--control-hit-size); }
  #|  /* 保存とコメントを帯の右に寄せる */
  #|  #save { margin-left: auto; }
  #|  #save .ico { font-size: var(--icon-size-action); }
  #|  /* 保存していない変更がある間は、文字を強め、icon の右上に印を付ける（色だけに任せない） */
  #|  #save.unsaved { color: var(--header-foreground); }
  #|  #save { position: relative; }
  #|  #save.unsaved::after { content: ""; position: absolute; top: calc(50% - var(--space-3)); left: calc(var(--space-3) + var(--icon-size-action) - var(--space-1));
  #|    width: var(--space-2); height: var(--space-2); border-radius: 50%; background: var(--header-accent-foreground); }
  #|  #save[aria-disabled="true"] { cursor: default; }
  #|  #save[aria-disabled="true"]:hover { color: var(--header-muted-foreground); }
  #|  #comments-toggle .ico, #agent-toggle .ico { font-size: var(--icon-size-action); }
  #|  .count { display: inline-flex; align-items: center; gap: var(--space-1); padding: 0 var(--space-2); border-radius: var(--radius-full);
  #|    font-variant-numeric: tabular-nums; line-height: var(--text-caption-line-height); }
  #|  .count[hidden] { display: none; }
  #|  .count-reply, .count-agent { background: var(--header-foreground); color: var(--header); }
  #|  .count-unsent { background: var(--warning); color: var(--warning-foreground); }
  #|  .count .ico { width: 0.875em; height: 0.875em; }
  #|  /* 数式バー。帯の 2 行目に置き、帯の高さ（--band-h）に入れる */
  #|  /* 狭い幅と文字の拡大では、数式バーをコメントの入口の下へ折り返す（入力欄の幅が 0 まで縮んで見えなくならないように） */
  #|  #bar { flex: 1 0 100%; min-width: 0; display: flex; flex-wrap: wrap; row-gap: var(--space-1); align-items: center; gap: var(--space-2); padding: 0 0 var(--space-2); }
  #|  #addr { min-width: 4.5rem; font-variant-numeric: tabular-nums; color: var(--header-muted-foreground); font-weight: var(--weight-control); }
  #|  /* 選んだセルのコメントを開く。コメントの無いセルでは、選んだ範囲に書く枠を開く（格子のセルを覆わないよう、書く入口を
  #|   * 範囲の角でなくここに置く）。高さは数式バーに合わせ、帯の 2 行目を高くしない */
  #|  #cell-comment { all: unset; box-sizing: border-box; display: inline-flex; align-items: center; gap: var(--space-1); height: var(--fmt-h);
  #|    padding: 0 var(--space-2); border-radius: var(--radius-field); cursor: pointer; white-space: nowrap;
  #|    background: var(--header-accent); color: var(--header-accent-foreground); font-weight: var(--weight-control); }
  #|  #cell-comment[hidden] { display: none; }
  #|  /* 選んだ範囲に閉じた書きかけがある印 */
  #|  #cell-comment .dot { width: 0.5rem; height: 0.5rem; border-radius: 50%; background: var(--header-accent-foreground); }
  #|  #cell-comment:hover { background: color-mix(in srgb, var(--header-foreground) 22%, var(--header)); }
  #|  #cell-comment:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: 1px; }
  #|  #input-wrap { flex: 1 1 8rem; min-width: 0; min-height: var(--fmt-h); position: relative; display: flex; }
  #|  /* 打っている間にほかの書き手が同じセルを書いた札（clash_ui.mbt）。#google-src と同じく数式バーの右の端に重ね、帯の高さと
  #|  数式バーの幅を変えない。長い文は切って、全部は title で見せる */
  #|  #clash { position: absolute; right: 3px; top: 3px; bottom: 3px; max-width: 70%; box-sizing: border-box;
  #|    padding: 0 var(--space-2); border-radius: var(--radius-field); background: var(--warning); color: var(--warning-foreground);
  #|    overflow: hidden; text-overflow: ellipsis; white-space: nowrap; line-height: calc(var(--fmt-h) - 6px); }
  #|  #clash[hidden] { display: none; }
  #|  /* セルの中の改行（⌥Enter）を持てるよう textarea にする。ふだんは 1 行の高さで、改行のある中身は打っている間だけ縦に伸ばす（fit_bar） */
  #|  #input { flex: 1 1 auto; min-width: 0; height: var(--fmt-h); box-sizing: border-box; padding: 0 var(--space-2); border: 0; border-radius: var(--radius-field);
  #|    background: var(--header-foreground); color: var(--header); font: inherit; line-height: var(--fmt-h); resize: none; overflow: hidden; white-space: pre; }
  #|  /* 伸ばした数式バーは、帯の高さを変えずに格子の上へ重ねる（帯が伸びると格子が下へずれ、押そうとしたセルが動く） */
  #|  #input.multi { position: absolute; top: 0; left: 0; right: 0; z-index: 4; height: auto; line-height: 1.5; padding: var(--space-1) var(--space-2);
  #|    overflow-y: auto; box-shadow: var(--shadow-md); }
  #|  #input:focus-visible { outline-offset: 1px; }
  #|  /* 数式バーは focus していない間 1 行だけ見せるので、続く行があれば右の端に広げるボタン（Excel の数式バーの展開と同じ形）を置く。
  #|  押すと数式バーに focus を移し、全部の行に伸ばす。文字がボタンの下に入らないよう、その分だけ右を空ける */
  #|  #bar-more { all: unset; box-sizing: border-box; position: absolute; right: 0; top: 0; height: var(--fmt-h); width: var(--fmt-h);
  #|    display: inline-flex; align-items: center; justify-content: center; border-radius: var(--radius-field); color: var(--header); cursor: pointer; }
  #|  #bar-more[hidden] { display: none; }
  #|  #bar-more .ico { font-size: var(--icon-size-action); }
  #|  #bar-more:hover { background: color-mix(in srgb, var(--header) 12%, var(--header-foreground)); }
  #|  #bar-more:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: 1px; }
  #|  #input-wrap:has(#bar-more:not([hidden])) #input { padding-right: var(--fmt-h); }
  #|  #input-wrap:has(#bar-more:not([hidden])) #google-src { right: var(--fmt-h); }
  #|  /* Google の書き出しの包みの式のセルだけ、数式バーの右の端に重ねて元の式を出す。重ねるので、出し入れで数式バーの幅が動かない。
  #|  隠れる包みの末尾（IFERROR の 2 つめの引数）は書き出しの値で、読む要は無い。直している間は隠し、式を全部見せる。
  #|  長い式は切って、全部は title で見せる */
  #|  #google-src { position: absolute; right: 3px; top: 3px; bottom: 3px; max-width: 50%; box-sizing: border-box; display: flex; align-items: center;
  #|    padding: 0 var(--space-2); border-radius: var(--radius-field); background: var(--muted); color: var(--muted-foreground);
  #|    overflow: hidden; text-overflow: ellipsis; white-space: nowrap; pointer-events: none; }
  #|  #google-src[hidden], #input:focus ~ #google-src, body:has(#editor.editing) #google-src { display: none; }
  #|  #bar { order: 2; }
  #|  @media (max-width: 639px) {
  #|    #file { flex: 1 1 0; max-width: none; }
  #|    #save, #comments-toggle, #agent-toggle { order: 1; }
  #|    #save .label { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
  #|    #comments-toggle .label, #agent-toggle .label { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
  #|    #tabs-wrap { order: 2; flex: 1 0 100%; }
  #|    /* 狭い幅では知らせを画面の下の幅いっぱいに浮かせ、下から出るパネルを開いている間はパネルの上端の上に置く（断りと同じ） */
  #|    #notice { position: fixed; right: var(--space-3); max-width: none; }
  #|    body.comments-open #notice, body.agent-open #notice { bottom: calc(var(--sheet-h) + var(--space-3)); }
  #|    /* 断りも同じ所に出るので、断りを出している間は知らせを隠す（閉じたことにはならず、断りを閉じると戻る） */
  #|    body:has(#status:not([hidden])) #notice { display: none; }
  #|    #bar { order: 3; }
  #|  }
  #|  /* editor を格子の見える所で切る箱。選んだセルが画面の外にあっても、editor が document を広げない（狭い窓で横にスクロールできてしまう）。
  #|  clip は hidden と違い、focus や caret で箱の中身がスクロールしない */
  #|  #editor-clip { position: absolute; top: var(--band-h); left: 0; right: var(--panel-open); bottom: 0; overflow: clip; pointer-events: none; }
  #|  /* セルの上に重ねる入力欄。編集していない間も選んだセルの上に見えない形で置き、打った文字と変換を受ける */
  #|  /* textarea（セルの中の改行を持つ）。行の高さは格子の折り返しの行（wrap_line_h の 14px）と同じにし、改行の数だけ下へ伸ばす */
  #|  #editor { position: absolute; z-index: 2; box-sizing: border-box; margin: 0; padding: 1px 2px; border: 2px solid #1f7a4d;
  #|    font: 11px ui-sans-serif, system-ui, "Hiragino Sans", sans-serif; line-height: 14px; resize: none; overflow: hidden; white-space: pre;
  #|    background: #fff; color: #000; outline: none;
  #|    opacity: 0; pointer-events: none; }
  #|  #editor.editing { opacity: 1; pointer-events: auto; }
  #|  /* 式の参照の色（refs_ui.mbt）。input の文字は透かし、同じ位置に重ねた写しが色の付いた文字を描く */
  #|  .ref-colored { color: transparent !important; }
  #|  /* 関数の名前の候補と引数のヒント（suggest_ui.mbt）。打っている欄の下に浮かべる */
  #|  #fn-suggest { position: fixed; z-index: 6; display: flex; flex-direction: column; gap: var(--space-1); min-width: 12rem; max-width: 32rem; }
  #|  #fn-suggest[hidden], #fn-suggest [hidden] { display: none; }
  #|  .fn-list, .fn-hint { box-sizing: border-box; padding: var(--space-1); border: 1px solid var(--border); border-radius: var(--radius-card);
  #|    background: var(--popover); color: var(--popover-foreground); box-shadow: var(--shadow-md);
  #|    font: var(--weight-control) var(--text-caption)/var(--text-caption-line-height) var(--font-control); }
  #|  .fn-item { padding: 2px var(--space-2); border-radius: var(--radius-field); cursor: default; white-space: nowrap; }
  #|  .fn-item:hover { background: var(--accent); color: var(--accent-foreground); }
  #|  .fn-item[aria-selected="true"] { background: var(--primary); color: var(--primary-foreground); }
  #|  .fn-hint { padding: var(--space-1) var(--space-2); overflow-wrap: anywhere; }
  #|  .fn-hint b { font-weight: 700; }
  #|  .ref-mirror { position: absolute; box-sizing: border-box; margin: 0; overflow: hidden; white-space: pre; pointer-events: none;
  #|    background: transparent; border-color: transparent; }
  #|  /* 入力規則の選択肢。▼ は選んだセルの右に接して置く（Excel と同じ位置）。格子と editor と同じく、
  #|     テーマに依らない白地の上に描くので、色は token でなく固定の灰にする。z-index は editor と同じで、後に置くコメントのパネルの下 */
  #|  #dd-btn { all: unset; position: absolute; z-index: 2; box-sizing: border-box; display: flex; align-items: center; justify-content: center;
  #|    border: 1px solid #b7b7b7; background: #f3f3f3; color: #333; cursor: pointer; }
  #|  #dd-btn:hover { background: #e6e6e6; }
  #|  #dd-btn:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: 1px; }
  #|  #dd-btn[hidden] { display: none; }
  #|  #dd-btn svg { width: 10px; height: 10px; }
  #|  #dd-list { position: fixed; z-index: 6; box-sizing: border-box; min-width: 8rem; max-width: min(24rem, calc(100vw - 8px)); max-height: min(16rem, 60vh);
  #|    overflow-y: auto; padding: var(--space-1); border: 1px solid var(--border); border-radius: var(--radius-card);
  #|    background: var(--popover); color: var(--popover-foreground); box-shadow: var(--shadow-md); }
  #|  #dd-list[hidden] { display: none; }
  #|  /* 一覧の行は格子の既定の行（20px。格子は px で描くので、文字の大きさの設定で変わる rem でなく px で書く）に揃える。指で押す画面だけ押せる大きさにする */
  #|  .dd-item { box-sizing: border-box; display: flex; align-items: center; min-height: 20px; padding: 0 var(--space-2);
  #|    border-radius: var(--radius-field); cursor: pointer; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  #|  .dd-item:hover, .dd-item:focus { background: var(--accent); color: var(--accent-foreground); outline: none; }
  #|  .dd-item[aria-selected="true"] { font-weight: var(--weight-heading); }
  #|  @media (pointer: coarse) { .dd-item { min-height: var(--control-hit-size); } }
  #|  .dd-empty { padding: var(--space-2); color: var(--muted-foreground); }
  #|  /* 格子は Excel に似せた白地のまま（明暗で変えない）。パネルを開くと、その幅だけ狭くなる。
  #|     --panel-w は web/panel_width.mbt が px で入れる（人が境目で選んだ幅か、窓の幅から決まる既定の幅）。ここの値は js が動く前だけ使う */
  #|  :root { --panel-w: min(24rem, 45vw); --panel-open: 0px; }
  #|  body.comments-open, body.agent-open { --panel-open: var(--panel-w); }
  #|  #scroller { position: absolute; top: var(--band-h); left: 0; right: var(--panel-open); bottom: 0; overflow: auto; background: #fff; }
  #|  /* canvas は見える大きさだけ。スクロールは下の scroller が受け、canvas は描き直すだけ */
  #|  #grid { position: absolute; top: var(--band-h); left: 0; pointer-events: none; }
  #|
  #|  /* コメントのパネル。格子の右に重ねずに並べる。狭い幅では下から出るシート */
  #|  #comments, #agent-changes { position: absolute; top: var(--band-h); right: 0; bottom: 0; width: var(--panel-w); z-index: 2;
  #|    display: flex; flex-direction: column; box-sizing: border-box;
  #|    background: var(--card); color: var(--card-foreground); border-left: 1px solid var(--border); }
  #|  #comments[hidden], #agent-changes[hidden] { display: none; }
  #|  /* パネルの左の境目（web/dom_panel_width.mbt）。パネルを開いている間だけ出す。つかむ所はパネルの左の端の内側に置き、
  #|     格子の縦のスクロールバーと右端の列を覆わない。指で押す画面でも広げない（見出しの戻るボタンの左の余白は --space-1 しかない）。
  #|     FIXME: 指では 8px はつかみにくい。キーでは変えられる */
  #|  #panel-sep { display: none; position: absolute; top: var(--band-h); bottom: 0; right: calc(var(--panel-open) - var(--space-2)); width: var(--space-2);
  #|    z-index: 3; cursor: col-resize; touch-action: none; }
  #|  body.comments-open #panel-sep, body.agent-open #panel-sep { display: block; }
  #|  #panel-sep::after { content: ""; position: absolute; top: 0; bottom: 0; left: 0; width: 2px; background: transparent; }
  #|  #panel-sep:hover::after, body.panel-resizing #panel-sep::after { background: var(--ring); }
  #|  #panel-sep:focus-visible { outline: none; }
  #|  #panel-sep:focus-visible::after { width: var(--focus-outline-width); background: var(--ring); }
  #|  body.panel-resizing { cursor: col-resize; user-select: none; }
  #|  /* エージェントの変更の一覧（agent_ui.mbt）。行は区切り線で分け、押すとそのセルへ移る */
  #|  #agent-title { margin: 0; flex: 1; font: var(--weight-heading) var(--text-action)/var(--text-action-line-height) var(--font-control); }
  #|  #agent-title:focus { outline: none; }
  #|  #agent-list { flex: 1; min-height: 0; overflow-y: auto; }
  #|  .agent-rows { list-style: none; margin: 0; padding: 0; }
  #|  .agent-rows li + li { border-top: 1px solid var(--border); }
  #|  .agent-row { all: unset; box-sizing: border-box; display: flex; flex-direction: column; gap: var(--space-1); width: 100%;
  #|    padding: var(--space-3) var(--space-4); cursor: pointer; }
  #|  .agent-row:hover { background: var(--accent); color: var(--accent-foreground); }
  #|  .agent-row:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: calc(var(--focus-outline-width) * -1); }
  #|  .agent-place { font-weight: var(--weight-control); font-variant-numeric: tabular-nums; }
  #|  .agent-what { overflow-wrap: anywhere; }
  #|  .agent-head { display: flex; align-items: flex-start; }
  #|  .agent-head .agent-row { flex: 1; min-width: 0; align-self: stretch; }
  #|  /* 開くと元に戻すのボタンは、行の 1 行目（場所の行）の高さの中に揃える。行の上の余白に、ボタンと 1 行の高さの差の半分を足す
  #|  （ボタンは場所の行と同じ字の大きさと行の高さなので、1lh が場所の行の高さ） */
  #|  .agent-expand, .agent-revert { margin: calc(var(--space-3) + (1lh - var(--space-8)) / 2) var(--space-2) 0 0; }
  #|  @media (pointer: coarse) { .agent-expand, .agent-revert { margin-top: calc(var(--space-3) + (1lh - var(--control-hit-size)) / 2); } }
  #|  .agent-expand[aria-expanded="true"] .ico { transform: rotate(180deg); }
  #|  .agent-revert { white-space: nowrap; }
  #|  .agent-cells { list-style: none; margin: 0; padding: 0 0 var(--space-2); }
  #|  .agent-cell { all: unset; box-sizing: border-box; display: flex; gap: var(--space-3); width: 100%; cursor: pointer;
  #|    padding: var(--space-1) var(--space-4) var(--space-1) var(--space-6); font-variant-numeric: tabular-nums; }
  #|  .agent-cell:hover { background: var(--accent); color: var(--accent-foreground); }
  #|  .agent-cell:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: calc(var(--focus-outline-width) * -1); }
  #|  .agent-cell .agent-place { flex: none; min-width: 5ch; }
  #|  .agent-more { display: block; padding: var(--space-1) var(--space-4) var(--space-1) var(--space-6); color: var(--muted-foreground); }
  #|  #agent-seen[hidden] { display: none; }
  #|  .agent-empty, .agent-error { margin: 0; padding: var(--space-4); }
  #|  .agent-empty { color: var(--muted-foreground); }
  #|  .agent-error { color: var(--destructive); }
  #|  /* 狭い幅で下から出るパネルの高さ。断りの吹き出しも、開いている間はこの上に置く */
  #|  :root { --sheet-h: min(85dvh, max(60dvh, 26rem)); }
  #|  @media (max-width: 639px) {
  #|    body.comments-open, body.agent-open { --panel-open: 0px; }
  #|    body.comments-open #panel-sep, body.agent-open #panel-sep { display: none; }
  #|    #comments, #agent-changes { position: fixed; top: auto; left: 0; right: 0; bottom: 0; width: auto; height: var(--sheet-h); z-index: 4; border-left: 0;
  #|      border-top: 1px solid var(--border); border-radius: var(--radius-drawer) var(--radius-drawer) 0 0; box-shadow: var(--shadow-lg); }
  #|  }
  #|  .view { display: flex; flex-direction: column; min-height: 0; flex: 1; }
  #|  .view[hidden] { display: none; }
  #|  .panel-head { display: flex; flex-wrap: wrap; align-items: center; gap: var(--space-2); padding: var(--space-1) var(--space-1) var(--space-1) var(--space-4);
  #|    border-bottom: 1px solid var(--border); min-height: var(--control-hit-size); }
  #|  .panel-head.back-head { padding-left: var(--space-1); }
  #|  #view-list .panel-head { align-items: flex-start; }
  #|  #list-title { flex: 1; margin: 0; padding: var(--space-1) 0; font: var(--weight-heading) var(--text-section)/var(--text-section-line-height) var(--font-heading); }
  #|  #list-title[hidden], #view-list .filters[hidden] { display: none; }
  #|  /* セルの横に浮く書く枠（dom_comments.mbt の place_compose が置く）。背景の格子は押せるままの panel で、modal にしない。
  #|   * 下から出るパネル（4）より上に置く */
  #|  #compose { position: fixed; z-index: 5; box-sizing: border-box; width: min(20rem, calc(100vw - 2 * var(--space-2))); border: 1px solid var(--border); border-radius: var(--radius-card);
  #|    padding: var(--space-2) var(--space-3) var(--space-3); background: var(--popover); color: var(--popover-foreground); box-shadow: var(--shadow-md); }
  #|  #compose .compose-head { display: flex; align-items: center; gap: var(--space-2); }
  #|  #compose .compose-head label { flex: 1; min-width: 0; }
  #|  #compose textarea { min-height: 4.5rem; background: var(--background); color: var(--foreground); }
  #|  /* 置き場の断りは、欄に文を書き始めたら（送る前に）出す */
  #|  #compose:not(.has-text) .store { display: none; }
  #|  #new-error:empty { display: none; }
  #|  #compose label .range { font-variant-numeric: tabular-nums; }
  #|  #compose label .sheetname { margin-left: var(--space-1); color: var(--reading-secondary); font-weight: var(--weight-body); }
  #|  /* 選んだ範囲の角の、書く枠を開くボタン。格子の上に置くので、コメントのパネルより下 */
  #|  .store { margin: 0; color: var(--reading-secondary); font: var(--weight-body) var(--text-caption)/var(--text-caption-line-height) var(--font-control); overflow-wrap: anywhere; }
  #|  .store:empty { display: none; }
  #|  #note-card { position: fixed; z-index: 1; /* 読むだけの札なので、検索の面、コメントのパネル、打っている欄より下 */ box-sizing: border-box; width: min(18rem, calc(100vw - 2 * var(--space-2))); max-height: 40vh; overflow: auto;
  #|    padding: var(--space-2) var(--space-3); background: var(--popover); color: var(--popover-foreground); border: 1px solid var(--border); border-radius: var(--radius-card);
  #|    box-shadow: var(--shadow-md); font: var(--weight-body) var(--text-body)/var(--text-body-line-height) var(--font-body); pointer-events: none; }
  #|  #note-card p { margin: 0; }
  #|  /* リンクのセルの下の札。読むだけで押せない（下のセルを押せる）。メモの札より下 */
  #|  #link-card { position: fixed; z-index: 0; box-sizing: border-box; max-width: min(24rem, calc(100vw - 2 * var(--space-2))); padding: var(--space-1) var(--space-2);
  #|    background: var(--popover); color: var(--popover-foreground); border: 1px solid var(--border); border-radius: var(--radius-card); box-shadow: var(--shadow-md); pointer-events: none;
  #|    font: var(--weight-body) var(--text-caption)/var(--text-caption-line-height) var(--font-control); }
  #|  #link-card p { margin: 0; }
  #|  #link-card .link-to { overflow-wrap: anywhere; }
  #|  #link-card .link-hint { color: var(--reading-secondary); }
  #|  #note-card .note-kind, #note-card .note-foot { color: var(--reading-secondary); font: var(--weight-body) var(--text-caption)/var(--text-caption-line-height) var(--font-control); }
  #|  #note-card .note-entry { margin-top: var(--space-1); }
  #|  #note-card .note-entry.reply { padding-left: var(--space-3); border-left: 2px solid var(--border); }
  #|  #note-card .note-who { font-weight: var(--weight-control); }
  #|  #note-card .note-text { white-space: pre-wrap; overflow-wrap: anywhere; }
  #|  #note-card .note-foot { margin-top: var(--space-2); }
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
  #|  .empty h3 { margin: 0; font: 600 var(--text-body)/var(--text-body-line-height) var(--font-body); }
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
  #|  .text .ref { font: inherit; font-variant-numeric: tabular-nums; color: inherit; background: none; border: 0; padding: 0; cursor: pointer;
  #|    text-decoration: underline; text-underline-offset: 3px; border-radius: var(--radius-field); }
  #|  .text .ref:hover { text-decoration-thickness: 2px; }
  #|  /* 文の行の高さを変えずに、押せる大きさを control-hit-size まで広げる（下線の番地は文字の大きさしかない） */
  #|  .text .ref { position: relative; }
  #|  .text .ref::after { content: ""; position: absolute; left: 50%; top: 50%; width: max(100%, var(--control-hit-size)); height: var(--control-hit-size); transform: translate(-50%, -50%); }
  #|  /* Claude が返事の前に変えた範囲。押すとそこへ移る */
  #|  .changed { display: flex; flex-wrap: wrap; align-items: center; gap: var(--space-1) var(--space-2); }
  #|  .changed-label { color: var(--reading-secondary); font: var(--weight-body) var(--text-caption)/var(--text-caption-line-height) var(--font-control); }
  #|  .changed ul { display: contents; list-style: none; }
  #|  .changed-ref { font-variant-numeric: tabular-nums; }
  #|  .btn[aria-disabled="true"] { opacity: var(--disabled-opacity); cursor: default; }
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
  #|  /* 書式の帯。数式バー（#bar）の右端に置き、帯の高さを増やさない。数式バーの入力欄（明るい面）より弱く見せるため、
  #|   * 面を持たない ghost のボタンを header-muted-foreground で描き、効いている書式だけ header-accent の面にする。
  #|   * ボタンの高さは数式バーの入力欄と同じ 1.75rem（space-8 − space-1）。押す大きさは control-hit-size より小さいが、
  #|   * 帯を 2 行に収めて格子の縦を奪わないためで、指で触る端末（pointer: coarse）では control-hit-size に戻す。 */
  #|  :root { --fmt-h: calc(var(--space-8) - var(--space-1)); }
  #|  .fmt { display: flex; align-items: center; flex: none; }
  #|  .fmt-tools { display: flex; flex-wrap: wrap; align-items: center; gap: var(--space-1); }
  #|  .fmt .fmt-toggle { display: none; }
  #|
  #|  .fmt-btn { all: unset; box-sizing: border-box; position: relative; display: inline-flex; align-items: center; justify-content: center; gap: var(--space-1);
  #|    height: var(--fmt-h); min-width: var(--fmt-h); padding: 0 var(--space-1); border-radius: var(--radius-field); cursor: pointer; white-space: nowrap;
  #|    color: var(--header-muted-foreground); font-weight: var(--weight-control); }
  #|  .fmt-btn .ico { font-size: var(--icon-size-action); }
  #|  .fmt-btn.fmt-text { padding: 0 var(--space-1) 0 var(--space-2); }
  #|  .fmt-btn.fmt-text .ico { font-size: var(--text-action); }
  #|  .fmt-btn:hover { color: var(--header-foreground); }
  #|  .fmt-btn[aria-pressed="true"], .fmt-btn[aria-expanded="true"] { background: var(--header-accent); color: var(--header-accent-foreground); }
  #|  .fmt-btn:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: 1px; }
  #|  .fmt-btn[aria-disabled="true"] { opacity: var(--disabled-opacity); cursor: default; }
  #|  .fmt-btn[aria-disabled="true"]:hover { color: var(--header-muted-foreground); }
  #|  .fmt-tools[aria-busy="true"] .fmt-btn { cursor: progress; }
  #|  @media (pointer: coarse) { .fmt-btn { height: var(--control-hit-size); min-width: var(--control-hit-size); } }
  #|
  #|  /* 塗りのボタンは、バケツの下に打つ先のセルの塗りを帯で見せる。塗りなしは帯を出さない */
  #|  .fmt-fill { flex-direction: column; gap: 0; padding-top: var(--space-1); }
  #|  .fmt-fill .ico { font-size: var(--text-action); }
  #|  .fmt-swatch { width: var(--icon-size-action); height: var(--space-1); margin-top: 1px; border-radius: 1px; background: var(--fmt-current, transparent); }
  #|  .fmt-fill[data-fill="none"] .fmt-swatch { visibility: hidden; }
  #|
  #|  .fmt-sep { width: 1px; align-self: stretch; margin: var(--space-1) var(--space-1); background: var(--header-border); }
  #|
  #|  /* メニュー。帯の下に浮く面 */
  #|  .fmt-wrap { position: relative; display: inline-flex; }
  #|  /* 小数の桁の増やすと減らすは対なので、折り返しても離さない */
  #|  .fmt-pair { display: inline-flex; gap: var(--space-1); }
  #|  .fmt-pop { position: absolute; top: calc(100% + var(--space-1)); right: 0; z-index: 5; box-sizing: border-box;
  #|    padding: var(--space-1); border: 1px solid var(--border); border-radius: var(--radius-card);
  #|    background: var(--popover); color: var(--popover-foreground); box-shadow: var(--shadow-md); }
  #|  .fmt-pop.to-start { right: auto; left: 0; }
  #|  .fmt-pop[hidden] { display: none; }
  #|  /* 検索と置換の面。格子の右上に浮かべ、帯の高さ（格子の位置）を変えない。コメントのパネルを開いていればその左に置く */
  #|  #find { position: absolute; top: calc(var(--band-h) + var(--space-2)); right: calc(var(--panel-open) + var(--space-4)); z-index: 3;
  #|    box-sizing: border-box; width: min(30rem, calc(100vw - 2 * var(--space-4))); display: flex; flex-direction: column; gap: var(--space-2);
  #|    padding: var(--space-2); border: 1px solid var(--border); border-radius: var(--radius-card);
  #|    background: var(--popover); color: var(--popover-foreground); box-shadow: var(--shadow-md); }
  #|  /* 選んだセルが面に隠れるときは、格子の下の端へ移す（dodge_find） */
  #|  #find.low { top: auto; bottom: var(--space-4); }
  #|  #find[hidden], #find-replace-row[hidden] { display: none; }
  #|  .find-row { display: flex; align-items: center; gap: var(--space-1); }
  #|  #find-replace-row { padding-left: calc(var(--space-8) + var(--space-1)); gap: var(--space-2); }
  #|  .find-field { flex: 1 1 0; min-width: 0; height: var(--space-8); box-sizing: border-box; padding: 0 var(--space-2);
  #|    border: 1px solid var(--input); border-radius: var(--radius-field); background: var(--card); color: var(--card-foreground); font: inherit; }
  #|  .find-field:focus-visible { outline-offset: 1px; }
  #|  .find-count { flex: none; min-width: 4.5rem; text-align: right; font-variant-numeric: tabular-nums; color: var(--reading-secondary); white-space: nowrap; }
  #|  .find-icon { width: var(--space-8); height: var(--space-8); }
  #|  @media (pointer: coarse) { .find-icon { width: var(--control-hit-size); height: var(--control-hit-size); } }
  #|  #find-mode[aria-expanded="true"] .ico { transform: rotate(90deg); }
  #|  .find-opts { display: flex; flex-wrap: wrap; align-items: center; gap: var(--space-2); padding-left: calc(var(--space-8) + var(--space-1)); }
  #|  .seg button[aria-disabled="true"] { opacity: var(--disabled-opacity); cursor: default; }
  #|  /* オートフィルターの ▼ のメニュー。押した ▼ の下に、画面の座標で置く（open_filter_menu） */
  #|  #filter-menu { position: fixed; z-index: 6; box-sizing: border-box; width: min(18rem, calc(100vw - 2 * var(--space-4)));
  #|    display: flex; flex-direction: column; gap: var(--space-2); padding: var(--space-2); border: 1px solid var(--border); border-radius: var(--radius-card);
  #|    background: var(--popover); color: var(--popover-foreground); box-shadow: var(--shadow-md); }
  #|  #filter-menu[hidden], #filter-values[hidden], #filter-custom[hidden] { display: none; }
  #|  #filter-values, #filter-custom { display: flex; flex-direction: column; gap: var(--space-1); }
  #|  .filter-list { max-height: 16rem; overflow-y: auto; display: flex; flex-direction: column; border: 1px solid var(--border); border-radius: var(--radius-field); padding: var(--space-1); }
  #|  /* 値の一覧の行も、格子の既定の行（20px）に揃える */
  #|  .filter-list label, .filter-all { display: flex; align-items: center; gap: var(--space-2); min-height: 20px; padding: 0 var(--space-1); cursor: pointer; }
  #|  @media (pointer: coarse) { .filter-list label, .filter-all { min-height: var(--control-hit-size); } }
  #|  .filter-list label span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  #|  .filter-blank { color: var(--reading-secondary); }
  #|  .filter-cond { display: flex; gap: var(--space-1); }
  #|  .filter-cond select, .filter-cond input { height: var(--space-8); box-sizing: border-box; border: 1px solid var(--input); border-radius: var(--radius-field);
  #|    background: var(--card); color: var(--card-foreground); font: inherit; min-width: 0; }
  #|  .filter-cond select { flex: none; } .filter-cond input { flex: 1 1 0; padding: 0 var(--space-2); }
  #|  #filter-error { color: var(--destructive); }
  #|  #filter-error:empty { display: none; }
  #|  .filter-foot { display: flex; align-items: center; gap: var(--space-2); }
  #|  .filter-sort { display: flex; flex-direction: column; } .filter-sort .btn { justify-content: flex-start; }
  #|  .filter-foot .grow { flex: 1 1 auto; }
  #|  #find[aria-busy="true"] .find-count { opacity: var(--disabled-opacity); }
  #|  .fmt-item { all: unset; box-sizing: border-box; display: flex; align-items: center; gap: var(--space-2); width: 100%;
  #|    height: var(--space-8); padding: 0 var(--space-2); border-radius: var(--radius-field); cursor: pointer; white-space: nowrap;
  #|    color: var(--control-foreground); font-weight: var(--weight-control); }
  #|  @media (pointer: coarse) { .fmt-item { height: var(--control-hit-size); } }
  #|  .fmt-item:hover, .fmt-item:focus-visible { background: var(--accent); color: var(--accent-foreground); }
  #|  .fmt-item:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: -2px; }
  #|  .fmt-item .ico { font-size: var(--icon-size-action); }
  #|  .fmt-item[aria-disabled="true"] { opacity: var(--disabled-opacity); cursor: default; }
  #|  .fmt-item[aria-disabled="true"]:hover { background: none; color: inherit; }
  #|  .fmt-none[aria-checked="true"] { background: var(--selected); color: var(--selected-foreground); box-shadow: inset 0 0 0 1px var(--selected-border); }
  #|
  #|  .fmt-list { min-width: 12rem; }
  #|  .fmt-list .fmt-item { justify-content: space-between; gap: var(--space-6); }
  #|  /* 絵と名前の項目（罫線）は、名前を絵の隣に置く */
  #|  .fmt-list.fmt-icons .fmt-item { justify-content: flex-start; gap: var(--space-2); }
  #|  .fmt-eg { color: var(--reading-secondary); font-weight: var(--weight-body); font-variant-numeric: tabular-nums; }
  #|
  #|  /* 塗りの見本。色はセルに書く中身の色で、テーマの役割でない（composition.md の「中身が主の画面」） */
  #|  .fmt-swatches { display: grid; grid-template-columns: repeat(4, var(--space-8)); gap: var(--space-1); padding: var(--space-1) 0 0; }
  #|  @media (pointer: coarse) { .fmt-swatches { grid-template-columns: repeat(4, var(--control-hit-size)); } }
  #|  .sw { all: unset; box-sizing: border-box; display: grid; place-items: center; aspect-ratio: 1; border-radius: var(--radius-field); cursor: pointer;
  #|    background: var(--sw); box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--popover-foreground) 22%, transparent); color: #000; }
  #|  .sw.dark { color: #fff; }
  #|  .sw .ico { font-size: var(--icon-size-action); visibility: hidden; stroke-width: 3; }
  #|  .sw[aria-checked="true"] { outline: var(--focus-outline-width) solid var(--selected-border); outline-offset: 1px; }
  #|  .sw[aria-checked="true"] .ico { visibility: visible; }
  #|  .sw:focus-visible { outline: var(--focus-outline-width) solid var(--ring); outline-offset: 1px; }
  #|
  #|  /* 狭い幅。書式は「書式」のボタンで開く 3 行目にし、普段は格子に縦を残す */
  #|  @media (max-width: 639px) {
  #|    .fmt { display: contents; }
  #|    .fmt .fmt-toggle { display: inline-flex; padding: 0 var(--space-1) 0 var(--space-2); }
  #|    .fmt-toggle .ico { font-size: var(--text-action); }
  #|    .fmt-tools { display: none; flex: 1 0 100%; }
  #|    .fmt.open .fmt-tools { display: flex; }
  #|    /* 狭い幅では帯が折り返し、行の頭に区切りだけが残る（透明にしても、その幅だけ行の頭がずれる）。区切りを出さない */
  #|    .fmt-sep { display: none; }
  #|  }
  #|</style>
  #|</head>
  #|<body>
  #|<header id="band"><h1 id="file"></h1><div id="tabs-wrap"><nav id="tabs" role="tablist" aria-label="シート"></nav><button id="sheet-add" class="band-btn" type="button" aria-label="シートを足す" title="シートを足す"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12h14"/><path d="M12 5v14"/></svg></button></div>
  #|<button id="save" class="band-btn" type="button" aria-disabled="true" aria-keyshortcuts="Meta+S Control+S"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M15.2 3a2 2 0 0 1 1.4.6l3.8 3.8a2 2 0 0 1 .6 1.4V19a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z"/><path d="M17 21v-7a1 1 0 0 0-1-1H8a1 1 0 0 0-1 1v7"/><path d="M7 3v4a1 1 0 0 0 1 1h7"/></svg><span class="label">保存</span></button>
  #|<button id="comments-toggle" class="band-btn" type="button" aria-controls="comments" aria-expanded="false" aria-keyshortcuts="Meta+Alt+M Control+Alt+M"></button>
  #|<button id="agent-toggle" class="band-btn" type="button" aria-controls="agent-changes" aria-expanded="false" aria-keyshortcuts="Meta+Alt+A Control+Alt+A" aria-label="エージェントの変更" title="エージェントの変更（⌘⌥A）"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l4 2"/></svg><span class="label">エージェントの変更</span><span class="count count-agent" aria-hidden="true" hidden></span></button>
  #|<div id="bar"><span id="addr" aria-hidden="true"></span><button id="cell-comment" type="button" hidden></button><span id="input-wrap"><textarea id="input" rows="1" wrap="off" aria-label="数式バー" autocomplete="off" spellcheck="false" aria-describedby="google-src"></textarea><button id="bar-more" type="button" aria-label="数式バーを広げる" aria-controls="input" title="数式バーを広げる" hidden><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg></button><span id="google-src" hidden></span><span id="clash" role="status" hidden></span></span>
  #|<div id="fmt" class="fmt">
  #|<button id="fmt-toggle" class="fmt-btn fmt-toggle" type="button" aria-expanded="false" aria-controls="fmt-tools" aria-disabled="true">書式<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg></button>
  #|<div id="fmt-tools" class="fmt-tools" role="toolbar" aria-label="書式">
  #|<button id="fmt-undo" class="fmt-btn" type="button" data-own aria-label="元に戻す" aria-keyshortcuts="Meta+Z Control+Z" title="元に戻す（⌘Z）" tabindex="0" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/></svg></button>
  #|<button id="fmt-redo" class="fmt-btn" type="button" data-own aria-label="やり直す" aria-keyshortcuts="Meta+Shift+Z Control+Shift+Z Control+Y" title="やり直す（⌘⇧Z）" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m15 14 5-5-5-5"/><path d="M20 9H9.5a5.5 5.5 0 0 0 0 11H13"/></svg></button>
  #|<span class="fmt-sep" aria-hidden="true"></span>
  #|<button id="fmt-bold" class="fmt-btn" type="button" aria-pressed="false" aria-label="太字" aria-keyshortcuts="Meta+B Control+B" title="太字（⌘B）" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 12h9a4 4 0 0 1 0 8H7a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1h7a4 4 0 0 1 0 8"/></svg></button>
  #|<span class="fmt-sep" aria-hidden="true"></span>
  #|<div class="fmt-wrap"><button id="fmt-border" class="fmt-btn" type="button" aria-haspopup="menu" aria-expanded="false" aria-controls="fmt-border-menu" aria-label="罫線" title="罫線" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 4h16v16H4z"/><path d="M12 4v16" stroke-dasharray="2 2"/><path d="M4 12h16" stroke-dasharray="2 2"/></svg></button>
  #|<div id="fmt-border-menu" class="fmt-pop fmt-list fmt-icons" role="menu" aria-label="罫線" hidden></div></div>
  #|<div class="fmt-wrap"><button id="fmt-fill" class="fmt-btn fmt-fill" type="button" aria-haspopup="menu" aria-expanded="false" aria-controls="fmt-fill-menu" aria-label="塗りの色" title="塗りの色" tabindex="-1" data-fill="none" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m19 11-8-8-8.6 8.6a2 2 0 0 0 0 2.8l5.2 5.2c.8.8 2 .8 2.8 0L19 11Z"/><path d="m5 2 5 5"/><path d="M2 13h15"/></svg><span class="fmt-swatch" aria-hidden="true"></span></button>
  #|<div id="fmt-fill-menu" class="fmt-pop" role="menu" aria-label="塗りの色" hidden><button class="fmt-item fmt-none" role="menuitemradio" aria-checked="false" data-fill="none" type="button" tabindex="-1"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="4" width="16" height="16" rx="2"/><path d="m4 20 16-16"/></svg>塗りなし</button><div class="fmt-swatches"></div></div></div>
  #|<span class="fmt-sep" aria-hidden="true"></span>
  #|<button class="fmt-btn" type="button" aria-pressed="false" data-align="left" aria-label="左揃え" title="左揃え" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 5H3"/><path d="M15 12H3"/><path d="M17 19H3"/></svg></button>
  #|<button class="fmt-btn" type="button" aria-pressed="false" data-align="center" aria-label="中央揃え" title="中央揃え" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 5H3"/><path d="M17 12H7"/><path d="M19 19H5"/></svg></button>
  #|<button class="fmt-btn" type="button" aria-pressed="false" data-align="right" aria-label="右揃え" title="右揃え" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 5H3"/><path d="M21 12H9"/><path d="M21 19H7"/></svg></button>
  #|<span class="fmt-sep" aria-hidden="true"></span>
  #|<button class="fmt-btn" type="button" aria-pressed="false" data-valign="top" aria-label="上揃え" title="上揃え" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 3h16"/><path d="M12 21V8"/><path d="m8 12 4-4 4 4"/></svg></button>
  #|<button class="fmt-btn" type="button" aria-pressed="false" data-valign="center" aria-label="上下中央揃え" title="上下中央揃え" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 12h16"/><path d="M12 2v6"/><path d="m9 5 3 3 3-3"/><path d="M12 22v-6"/><path d="m9 19 3-3 3 3"/></svg></button>
  #|<button class="fmt-btn" type="button" aria-pressed="false" data-valign="bottom" aria-label="下揃え" title="下揃え" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 21h16"/><path d="M12 3v13"/><path d="m8 12 4 4 4-4"/></svg></button>
  #|<span class="fmt-sep" aria-hidden="true"></span>
  #|<div class="fmt-wrap"><button id="fmt-num" class="fmt-btn fmt-text" type="button" aria-haspopup="menu" aria-expanded="false" aria-controls="fmt-num-menu" aria-label="表示の形式" title="表示の形式" tabindex="-1" aria-disabled="true"><span class="fmt-num-name">形式</span><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg></button>
  #|<div id="fmt-num-menu" class="fmt-pop fmt-list" role="menu" aria-label="表示の形式" hidden></div></div>
  #|<span class="fmt-pair"><button class="fmt-btn fmt-text" type="button" data-decimals="up" aria-label="小数の桁を増やす" title="小数の桁を増やす" tabindex="-1" aria-disabled="true">.0<sup>+</sup></button>
  #|<button class="fmt-btn fmt-text" type="button" data-decimals="down" aria-label="小数の桁を減らす" title="小数の桁を減らす" tabindex="-1" aria-disabled="true">.0<sup>−</sup></button></span>
  #|<span class="fmt-sep" aria-hidden="true"></span>
  #|<button id="fmt-merge" class="fmt-btn fmt-text" type="button" data-merge="merge" data-own title="選んだ範囲を結合" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><rect width="18" height="18" x="3" y="3" rx="2"/><path d="M12 3v6"/><path d="M12 15v6"/><path d="M3 9h18"/><path d="M3 15h18"/></svg>結合</button>
  #|<button id="fmt-unmerge" class="fmt-btn fmt-text" type="button" data-merge="unmerge" data-own title="範囲に掛かる結合を解除" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><rect width="18" height="18" x="3" y="3" rx="2"/><path d="M12 9v6"/><path d="M3 9h18"/><path d="M3 15h18"/></svg>解除</button>
  #|<span class="fmt-sep" aria-hidden="true"></span>
  #|<button id="fmt-filter" class="fmt-btn fmt-text" type="button" data-own aria-pressed="false" aria-keyshortcuts="Meta+Shift+L Control+Shift+L" title="フィルターを付ける（⌘⇧L）" tabindex="-1" aria-disabled="true"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M10 20a1 1 0 0 0 .55.9l2 1A1 1 0 0 0 14 21v-7a2 2 0 0 1 .52-1.34L21.7 4.67A1 1 0 0 0 21 3H3a1 1 0 0 0-.74 1.67l7.22 7.99A2 2 0 0 1 10 14z"/></svg>フィルター</button>
  #|</div></div></div></header><div id="notice" role="group" aria-label="ほかの書き手の変更" hidden><span id="notice-text"></span><button id="notice-go" class="band-btn" type="button"></button><button id="notice-close" class="band-btn" type="button" aria-label="知らせを閉じる"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg></button></div><div id="status" hidden><p id="status-text" role="alert"></p><button id="status-close" type="button" aria-label="断りを閉じる"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg></button></div>
  #|<div id="scroller" data-theme="luma-light" role="tabpanel" tabindex="-1"><div id="spacer"></div></div><canvas id="grid"></canvas>
  #|<div id="note-card" role="note" aria-label="Excel のメモ" hidden></div>
  #|<div id="link-card" role="note" aria-label="セルのリンク" hidden><p class="link-to"></p><p class="link-hint"></p></div>
  #|<form class="composer" id="compose" role="dialog" aria-labelledby="new-label" hidden>
  #|  <div class="compose-head"><label for="new-text" id="new-label"></label><button class="btn ghost icon" id="compose-close" type="button" aria-label="閉じる（書きかけは残る）"></button></div>
  #|  <div id="new-error"></div>
  #|  <textarea id="new-text" rows="3" aria-keyshortcuts="Meta+Enter Control+Enter" aria-describedby="new-store"></textarea>
  #|  <p class="store" id="new-store"></p>
  #|  <div class="actions"><button class="btn primary" type="submit" id="new-send">送る</button></div>
  #|</form>
  #|<div id="editor-clip"><textarea id="editor" rows="1" wrap="off" autocomplete="off" spellcheck="false"></textarea></div>
  #|<div id="find" role="search" aria-label="検索と置換" hidden><div class="find-row"><button id="find-mode" class="btn ghost icon find-icon" type="button" aria-controls="find-replace-row" aria-expanded="false" aria-label="置換を出す" aria-keyshortcuts="Control+H Meta+H" title="置換（Ctrl+H）"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m9 18 6-6-6-6"/></svg></button><input id="find-q" class="find-field" type="search" aria-label="探す文字" placeholder="検索" autocomplete="off" spellcheck="false" aria-keyshortcuts="Meta+F Control+F"><span id="find-count" class="find-count" aria-live="polite"></span><button id="find-prev" class="btn ghost icon find-icon" type="button" aria-label="前を探す" title="前（Shift+Enter）"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m18 15-6-6-6 6"/></svg></button><button id="find-next" class="btn ghost icon find-icon" type="button" aria-label="次を探す" title="次（Enter）"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg></button><button id="find-close" class="btn ghost icon find-icon" type="button" aria-label="閉じる" title="閉じる（Esc）"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg></button></div><div class="find-opts"><div class="seg" id="find-in" role="radiogroup" aria-label="探す対象"><button type="button" role="radio" data-in="values" aria-checked="true">値</button><button type="button" role="radio" data-in="formulas" aria-checked="false">式</button></div><button id="find-case" class="toggle" type="button" aria-pressed="false"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg>大文字と小文字を区別</button><button id="find-whole" class="toggle" type="button" aria-pressed="false"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg>セル全体</button></div><div class="find-row" id="find-replace-row" hidden><input id="find-with" class="find-field" aria-label="置き換える文字" placeholder="置換後の文字" autocomplete="off" spellcheck="false"><button id="find-replace" class="btn secondary" type="button" title="選んだセルを置換して次へ（Enter）">置換</button><button id="find-replace-all" class="btn secondary" type="button">すべて置換</button></div></div>
  #|<button id="dd-btn" type="button" tabindex="-1" aria-label="選択肢を開く" aria-haspopup="listbox" aria-controls="dd-list" aria-expanded="false" aria-keyshortcuts="Alt+ArrowDown" title="選択肢（Alt+↓）" hidden><svg viewBox="0 0 10 10" aria-hidden="true"><path d="M1 3h8L5 8z" fill="currentColor"/></svg></button>
  #|<div id="dd-list" role="listbox" aria-label="選択肢" tabindex="-1" hidden></div>
  #|<div id="filter-menu" role="dialog" aria-label="フィルター" hidden><div class="filter-sort"><button id="filter-asc" class="btn ghost" type="button">昇順に並べる</button><button id="filter-desc" class="btn ghost" type="button">降順に並べる</button></div><hr class="menu-sep"><div class="seg" id="filter-kind" role="radiogroup" aria-label="絞り方"><button type="button" role="radio" data-kind="values" aria-checked="true">値で選ぶ</button><button type="button" role="radio" data-kind="custom" aria-checked="false">比べる</button></div><div id="filter-values"><label class="filter-all"><input type="checkbox" id="filter-all">すべて</label><div id="filter-list" class="filter-list" role="group" aria-label="見せる値"></div></div><div id="filter-custom" hidden><div class="filter-cond"><select id="filter-op1" aria-label="1 つ目の比べ方"><option value="equal">等しい</option><option value="notEqual">等しくない</option><option value="greaterThan">より大きい</option><option value="greaterThanOrEqual">以上</option><option value="lessThan">より小さい</option><option value="lessThanOrEqual">以下</option></select><input id="filter-v1" aria-label="1 つ目の値" autocomplete="off"></div><div class="seg" id="filter-join" role="radiogroup" aria-label="2 つの条件のつなぎ方"><button type="button" role="radio" data-all="true" aria-checked="true">かつ</button><button type="button" role="radio" data-all="false" aria-checked="false">または</button></div><div class="filter-cond"><select id="filter-op2" aria-label="2 つ目の比べ方"><option value="equal">等しい</option><option value="notEqual">等しくない</option><option value="greaterThan">より大きい</option><option value="greaterThanOrEqual">以上</option><option value="lessThan">より小さい</option><option value="lessThanOrEqual">以下</option></select><input id="filter-v2" aria-label="2 つ目の値" autocomplete="off"></div></div><p id="filter-error" role="alert"></p><div class="filter-foot"><button id="filter-clear" class="btn ghost" type="button">条件を外す</button><span class="grow"></span><button id="filter-cancel" class="btn secondary" type="button">キャンセル</button><button id="filter-ok" class="btn primary" type="button">OK</button></div></div>
  #|<div id="line-menu" class="fmt-pop" role="menu" aria-label="行と列" hidden></div>
  #|<dialog id="size-dialog" aria-labelledby="size-dialog-title"><form method="dialog"><h2 id="size-dialog-title"></h2><label><span id="size-dialog-unit"></span><input id="size-dialog-value" inputmode="decimal" autocomplete="off"></label><div class="actions"><button class="btn secondary" value="cancel">やめる</button><button class="btn primary" value="ok">変える</button></div></form></dialog>
  #|<div id="tab-drop" aria-hidden="true" hidden></div>
  #|<div id="tab-menu" class="fmt-pop" role="menu" aria-label="シート" hidden><button class="fmt-item" role="menuitem" data-act="rename" type="button" tabindex="-1">名前を変える</button><button class="fmt-item" role="menuitem" data-act="left" type="button" tabindex="-1">左へ移す</button><button class="fmt-item" role="menuitem" data-act="right" type="button" tabindex="-1">右へ移す</button><hr class="menu-sep"><button class="fmt-item danger" role="menuitem" data-act="delete" type="button" tabindex="-1">削除</button></div>
  #|<dialog id="sheet-dialog" aria-labelledby="sheet-dialog-title" aria-describedby="sheet-dialog-text"><form method="dialog"><h2 id="sheet-dialog-title"></h2><p id="sheet-dialog-text"></p><div class="actions"><button class="btn secondary" value="cancel" autofocus>やめる</button><button class="btn destructive" value="delete">シートを削除</button></div></form></dialog>
  #|<dialog id="rule-dialog" aria-labelledby="rule-dialog-title" aria-describedby="rule-dialog-text"><form method="dialog"><h2 id="rule-dialog-title"></h2><p id="rule-dialog-text"></p><div class="actions" id="rule-dialog-actions"></div></form></dialog>
  #|<div id="panel-sep" role="separator" aria-orientation="vertical" aria-controls="comments agent-changes" aria-label="パネルの幅" tabindex="0"></div>
  #|<aside id="agent-changes" aria-labelledby="agent-title" hidden>
  #|  <div class="panel-head"><h2 id="agent-title" tabindex="-1">エージェントの変更</h2><button class="btn secondary" id="agent-seen" type="button">一覧を空にする</button><button class="btn ghost icon close" type="button" aria-label="エージェントの変更を閉じる"><svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg></button></div>
  #|  <div id="agent-list"></div>
  #|</aside>
  #|<aside id="comments" aria-label="コメント" hidden>
  #|  <div id="panel-banner"></div>
  #|  <section id="view-list" class="view" aria-label="コメントの一覧">
  #|    <div class="panel-head">
  #|      <h2 id="list-title" hidden>コメント</h2>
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
  #|</aside>
  #|<div class="sr-only" aria-live="polite" id="live-polite"></div>
  #|<div class="sr-only" aria-live="assertive" id="live-assertive"></div>
  #|<script src="/app.js"></script>
  #|</body>
  #|</html>

///|
/// 画面の HTML。
let index_html : String = INDEX_HEAD + "\n" + theme_css + "\n" + INDEX_TAIL
