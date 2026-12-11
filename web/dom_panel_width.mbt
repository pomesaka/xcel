///|
/// 右のパネルの幅の境目（#panel-sep）の DOM。状態と幅の決まりは panel_width.mbt にある。

///|
/// localStorage に好みの幅を置くキー。
let panel_pref_key = "xcel.panel-width"

///|
/// 窓の幅（縦のスクロールバーを除く CSS ピクセル）。パネルは窓の右端に付くので、幅はこれから導く。
extern "js" fn viewport_width() -> Int32 =
  #|() => document.documentElement.clientWidth

///|
/// 覚えた好みの幅の文字列。無いか、localStorage が使えない（設定で止めている）ときは空。
fn read_panel_pref() -> String {
  read_local(panel_pref_key)
}

///|
/// 好みの幅を覚える。空なら消す。localStorage が使えないときは何もしない（この画面の間だけ効く）。
fn write_panel_pref(s : String) -> Unit {
  write_local(panel_pref_key, s)
}

///|
extern "js" fn read_local(key : String) -> String =
  #|(key) => { try { return localStorage.getItem(key) ?? ""; } catch { return ""; } }

///|
extern "js" fn write_local(key : String, s : String) -> Unit =
  #|(key, s) => { try { if (s) localStorage.setItem(key, s); else localStorage.removeItem(key); } catch {} }

///|
/// パネルの幅を w にし、境目の aria の値を合わせる。格子の canvas は #scroller の ResizeObserver が描き直す（dom.mbt）。
extern "js" fn show_panel_width(
  w : Int32,
  lo : Int32,
  hi : Int32,
  text : String,
) -> Unit =
  #|(w, lo, hi, text) => {
  #|  document.documentElement.style.setProperty("--panel-w", w + "px");
  #|  const sep = document.getElementById("panel-sep");
  #|  sep.setAttribute("aria-valuenow", String(w));
  #|  sep.setAttribute("aria-valuemin", String(lo));
  #|  sep.setAttribute("aria-valuemax", String(hi));
  #|  sep.setAttribute("aria-valuetext", text);
  #|}

///|
/// 境目の操作をつなぐ。最初に 1 回だけ呼ぶ。
/// - on_drag(w, done): ドラッグで選んだ幅。動かしている間は done が偽、離したか取り消されたときに真。動かさずに離したら呼ばない
/// - on_key(key, shift): 境目に focus があるときのキー。扱ったら真を返し、既定の動き（スクロール）を止める
/// - on_reset(): ダブルクリック。既定の幅に戻す
/// - on_resize(): 窓の大きさが変わった
extern "js" fn setup_panel_separator(
  on_drag : (Int32, Bool) -> Unit,
  on_key : (String, Bool) -> Bool,
  on_reset : () -> Unit,
  on_resize : () -> Unit,
) -> Unit =
  #|(on_drag, on_key, on_reset, on_resize) => {
  #|  const sep = document.getElementById("panel-sep");
  #|  const vw = () => document.documentElement.clientWidth;
  #|  // つかんだ所と境目のずれ。押しただけで幅が数 px 動かないように、指の位置でなく境目の位置を保つ
  #|  let grab = null;
  #|  const width_at = (e) => Math.round(vw() - e.clientX - grab.offset);
  #|  sep.addEventListener("pointerdown", (e) => {
  #|    if (e.button !== 0) return;
  #|    e.preventDefault();
  #|    const panel = [...document.querySelectorAll("#comments, #agent-changes")].find((p) => !p.hidden);
  #|    if (!panel) return;
  #|    // focus は境目へ移さない（pointerdown の既定の動きを止めているので、打っていたセルの editor に残る）
  #|    grab = { offset: vw() - e.clientX - panel.offsetWidth, last: null };
  #|    sep.setPointerCapture(e.pointerId);
  #|    document.body.classList.add("panel-resizing");
  #|  });
  #|  sep.addEventListener("pointermove", (e) => {
  #|    if (!grab || !sep.hasPointerCapture(e.pointerId)) return;
  #|    grab.last = width_at(e);
  #|    on_drag(grab.last, false);
  #|  });
  #|  const end = (e) => {
  #|    if (!grab) return;
  #|    // 取り消し（pointercancel で capture が外れる）でも、動かした後なら最後の幅で確定して覚える。画面の幅と覚えた幅を食い違わせない
  #|    if (grab.last !== null) on_drag(e.type === "pointerup" ? width_at(e) : grab.last, true);
  #|    grab = null;
  #|    document.body.classList.remove("panel-resizing");
  #|  };
  #|  sep.addEventListener("pointerup", end);
  #|  sep.addEventListener("lostpointercapture", end);
  #|  sep.addEventListener("dblclick", () => on_reset());
  #|  sep.addEventListener("keydown", (e) => {
  #|    if (e.altKey || e.metaKey || e.ctrlKey) return;
  #|    if (on_key(e.key, e.shiftKey)) { e.preventDefault(); e.stopPropagation(); }
  #|  });
  #|  window.addEventListener("resize", () => on_resize());
  #|}
