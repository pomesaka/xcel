///|
/// ブックごとのロックファイルの置き場。~/.cache/xcel/locks。HOME が無ければ None。
pub fn locks_dir() -> String? {
  cache_dir().map(d => d + "/locks")
}

///|
/// book（resolve の形）のロックファイル。名前はパスの UTF-8 の FNV-1a（64 ビット）の 16 進。パスはファイル名の長さの
/// 上限を超えることがあるので、そのまま名前にしない。違うパスが同じ名前になると、そのブックの 2 台目でないのに断る
/// （開けないだけで、取り違えて書くことはない）。
pub fn book_lock_path(dir : String, book : String) -> String {
  let mut h : UInt64 = 0xcbf29ce484222325UL
  for b in @utf8.encode(book) {
    h = (h ^ b.to_uint64()) * 0x100000001b3UL
  }
  let hex = "0123456789abcdef"
  let name = StringBuilder()
  for i = 60; i >= 0; i = i - 4 {
    name.write_char(hex[((h >> i) & 0xfUL).to_int()].to_int().unsafe_to_char())
  }
  dir + "/" + name.to_string() + ".lock"
}

///|
/// book（resolve の形）のロックを取る。ほかのプロセスが持っていれば None。返したファイルを閉じるか、プロセスが
/// 終わる（SIGKILL も）と放す。
/// 守る決まり: 1 つのブックを開いている xcel-serve は、そのブックのロックを持つ。2 台を同時に起動しても、ロックを取れるのは
/// 1 台だけ（記録を照らしてから書くまでの隙が無い）。
/// WHY ロックファイルを消さない: 持っている間に消すと、次のプロセスが同じ名前の新しいファイルを作ってロックを取れてしまう。
/// 残るのはブックのパスごとに 0 バイトのファイル 1 つ。
pub async fn hold_book(dir : String, book : String) -> @fs.File? {
  @fs.mkdir(dir, permission=0o700, recursive=true, allow_existing=true)
  let f = @fs.open(
    book_lock_path(dir, book),
    mode=ReadWrite,
    create_mode=OpenOrCreate,
    permission=0o600,
  )
  if f.try_lock(Exclusive) {
    Some(f)
  } else {
    f.close()
    None
  }
}
