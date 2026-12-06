///|
/// 開いた xlsx の zip。元のバイト列と目次だけを持ち、部品は読むときに 1 つずつ展開する。
/// WHY @zip.read_all を使わない: read_all は全部の部品を展開して持ち、展開の途中で出力の配列を倍々に伸ばす。
/// 実際のブック（圧縮 1.3MB、展開 10MB）で、開くだけの最大常駐が read_all の後で 33MB、開き終えて 61MB だった
/// （段ごとに打ち切る一時の実行ファイルを /usr/bin/time -l で測った。2026-12-05）。
/// ここでは目次の展開後の大きさで配列を 1 度だけ取り、読み終えた部品は持たない。
priv struct Package {
  bytes : BytesView
  directory : @zip.Directory
  /// 部品の名前から目次の位置。同じ名前が 2 つあれば先のもの（@zip.Archive::get と同じ）
  index : Map[String, Int32]
  /// 目次の位置ごとの、最後まで展開して CRC と大きさを確かめたか
  verified : FixedArray[Bool]
  /// chunks_at が渡す塊の大きさ。テストで塊の境を多く通すために小さくする。4 以上
  chunk_bytes : Int32
}

///|
/// 展開の配列を最初に取る大きさの上限。目次の大きさは書き手が決めるので、壊れたファイルが大きな数を書いても、
/// 実際に展開できた分を超えては取らない。上限を超える部品は、展開しながら倍々に伸ばす。
const FIRST_OUTPUT_LIMIT : Int64 = 64L * 1024L * 1024L

///|
/// 部品の展開の大きさの上限。配列の大きさ（Int32）に 1 バイトの余りを足しても収まる数。
const MAX_PART_BYTES : UInt64 = 0x7fff_fffeUL

///|
fn Package::open(
  bytes : BytesView,
  chunk_bytes~ : Int32 = CHUNK_BYTES,
) -> Package raise XlsxError {
  // read_sheet は最初の塊から BOM（3 バイト）を外すので、BOM が塊の境で分かれない大きさにする
  guard chunk_bytes >= 4 else { abort("chunk_bytes must be at least 4") }
  let reader = @zip.DirectoryReader(bytes.length().to_uint64())
  let directory = for input = (b"" : BytesView) {
    let step = reader.advance(input) catch {
      e => raise fail("", "not a zip: \{e}")
    }
    match step {
      NeedRead(range) => continue slice(bytes, range)
      Done(d) => break d
    }
  }
  let index : Map[String, Int32] = Map([])
  for i, e in directory.entries() {
    if !index.contains(e.name()) {
      index.set(e.name(), i)
    }
  }
  {
    bytes,
    directory,
    index,
    verified: FixedArray::make(directory.entries().length(), false),
    chunk_bytes,
  }
}

///|
/// 読む範囲。目次と部品の読み手は、zip の中だけを頼むので、範囲の外は読み手の誤り。
fn slice(
  bytes : BytesView,
  range : @zip.ReadRange,
) -> BytesView raise XlsxError {
  let start = range.offset()
  let end = start + range.length().to_uint64()
  guard end <= bytes.length().to_uint64() else {
    raise fail("", "zip: read past the end")
  }
  bytes[start.to_int():end.to_int()]
}

///|
/// 目次の i 番目の部品の展開の読み手。大きさの上限は目次の大きさにし、目次より多く出る部品は読み手が断る。
/// 目次の大きさが MAX_PART_BYTES を超える部品は、展開する前に断る（展開した位置を Int32 で数えるため）。
fn Package::open_reader(
  self : Package,
  name : String,
  i : Int32,
) -> @zip.EntryReader raise XlsxError {
  let declared = self.directory.entries()[i].uncompressed_size()
  guard declared <= MAX_PART_BYTES else {
    raise fail(name, "zip: entry is too large")
  }
  self.directory.open_entry(
    i,
    limits=@zip.EntryReadLimits(max_output_bytes=declared),
  ) catch {
    e => raise fail(name, "zip: \{e}")
  }
}

///|
/// 目次の i 番目の部品を、out の先頭から展開する。out が埋まると grow を（配列, 書いた位置）で呼び、
/// 次に書く配列と位置をもらう（伸ばした配列と同じ位置か、捨てて読むなら同じ配列と 0）。
/// 最後の配列と、展開した合計の大きさを返す。CRC と大きさは、読み手が最後（Done）で確かめる。
fn Package::inflate(
  self : Package,
  name : String,
  i : Int32,
  out : FixedArray[Byte],
  grow : (FixedArray[Byte], Int32) -> (FixedArray[Byte], Int32) raise XlsxError,
) -> (FixedArray[Byte], Int32) raise XlsxError {
  let reader = self.open_reader(name, i)
  let mut out = out
  // out の中で次に書く位置と、展開した合計
  let mut pos = 0
  let mut produced = 0
  for input = (b"" : BytesView) {
    let step = reader.step(input, out.mut_view(start=pos)) catch {
      e => raise fail(name, "zip: \{e}")
    }
    pos += reader.last_produced()
    produced += reader.last_produced()
    match step {
      NeedRead(range) => continue slice(self.bytes, range)
      NeedMoreOutput => {
        let (next, at) = grow(out, pos)
        // 書く先が空のまま続けると、読み手は何も出せずに NeedMoreOutput を返し続け、終わらない
        guard at < next.length() else {
          raise fail(name, "zip: no room to inflate into")
        }
        out = next
        pos = at
        continue b""
      }
      Done => break
    }
  }
  self.verified[i] = true
  (out, produced)
}

///|
/// 部品を展開したバイト列。無ければ None。
/// first_limit は、展開の配列を最初に取る大きさの上限（テストで伸ばす道を通すため）。
fn Package::get(
  self : Package,
  name : String,
  first_limit~ : Int64 = FIRST_OUTPUT_LIMIT,
) -> BytesView? raise XlsxError {
  guard self.index.get(name) is Some(i) else { return None }
  // 1 バイト余らせる: 出力の配列がちょうど埋まると、読み手は終わりを確かめる前に NeedMoreOutput を返す
  let cap = self.directory.entries()[i]
    .uncompressed_size()
    .reinterpret_as_int64() +
    1L
  let first = @cmp.minimum(cap, first_limit + 1L)
  let (out, produced) = self.inflate(
    name,
    i,
    FixedArray::make(first.to_int(), b'\x00'),
    (out, pos) => {
      // 伸ばすのは目次の大きさと余りの 1 バイトまで。それより多く出る部品は、読み手が上限（open_entry の limits）で断る
      let grown = FixedArray::make(
        @cmp.minimum(out.length().to_int64() * 2L, cap).to_int(),
        b'\x00',
      )
      out.blit_to(grown, len=pos)
      (grown, pos)
    },
  )
  // 展開を終えた配列は、ここから先で書き換えないので、写さずにバイト列として渡す
  Some(out.unsafe_reinterpret_as_bytes()[:produced])
}

///|
/// まだ展開していない部品を展開し、CRC と大きさを確かめる。展開したものは持たない。
/// WHY: 開くときに読まない部品（drawing など）は、保存でも展開せずに写す（copy_zip）。
/// 開くときに確かめないと、壊れた部品に気づかないまま書き戻す。壊れたブックは開くときに断る（read_all で開いていた頃と同じ）。
fn Package::verify_rest(self : Package) -> Unit raise XlsxError {
  let scratch = FixedArray::make(64 * 1024, b'\x00')
  for i, e in self.directory.entries() {
    if !self.verified[i] {
      // 展開したものは持たないので、埋まったら同じ配列の先頭から書き直す
      self.inflate(e.name(), i, scratch, (out, _) => (out, 0)) |> ignore
    }
  }
}

///|
/// 部品を展開しながら塊ごとに渡す読み手。`next` は（塊, 最後の塊か）を返す。
/// 塊は次に `next` を呼ぶと書き換わるので、呼ぶ前に写すか読み終える（@xml.Reader::feed は写す）。
priv struct PartChunks {
  next : () -> (BytesView, Bool) raise XlsxError
}

///|
/// 展開の塊の大きさ。
/// WHY 256KB: 実際のブック（いちばん大きいシートの部品 9.6MB）で、開く時間は、全部を展開して読む版の 108.3ms に対し
/// 64KB の塊で約 3%、256KB で約 1% 遅かった。Book::open の後の footprint は、全部を展開する版の 26.4MB に対し
/// 64KB で 17.4MB、256KB で 17.6MB（2026-12-06）。
const CHUNK_BYTES : Int32 = 256 * 1024

///|
/// 目次の i 番目の部品を、chunk_bytes ずつ展開して渡す。最後まで展開すると、CRC と大きさを確かめる。
/// WHY: いちばん大きいシートの部品は展開すると 9.6MB あり、全部を展開して読むと Book::open の後の footprint が
/// 26.4MB、塊で読むと 17.6MB だった。ただし xcel-serve が開いた後（Calc::new と再計算の後）は 32.5MB で変わらない。
/// Calc が持ち続ける分が、前は捨てた展開の配列の跡に入っていたため。Calc を詰めると、この差がサーバーにも出る（2026-12-06）。
fn Package::chunks_at(
  self : Package,
  name : String,
  i : Int32,
) -> PartChunks raise XlsxError {
  let reader = self.open_reader(name, i)
  let out = FixedArray::make(self.chunk_bytes, b'\x00')
  let mut input : BytesView = b""
  let mut finished = false
  let next = () => {
    guard !finished else {
      return (out.unsafe_reinterpret_as_bytes()[:0], true)
    }
    let mut pos = 0
    while true {
      let step = reader.step(input, out.mut_view(start=pos)) catch {
        e => raise fail(name, "zip: \{e}")
      }
      input = b""
      pos += reader.last_produced()
      match step {
        NeedRead(range) => input = slice(self.bytes, range)
        NeedMoreOutput => break
        Done => {
          finished = true
          self.verified[i] = true
          break
        }
      }
    }
    (out.unsafe_reinterpret_as_bytes()[:pos], finished)
  }
  { next, }
}

///|
/// 部品を名前で引く口。開くときは Package（読むたびに展開）、保存するときは Overlay（書き換えた部品を先に見る）から読む。
priv trait PartSource {
  fn part(Self, String) -> BytesView? raise XlsxError
  /// 部品を塊ごとに渡す読み手。無ければ None。既定は、part の中身を 1 つの塊で渡す
  fn chunks(Self, String) -> PartChunks? raise XlsxError = _
}

///|
impl PartSource with fn chunks(self, name) {
  match self.part(name) {
    Some(bytes) => Some(PartChunks::whole(bytes))
    None => None
  }
}

///|
/// 丸ごとの中身を、最後の塊 1 つで渡す。
fn PartChunks::whole(bytes : BytesView) -> PartChunks {
  { next: () => (bytes, true), }
}

///|
impl PartSource for Package with fn part(self, name) {
  self.get(name)
}

///|
impl PartSource for Package with fn chunks(self, name) {
  match self.index.get(name) {
    Some(i) => Some(self.chunks_at(name, i))
    None => None
  }
}

///|
/// 保存で書き換える部品の表。元の部品は Package から読み、書き換えた部品と消した部品だけを持つ。
/// WHY 保存の始めに全部の部品を展開しない: シートを読み直して比べる間も全部の展開を持ち続けると、その分だけ
/// 保存の最大常駐が増える。zip は to_bytes で、変えていない部品を圧縮したまま写して組み立てる。
priv struct Overlay {
  base : Package
  /// 部品の名前から、書き換えた中身。None は消した部品
  changed : Map[String, Bytes?]
}

///|
fn Overlay::new(base : Package) -> Overlay {
  { base, changed: Map([]), }
}

///|
fn Overlay::replace(self : Overlay, name : String, bytes : Bytes) -> Unit {
  self.changed.set(name, Some(bytes))
}

///|
fn Overlay::remove(self : Overlay, name : String) -> Unit {
  self.changed.set(name, None)
}

///|
/// 書き換えと消すことを当てた後に、部品があるか。
fn Overlay::has(self : Overlay, name : String) -> Bool {
  match self.changed.get(name) {
    Some(v) => v is Some(_)
    None => self.base.index.contains(name)
  }
}

///|
impl PartSource for Overlay with fn part(self, name) {
  match self.changed.get(name) {
    Some(Some(bytes)) => Some(bytes)
    Some(None) => None
    None => self.base.get(name)
  }
}

///|
/// 書き換えを当てた zip のバイト列。何も変えていなければ元のバイト列のまま。
/// 変えていない部品は、元の圧縮したバイト列のまま写す（copy_zip）。copy_zip が読めない形の zip（ZIP64 など）は、
/// 全部の部品を展開して @zip.write(preserve) で書く。
fn Overlay::to_bytes(self : Overlay) -> Bytes raise XlsxError {
  if self.changed.is_empty() {
    return self.base.bytes.to_owned()
  }
  if copy_zip(self.base.bytes, self.changed) is Some(out) {
    return out
  }
  let archive = @zip.read_all(self.base.bytes) catch {
    e => raise fail("", "not a zip: \{e}")
  }
  for name, v in self.changed {
    let found = match v {
      Some(bytes) => archive.replace(name, bytes)
      None => archive.remove(name)
    }
    // 無い部品を消すのは何もしない。無い部品を書き換えるのは、部品を足す
    if !found && v is Some(bytes) {
      archive.insert(name, bytes)
    }
  }
  @zip.write(archive, preserve=true) catch {
    e => raise fail("", "zip: \{e}")
  }
}
