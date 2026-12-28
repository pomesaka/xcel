///|
/// このプロセスの実行ファイルの絶対パス（symlink をたどった先）。読めなければ None。
pub fn self_exe() -> String? {
  let buf = FixedArray::make(4096, b'\x00')
  let n = c_self_exe(buf, buf.length())
  guard n > 0 else { return None }
  Some(@utf8.decode_lossy(Bytes::makei(n, i => buf[i])))
}

///|
#borrow(buf)
extern "C" fn c_self_exe(buf : FixedArray[Byte], cap : Int32) -> Int32 = "xcel_self_exe"

///|
/// path のファイルのビルドの印（中身の FNV-1a の 64 ビットを 16 桁の 16 進にしたもの）。読めなければ None。
/// WHY 中身から決める: 人が上げる版の番号は、サーバーに安全の検査を足したときに上げ忘れると効かない。CLI が送った
/// 本文の欄を前の版のサーバーが読み捨て、未解決のコメントのある行を断らずに消したことがある。
/// scripts/install.sh は中身が同じファイルを置き換えないので、文書や画面の js だけの入れ直しでは印が変わらない。
pub fn file_build(path : String) -> String? {
  let out = FixedArray::make(16, b'0')
  guard c_file_fnv64(@utf8.encode(path + "\u0000"), out) == 0 else {
    return None
  }
  Some(@utf8.decode_lossy(Bytes::makei(16, i => out[i])))
}

///|
#borrow(path, out)
extern "C" fn c_file_fnv64(path : Bytes, out : FixedArray[Byte]) -> Int32 = "xcel_file_fnv64"

///|
/// CLI の実行ファイル cli（self_exe の形）と組になる xcel-serve の実行ファイルのパス。moon のビルドの置き場
/// （`…/cmd/xcel/xcel.exe`）なら同じビルドの `…/cmd/xcel-serve/xcel-serve.exe`、ほか（scripts/install.sh が置いた
/// `~/.local/share/xcel/xcel`）は同じフォルダの `xcel-serve`。
/// `moon run cmd/xcel` は xcel-serve.exe を作り直さないので、組のファイルが古いまま一致することがある。
/// 開発中は、CLI と xcel-serve を同じ moon build で作る。
pub fn paired_server_exe(cli : String) -> String {
  let moon = "/cmd/xcel/xcel.exe"
  if cli.has_suffix(moon) {
    return cli[:cli.length() - moon.length()].to_owned() +
      "/cmd/xcel-serve/xcel-serve.exe"
  }
  match cli.rev_find("/") {
    Some(i) => cli[:i + 1].to_owned() + "xcel-serve"
    None => "xcel-serve"
  }
}

///|
/// このプロセスのビルドの印（自分の実行ファイルの file_build）。xcel-serve が起動した直後に 1 回だけ読み、
/// GET /api/book の build に出す。
/// 起動してから読むまでの間に scripts/install.sh が入れ替えると、新しい中身の印を名乗る。main の先頭で読むので、
/// 間は数 ms で、見逃す。
/// WHY process_stale と別に持つ: process_stale（xcel channels の stale）は、画面の js だけの入れ直しでも古いとする
/// （install.sh が xcel-serve を touch する）。書き込みを止めるのは、サーバーの中身が違うときだけにしたいので、
/// こちらは中身で比べる。前の版のプロセスも見分けるのは、名乗らないことで分かる。
pub fn own_build() -> String? {
  self_exe().bind(file_build)
}

///|
/// CLI と組になる xcel-serve の、印を決めた結果。Ok は印、Err は読めなかった組の xcel-serve のパス
/// （読めなければ CLI は書き込みを送らない）。
pub fn paired_server_build() -> Result[String, String] {
  guard self_exe() is Some(cli) else {
    return Err("（自分の実行ファイルを読めない）")
  }
  let server = paired_server_exe(cli)
  match file_build(server) {
    Some(b) => Ok(b)
    None => Err(server)
  }
}
