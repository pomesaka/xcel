///|
/// 元の zip のうち、変えていない部品を圧縮したまま写し、変えた部品だけを圧縮して書く。
/// WHY @zip.read_all と @zip.write(preserve) を使わない: read_all は全部の部品を展開し、変えていない部品まで
/// 展開と圧縮をし直す。実際のブック（展開 10MB）で 1 つのセルを書いて保存すると、最大常駐が 122MB から 110MB に
/// 下がった（cmd/write-check を前後の版で交互に 3 回、/usr/bin/time -l。2026-12-06）。
/// ここでは元のバイト列から目次を読み、変えていない部品のローカルレコード（ヘッダー、圧縮したバイト列、
/// データ記述子）をそのまま写す。目次の項目は、ローカルレコードの位置だけを書き換えて写す。
/// 変えた部品は @zip.Writer で 1 つだけの zip に書き、そのローカルレコードと目次の項目を使う（CRC と圧縮は
/// 標準ライブラリに任せる）。更新の日時は元の項目のものを写す。
/// WHY NOT Package の @zip.Directory を使う: DirectoryEntry はローカルヘッダーの位置を出さないので、
/// 写す範囲が分からない。目次はここで読み直す。
///
/// 読めない形（ZIP64、分割、目次の外れた位置、ローカルレコードの間の隙間）は None を返し、
/// 呼ぶ側は read_all の道で書く。

///|
/// 元の目次の 1 項目。
priv struct CentralRecord {
  name : String
  /// 元のバイト列の中の、目次の項目の範囲
  start : Int32
  end : Int32
  /// ローカルレコードの範囲
  local_start : Int32
  local_end : Int32
}

///|
fn zip_u16(b : BytesView, at : Int32) -> Int32 {
  b[at].to_int() | (b[at + 1].to_int() << 8)
}

///|
/// 4 バイトの数。0xFFFFFFFF（ZIP64 の印）と、Int32 に入らない数は None。
fn zip_u32(b : BytesView, at : Int32) -> Int32? {
  let hi = b[at + 3].to_int()
  if hi >= 0x80 {
    return None
  }
  Some(
    b[at].to_int() |
    (b[at + 1].to_int() << 8) |
    (b[at + 2].to_int() << 16) |
    (hi << 24),
  )
}

///|
fn put_u16(buf : @buffer.Buffer, n : Int32) -> Unit {
  buf.write_byte((n & 0xff).to_byte())
  buf.write_byte(((n >> 8) & 0xff).to_byte())
}

///|
fn put_u32(buf : @buffer.Buffer, n : Int32) -> Unit {
  put_u16(buf, n & 0xffff)
  put_u16(buf, (n >> 16) & 0xffff)
}

///|
fn has_sig(b : BytesView, at : Int32, sig : Int32) -> Bool {
  at >= 0 && at + 4 <= b.length() && zip_u32(b, at) == Some(sig)
}

///|
const SIG_LOCAL : Int32 = 0x04034b50

///|
const SIG_CENTRAL : Int32 = 0x02014b50

///|
const SIG_END : Int32 = 0x06054b50

///|
const SIG_ZIP64_LOCATOR : Int32 = 0x07064b50

///|
const SIG_DESCRIPTOR : Int32 = 0x08074b50

///|
/// 目次の終わりの記録の位置。見つからなければ None。
fn find_end(b : BytesView) -> Int32? {
  let mut at = b.length() - 22
  let stop = @cmp.maximum(0, b.length() - 22 - 65535)
  while at >= stop {
    // 注釈の長さが、記録の後ろの残りとちょうど合うものだけを終わりの記録とする
    if has_sig(b, at, SIG_END) && at + 22 + zip_u16(b, at + 20) == b.length() {
      return Some(at)
    }
    at -= 1
  }
  None
}

///|
/// 元の zip の目次。読めない形なら None。
fn central_records(b : BytesView) -> (Array[CentralRecord], Int32)? {
  guard find_end(b) is Some(end) else { return None }
  if has_sig(b, end - 20, SIG_ZIP64_LOCATOR) {
    return None
  }
  let count = zip_u16(b, end + 10)
  // 分割した zip と、ZIP64 の印の入った数は扱わない
  guard zip_u32(b, end + 12) is Some(size) &&
    zip_u32(b, end + 16) is Some(offset) &&
    zip_u16(b, end + 4) == 0 &&
    zip_u16(b, end + 6) == 0 &&
    zip_u16(b, end + 8) == count &&
    count != 0xffff &&
    offset + size == end else {
    return None
  }
  let out = []
  let mut at = offset
  for _ in 0..<count {
    guard at + 46 <= end && has_sig(b, at, SIG_CENTRAL) else { return None }
    let flags = zip_u16(b, at + 8)
    let n = zip_u16(b, at + 28)
    let rec_end = at + 46 + n + zip_u16(b, at + 30) + zip_u16(b, at + 32)
    guard zip_u32(b, at + 20) is Some(compressed) &&
      zip_u32(b, at + 24) is Some(_) &&
      zip_u32(b, at + 42) is Some(local_at) &&
      rec_end <= end &&
      local_at + 30 <= offset &&
      has_sig(b, local_at, SIG_LOCAL) else {
      return None
    }
    let data = local_at +
      30 +
      zip_u16(b, local_at + 26) +
      zip_u16(b, local_at + 28)
    let mut local_end = data + compressed
    if (flags & 0x8) != 0 {
      // データ記述子: 署名（任意）、CRC、圧縮した大きさ、展開した大きさ。
      // ZIP64 の 24 バイトの記述子は、下の隙間の確かめで None になる
      local_end += if has_sig(b, local_end, SIG_DESCRIPTOR) { 16 } else { 12 }
    }
    guard local_end <= offset else { return None }
    let name = @utf8.decode(b[at + 46:at + 46 + n]) catch { _ => return None }
    out.push({
      name,
      start: at,
      end: rec_end,
      local_start: local_at,
      local_end,
    })
    at = rec_end
  }
  guard at == end else { return None }
  // ローカルレコードが隙間なく並び、目次の前で終わること。記述子の長さの読み違いや、
  // 知らない形のレコードは、ここで食い違って read_all の道に回る
  let spans = out.map(r => (r.local_start, r.local_end))
  spans.sort_by_key(p => p.0)
  for i, p in spans {
    let next = if i + 1 < spans.length() { spans[i + 1].0 } else { offset }
    guard p.1 == next else { return None }
  }
  Some((out, end))
}

///|
/// 1 つの部品だけの zip を @zip.Writer で書き、(ローカルレコード, 目次の項目) を返す。
fn single_entry(
  name : String,
  data : BytesView,
) -> (Bytes, Bytes) raise XlsxError {
  let buf = @buffer.Buffer()
  let w = @zip.Writer(v => buf.write_bytesview(v))
  try {
    w.insert(name, data)
    w.finish()
  } catch {
    e => raise fail(name, "zip: \{e}")
  }
  let b = buf.to_bytes()
  guard central_records(b) is Some(([r], _)) else {
    raise fail(name, "zip: cannot read the entry the writer wrote")
  }
  (b[r.local_start:r.local_end].to_owned(), b[r.start:r.end].to_owned())
}

///|
/// 元の zip に、changed（部品の名前から新しい中身、None は消す）を当てたバイト列。
/// 同じ名前の部品が 2 つあれば、前のものに当てる（Package::get が読むもの）。
/// 元の目次に無い名前の部品は、元の部品の後ろに足す（日時は 0）。無い名前を消すのは何もしない。
/// 読めない形の zip なら None。
fn copy_zip(
  b : BytesView,
  changed : Map[String, Bytes?],
) -> Bytes? raise XlsxError {
  guard central_records(b) is Some((records, end)) else { return None }
  let out = @buffer.Buffer(capacity=b.length())
  let central = @buffer.Buffer()
  let seen : Map[String, Bool] = Map([])
  let mut count = 0
  for r in records {
    let first = !seen.contains(r.name)
    seen.set(r.name, true)
    let offset = out.length()
    match (if first { changed.get(r.name) } else { None }) {
      Some(None) => continue
      Some(Some(data)) => {
        let (head, rec) = single_entry(r.name, data)
        // 更新の日時（ローカルヘッダーの 10 から、目次の項目の 12 から、それぞれ 4 バイト）は元のものを写す
        out.write_bytesview(head[:10])
        out.write_bytesview(b[r.start + 12:r.start + 16])
        out.write_bytesview(head[14:])
        central.write_bytesview(rec[:12])
        central.write_bytesview(b[r.start + 12:r.start + 16])
        central.write_bytesview(rec[16:42])
        put_u32(central, offset)
        central.write_bytesview(rec[46:])
      }
      None => {
        out.write_bytesview(b[r.local_start:r.local_end])
        central.write_bytesview(b[r.start:r.start + 42])
        put_u32(central, offset)
        central.write_bytesview(b[r.start + 46:r.end])
      }
    }
    count += 1
  }
  // 元の目次に無い部品を後ろに足す。名前の順にして、同じ変更から同じバイト列を作る
  let added = changed
    .iter()
    .filter_map(p => {
      match p.1 {
        Some(data) if !seen.contains(p.0) => Some((p.0, data))
        _ => None
      }
    })
    .collect()
  added.sort_by_key(p => p.0)
  for p in added {
    let offset = out.length()
    let (head, rec) = single_entry(p.0, p.1)
    out.write_bytesview(head[:])
    central.write_bytesview(rec[:42])
    put_u32(central, offset)
    central.write_bytesview(rec[46:])
    count += 1
  }
  let central_offset = out.length()
  out.write_bytesview(central.to_bytes())
  // 終わりの記録は、数と目次の大きさと位置だけを書き換え、注釈は元のまま写す
  out.write_bytesview(b[end:end + 8])
  put_u16(out, count)
  put_u16(out, count)
  put_u32(out, central.length())
  put_u32(out, central_offset)
  out.write_bytesview(b[end + 20:])
  Some(out.to_bytes())
}
