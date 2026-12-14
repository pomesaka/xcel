///|
/// 部品を読む道具。zip の中の部品の名前、関係（rels）、XML の要素の引き方。

///|
fn fail(part : String, message : String) -> XlsxError {
  XlsxError(part~, message~)
}

///|
/// zip の部品の名前は先頭の `/` を付けずに持つ。
fn[P : PartSource] part_bytes(
  archive : P,
  name : String,
) -> BytesView? raise XlsxError {
  archive.part(name)
}

///|
fn[P : PartSource] parse_part(
  archive : P,
  name : String,
) -> @xml.Element raise XlsxError {
  guard part_bytes(archive, name) is Some(bytes) else {
    raise fail(name, "part not found")
  }
  parse_bytes(name, bytes)
}

///|
fn parse_bytes(
  name : String,
  bytes : BytesView,
) -> @xml.Element raise XlsxError {
  let doc = @xml.parse_bytes(bytes) catch { e => raise fail(name, "\{e}") }
  doc.root()
}

///|
/// 部品の文字。BOM を外した UTF-8 のバイト列で持ち、位置はバイトで数える。
/// WHY String にしない: シートの部品は大きく（実際のブックで 9.6MB）、UTF-16 の String にすると 2 倍の大きさを取る。
/// 位置（Span、編集の (始まり, 終わり, 文字)）は、ここから読んだ Reader の位置なので、切り出しはこの型の関数だけで行う。
priv struct Src {
  bytes : BytesView
}

///|
/// 文字列から作る。部品の一部を文字列で組み立てた所を、Reader で読み直すときに使う。
fn Src::of_string(s : StringView) -> Src {
  Src::{ bytes: @utf8.encode(s), }
}

///|
fn Src::length(self : Src) -> Int32 {
  self.bytes.length()
}

///|
/// [start, end) の文字。Reader で確かめた範囲か、check_chars で確かめた部品から切る。
fn Src::slice(self : Src, start : Int32, end : Int32) -> String {
  @xml.utf8_string(self.bytes[start:end])
}

///|
/// [start, end) を写さずに切る。位置は切った所からの数え直しになる。
fn Src::sub(self : Src, start : Int32, end : Int32) -> Src {
  Src::{ bytes: self.bytes[start:end], }
}

///|
/// from から先で pattern が始まる位置。
fn Src::find(self : Src, pattern : Bytes, from~ : Int32 = 0) -> Int32? {
  self.bytes[from:].find(pattern).map(i => from + i)
}

///|
fn Src::reader(self : Src) -> @xml.Reader {
  @xml.Reader(self.bytes)
}

///|
/// 修飾名から接頭辞を除いた名前。xlsx の部品は既定の名前空間で書かれることが多いが、
/// `x:row` のように接頭辞を付けて書くものもあるので、局所名で比べる。
fn local_name(name : StringView) -> StringView {
  match name.split_once(":") {
    Some((_, l)) => l
    None => name
  }
}

///|
/// Reader の名前（バイト列）から接頭辞を除いた名前。
fn tag_local(name : BytesView) -> BytesView {
  for i in 0..<name.length() {
    if name.unsafe_get(i) == b':' {
      return name[i + 1:]
    }
  }
  name
}

///|
fn named(e : @xml.Element, name : StringView) -> Bool {
  local_name(e.name) == name
}

///|
/// 局所名が一致する子の要素。
fn children(e : @xml.Element, name : StringView) -> Iter[@xml.Element] {
  e.elements().filter(c => named(c, name))
}

///|
fn child(e : @xml.Element, name : StringView) -> @xml.Element? {
  children(e, name).head()
}

///|
fn attr_int(
  part : String,
  e : @xml.Element,
  name : StringView,
) -> Int32? raise XlsxError {
  match e.attr(name) {
    None => None
    Some(s) =>
      Some(
        @string.parse_int(s) catch {
          _ =>
            raise fail(part, "<\{e.name} \{name}=\"\{s}\"> is not an integer")
        },
      )
  }
}

///|
fn attr_double(
  part : String,
  e : @xml.Element,
  name : StringView,
) -> Double? raise XlsxError {
  match e.attr(name) {
    None => None
    Some(s) => Some(parse_number(part, s))
  }
}

///|
fn parse_number(part : String, s : StringView) -> Double raise XlsxError {
  @string.parse_double(s) catch {
    _ => raise fail(part, "\"\{s}\" is not a number")
  }
}

///|
/// xsd:boolean。`1`、`true`、`0`、`false` のほかは断る。
fn parse_bool(part : String, s : StringView) -> Bool raise XlsxError {
  match s {
    "1" | "true" => true
    "0" | "false" => false
    _ => raise fail(part, "\"\{s}\" is not a boolean")
  }
}

///|
/// xsd:boolean の属性。無ければ dflt。
fn attr_bool(
  part : String,
  e : @xml.Element,
  name : StringView,
  dflt : Bool,
) -> Bool raise XlsxError {
  match e.attr(name) {
    Some(s) => parse_bool(part, s)
    None => dflt
  }
}

///|
/// 関係の部品の名前。`xl/workbook.xml` なら `xl/_rels/workbook.xml.rels`。
fn rels_name(part : String) -> String {
  match part.rev_split_once("/") {
    Some((dir, file)) => "\{dir}/_rels/\{file}.rels"
    None => "_rels/\{part}.rels"
  }
}

///|
/// 1つの関係。target は zip の部品の名前に直したもの（外部の参照は書かれたまま）。
priv struct Rel {
  id : String
  kind : String
  /// 部品の名前。external なら Target の値のまま（URL など）
  target : String
  /// TargetMode="External"（パッケージの外を指す）
  external : Bool
}

///|
/// 部品の関係を読む。関係の部品が無ければ空。
fn[P : PartSource] read_rels(
  archive : P,
  part : String,
) -> Array[Rel] raise XlsxError {
  let name = rels_name(part)
  guard part_bytes(archive, name) is Some(bytes) else { return [] }
  let root = parse_bytes(name, bytes)
  let base = match part.rev_split_once("/") {
    Some((dir, _)) => dir.to_owned()
    None => ""
  }
  let out = []
  for r in children(root, "Relationship") {
    guard r.attr("Id") is Some(id) && r.attr("Target") is Some(target) else {
      raise fail(name, "Relationship without Id or Target")
    }
    let kind = r.attr("Type").unwrap_or("")
    let external = r.attr("TargetMode") == Some("External")
    out.push({
      id,
      kind,
      external,
      target: if external {
        target
      } else {
        resolve_path(base, target)
      },
    })
  }
  out
}

///|
/// 関係の Target を、zip の部品の名前にする。`/xl/a.xml` は根から、`../a.xml` は上の階層から。
fn resolve_path(base : String, target : String) -> String {
  let parts : Array[String] = []
  let path = if target.has_prefix("/") {
    target.unsafe_substring(start=1, end=target.length())
  } else {
    if !base.is_empty() {
      for p in base.split("/") {
        parts.push(p.to_owned())
      }
    }
    target
  }
  for p in path.split("/") {
    match p {
      "" | "." => ()
      ".." => parts.pop() |> ignore
      _ => parts.push(p.to_owned())
    }
  }
  parts.join("/")
}

///|
/// 関係の種類の URI の最後の部分（`.../officeDocument` なら `officeDocument`）。
/// Transitional と Strict で URI の頭が違うので、最後の部分で比べる。
fn rel_kind(r : Rel) -> StringView {
  match r.kind.rev_split_once("/") {
    Some((_, k)) => k
    None => r.kind
  }
}

///|
/// 文字の値の `_xHHHH_` を文字に戻す（ECMA-376 の ST_Xstring）。
/// XML 1.0 で書けない文字（制御文字など）を、Excel はこの形で書く。`_x005F_` は `_` そのもの。
fn decode_xstring(s : String) -> String {
  guard s.contains("_x") else { return s }
  let buf = StringBuilder(capacity=s.length())
  let n = s.length()
  let mut i = 0
  while i < n {
    if i + 7 <= n && s.at(i) == '_' && s.at(i + 1) == 'x' && s.at(i + 6) == '_' {
      let mut v = 0
      let mut ok = true
      for j in (i + 2)..<(i + 6) {
        let c = s.at(j).to_int()
        let d = if c >= '0' && c <= '9' {
          c - '0'
        } else if c >= 'a' && c <= 'f' {
          c - 'a' + 10
        } else if c >= 'A' && c <= 'F' {
          c - 'A' + 10
        } else {
          ok = false
          0
        }
        v = v * 16 + d
      }
      if ok {
        buf.write_char(v.unsafe_to_char())
        i += 7
        continue
      }
    }
    buf.write_view(s.unsafe_view(start=i, end=i + 1))
    i += 1
  }
  buf.to_string()
}
