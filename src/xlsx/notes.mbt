///|
/// シートのメモ（xl/comments）とスレッドのコメント（xl/threadedComments、書いた人は xl/persons）を読み、
/// セルの note に写す。読むだけで、保存はこれを書かない（位置は placed.mbt が部品の中で当て直す）。
/// 同じセルに両方あれば、スレッドを写す。Excel はスレッドのコメントに、古い Excel 向けの写しのメモも置くため。
/// 読むだけの写しなので、ref の無い項目と、親の無い返信は飛ばす（ブックを開けなくしない）。位置の当て直しで
/// 読めない形は、今までどおり placed.mbt が断る。

///|
fn[P : PartSource] read_cell_notes(
  archive : P,
  part : String,
  draft : @core.SheetDraft,
) -> Unit raise XlsxError {
  let rels = read_rels(archive, part)
  let notes : Map[@core.CellRef, @core.Note] = Map([])
  for r in rels {
    if rel_kind(r) == "comments" {
      for at, n in read_memos(archive, r.target) {
        notes[at] = n
      }
    }
  }
  let threads = rels.filter(r => rel_kind(r) == "threadedComment")
  let persons = if threads.is_empty() { Map([]) } else { read_persons(archive) }
  for r in threads {
    if rel_kind(r) == "threadedComment" {
      for at, n in read_threads(archive, r.target, persons) {
        notes[at] = n
      }
    }
  }
  for at, n in notes {
    let cell = match draft.sheet().get(at) {
      Some(c) => c.with_note(Some(n))
      None => @core.Cell::new(Empty, note=n)
    }
    model(part, draft.set(at, cell))
  }
}

///|
/// xl/comments の部品のメモ。番地ごとに、書いた人（authors の authorId 番目）と本文。
fn[P : PartSource] read_memos(
  archive : P,
  name : String,
) -> Map[@core.CellRef, @core.Note] raise XlsxError {
  let root = parse_part(archive, name)
  let authors = match child(root, "authors") {
    Some(a) =>
      children(a, "author").map(e => decode_xstring(e.text())).to_array()
    None => []
  }
  let out : Map[@core.CellRef, @core.Note] = Map([])
  guard child(root, "commentList") is Some(list) else { return out }
  for c in children(list, "comment") {
    guard c.attr("ref") is Some(r) && @core.Range::parse(r) is Some(at) else {
      continue
    }
    let author = c
      .attr("authorId")
      .bind(s => Some(@string.parse_int(s)) catch { _ => None })
      .bind(i => authors.get(i))
      .unwrap_or("")
    let text = child(c, "text").map(rich_text).unwrap_or("")
    out[at.start] = Memo({ author, at: None, text, })
  }
  out
}

///|
/// xl/threadedComments の部品のスレッド。parentId の無い書き込みを先頭に、その返信を書いた順に並べる。
fn[P : PartSource] read_threads(
  archive : P,
  name : String,
  persons : Map[String, String],
) -> Map[@core.CellRef, @core.Note] raise XlsxError {
  let root = parse_part(archive, name)
  // 番地ごとの (id, parentId, 書き込み)
  let heads : Map[String, (@core.CellRef, Array[@core.NoteEntry])] = Map([])
  let order : Array[String] = []
  let replies : Array[(String, @core.NoteEntry)] = []
  for c in children(root, "threadedComment") {
    guard c.attr("ref") is Some(r) && @core.Range::parse(r) is Some(at) else {
      continue
    }
    let entry : @core.NoteEntry = {
      author: c.attr("personId").bind(p => persons.get(p)).unwrap_or(""),
      at: c.attr("dT"),
      text: child(c, "text").map(e => decode_xstring(e.text())).unwrap_or(""),
    }
    match c.attr("parentId") {
      Some(parent) => replies.push((parent, entry))
      None => {
        let id = c.attr("id").unwrap_or(r)
        heads[id] = (at.start, [entry])
        order.push(id)
      }
    }
  }
  for p in replies {
    if heads.get(p.0) is Some((_, list)) {
      list.push(p.1)
    }
  }
  let out : Map[@core.CellRef, @core.Note] = Map([])
  for id in order {
    if heads.get(id) is Some((at, list)) {
      out[at] = Thread(list)
    }
  }
  out
}

///|
/// xl/persons の部品の、id から表示名への表。部品はブックの関係（person）から引く。無ければ空。
fn[P : PartSource] read_persons(
  archive : P,
) -> Map[String, String] raise XlsxError {
  let out : Map[String, String] = Map([])
  let book = read_rels(archive, "").filter(r => rel_kind(r) == "officeDocument")
  guard book is [b, ..] else { return out }
  for r in read_rels(archive, b.target) {
    if rel_kind(r) == "person" {
      let root = parse_part(archive, r.target)
      for p in children(root, "person") {
        if p.attr("id") is Some(id) {
          out[id] = decode_xstring(p.attr("displayName").unwrap_or(""))
        }
      }
    }
  }
  out
}
