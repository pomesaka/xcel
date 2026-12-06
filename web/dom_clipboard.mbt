///|
/// 格子の入力欄（#editor）の copy、cut、paste を受ける。on_copy(cut) と on_paste(html, text) が true を返したら、ブラウザの動きを止める。
extern "js" fn setup_clipboard(
  on_copy : (Bool) -> Bool,
  on_paste : (String, String) -> Bool,
) -> Unit =
  #|(on_copy, on_paste) => {
  #|  const ed = document.getElementById("editor");
  #|  ed.addEventListener("copy", (e) => { if (on_copy(false)) e.preventDefault(); });
  #|  ed.addEventListener("cut", (e) => { if (on_copy(true)) e.preventDefault(); });
  #|  ed.addEventListener("paste", (e) => {
  #|    const d = e.clipboardData;
  #|    if (!d) return;
  #|    if (on_paste(d.getData("text/html") || "", d.getData("text/plain") || "")) e.preventDefault();
  #|  });
  #|}

///|
/// クリップボードに text/plain と text/html を書く。中身は start に渡す resolve(text, html) で後から決める
/// （サーバーから読む間にキーの操作の扱いが切れないよう、ClipboardItem は押したときに作る）。
/// 書けなかったら（reject を呼んだときも）on_error(理由)。
extern "js" fn clipboard_write(
  start : ((String, String) -> Unit, (String) -> Unit) -> Unit,
  on_error : (String) -> Unit,
) -> Unit =
  #|(start, on_error) => {
  #|  let resolve, reject;
  #|  const p = new Promise((a, b) => { resolve = a; reject = b; });
  #|  const blob = (i, type) => p.then((x) => new Blob([x[i]], { type }));
  #|  let failed = false;
  #|  const fail = (e) => { if (!failed) { failed = true; on_error(String(e && e.message || e)); } };
  #|  try {
  #|    const item = new ClipboardItem({ "text/plain": blob(0, "text/plain"), "text/html": blob(1, "text/html") });
  #|    navigator.clipboard.write([item]).catch(fail);
  #|  } catch (e) { fail(e); return; }
  #|  start((t, h) => resolve([t, h]), (m) => { reject(new Error(m)); fail(m); });
  #|}

///|
/// 貼る HTML の table の data-xcel（xcel が書いた元の場所の JSON）。無ければ空。
extern "js" fn xcel_payload_of_html(html : String) -> String =
  #|(html) => {
  #|  if (!html) return "";
  #|  const t = new DOMParser().parseFromString(html, "text/html").querySelector("table[data-xcel]");
  #|  return t ? t.getAttribute("data-xcel") : "";
  #|}

///|
/// クリップボードを navigator.clipboard.read で読む（メニューの「貼り付け」）。読めたら on_ok(html, text)。
/// 許可が無いか、ブラウザが読ませなければ on_fail(理由)。
extern "js" fn clipboard_read(
  on_ok : (String, String) -> Unit,
  on_fail : (String) -> Unit,
) -> Unit =
  #|(on_ok, on_fail) => {
  #|  const fail = (e) => on_fail(String(e && e.message || e));
  #|  if (!navigator.clipboard || !navigator.clipboard.read) { fail("このブラウザはクリップボードを読ませない"); return; }
  #|  navigator.clipboard.read().then(async (items) => {
  #|    let html = "", text = "";
  #|    for (const it of items) {
  #|      if (!html && it.types.includes("text/html")) html = await (await it.getType("text/html")).text();
  #|      if (!text && it.types.includes("text/plain")) text = await (await it.getType("text/plain")).text();
  #|    }
  #|    on_ok(html, text);
  #|  }).catch(fail);
  #|}
