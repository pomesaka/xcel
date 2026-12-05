///|
/// xlsx の中の XML の部品を全部、src/xml で読んで書き戻し、元のバイト列と比べる手元の確かめ。
/// 使い方: `moon run cmd/xml-roundtrip -- <xlsx のパス>`。パスを省くと環境変数 XCEL_CAPABILITY_XLSX を読む。
/// 取引先の資料を読むことがあるので、部品の中身は出さず、部品の名前、大きさ、時間、一致したかだけを出す。
async fn main {
  let args = @env.args()
  let path = if args.length() >= 2 {
    args[1]
  } else {
    match @env.get_env_var("XCEL_CAPABILITY_XLSX") {
      Some(p) => p
      None => {
        println("usage: xml-roundtrip <xlsx>  (or set XCEL_CAPABILITY_XLSX)")
        @env.exit(2)
      }
    }
  }
  let archive = @zip.read_all(@fs.read_binary(path))
  let mut failed = 0
  let mut checked = 0
  for entry in archive.entries() {
    let name = entry.name()
    // 拡張子で絞る。.vml などは HTML に近い書き方で、整形式の XML とは限らないので、src/xml の対象にしない
    if !(name.has_suffix(".xml") || name.has_suffix(".rels")) {
      println("skip  \{name}")
      continue
    }
    checked += 1
    let data = entry.data()
    let t0 = @bench.monotonic_clock_start()
    let result = Ok(@xml.parse_bytes(data)) catch { e => Err(e) }
    let parse_ms = round_ms(@bench.monotonic_clock_end(t0) / 1000.0)
    match result {
      Err(e) => {
        failed += 1
        println("FAIL  \{name}: \{e}")
      }
      Ok(doc) => {
        let t1 = @bench.monotonic_clock_start()
        let out = doc.to_bytes()
        let write_ms = round_ms(@bench.monotonic_clock_end(t1) / 1000.0)
        if out == data.to_owned() {
          println(
            "ok    \{name} \{data.length()} bytes, parse \{parse_ms}ms, write \{write_ms}ms",
          )
        } else {
          failed += 1
          println(
            "DIFF  \{name}: \{data.length()} -> \{out.length()} bytes, first difference at byte \{first_diff(data, out)}",
          )
        }
      }
    }
  }
  println("\{checked} parts, \{failed} failed")
  if failed > 0 {
    @env.exit(1)
  }
}

///|
fn first_diff(a : BytesView, b : Bytes) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    if a[i] != b[i] {
      return i
    }
  }
  n
}

///|
/// ms を小数1桁に丸める。
fn round_ms(ms : Double) -> Double {
  (ms * 10.0).round() / 10.0
}
