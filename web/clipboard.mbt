///|
/// コピー、切り取り、貼り付け。
/// クリップボードには、タブ区切りの文字（text/plain）と、table の HTML（text/html。Excel と Google Sheets がセルとして受ける）を書く。
/// HTML の table の data-xcel に、xcel 同士で写すための元の場所（Clip の JSON）を入れる。
/// 貼るときに data-xcel があり、同じブックなら、元の範囲の式と書式をサーバーから読み直して写す（式は貼った位置にずらす）。
/// 無いか別のブックなら、タブ区切りの文字を、打ったときと同じに読む。
/// 切り取りの貼り付けは、元と先をサーバーの POST /api/move で 1 つの版で動かす（ほかのセルから元の範囲を指す式も先へ書き換わる）。

///|
/// コピーか切り取りをした範囲。画面は点線で囲み、data-xcel の JSON にもこの形で入れる。
/// Debug は wbtest の assert_eq だけが使うので、本体のビルドの「使っていない実装」の警告を止める。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Clip {
  /// 開いているファイルの絶対パス。同じブックかを比べる（--demo は空）
  path : String
  sheet : String
  range : Merge
  cut : Bool
  /// 切り取りを 1 回だけ貼るための番号。同じ画面で切り取った範囲かを比べる
  id : Int32
  /// コピーか切り取りをした画面（App の client）。この画面のコピーかを比べる。古い data-xcel に無ければ ""
  client : String
  /// コピーしたときのブックの版。読み直すときに base で送り、その後に番地のずれる編集があればサーバーが断る。
  /// 古い data-xcel に無ければ None（確かめずに読む）
  version : Int32?
}

///|
fn Clip::to_json(self : Clip) -> Json {
  {
    "xcel": Json::number(1),
    "path": Json::string(self.path),
    "sheet": Json::string(self.sheet),
    "range": Json::string(merge_a1(self.range)),
    "cut": Json::boolean(self.cut),
    "id": Json::number(self.id.to_double()),
    "client": Json::string(self.client),
    "version": match self.version {
      Some(v) => Json::number(v.to_double())
      None => Json::null()
    },
  }
}

///|
fn clip_of_json(j : Json) -> Clip? {
  guard j is Object(o) &&
    o.get("xcel") is Some(Number(1.0, ..)) &&
    o.get("path") is Some(String(path)) &&
    o.get("sheet") is Some(String(sheet)) &&
    o.get("range") is Some(String(a1)) &&
    @core.Range::parse(a1) is Some(r) &&
    o.get("id") is Some(Number(id, ..)) else {
    return None
  }
  Some({
    path,
    sheet,
    range: { r0: r.start.row, c0: r.start.col, r1: r.end.row, c1: r.end.col, },
    cut: o.get("cut") is Some(True),
    id: id.to_int(),
    client: match o.get("client") {
      Some(String(c)) => c
      _ => ""
    },
    version: match o.get("version") {
      Some(Number(v, ..)) if v >= 0.0 => Some(v.to_int())
      _ => None
    },
  })
}

///|
fn merge_a1(m : Merge) -> String {
  let r : @core.Range = {
    start: { row: m.r0, col: m.c0, },
    end: { row: m.r1, col: m.c1, },
  }
  r.to_a1()
}

///|
fn Merge::rows(self : Merge) -> Int32 {
  self.r1 - self.r0 + 1
}

///|
fn Merge::cols(self : Merge) -> Int32 {
  self.c1 - self.c0 + 1
}

///|
fn Merge::count(self : Merge) -> Int64 {
  self.rows().to_int64() * self.cols().to_int64()
}

///|
/// 2 つの範囲が 1 つでもセルを共にするか。
fn Merge::meets(self : Merge, other : Merge) -> Bool {
  self.r0 <= other.r1 &&
  other.r0 <= self.r1 &&
  self.c0 <= other.c1 &&
  other.c0 <= self.c1
}

///|
/// 2 つの範囲を両方含む、いちばん小さい範囲。
fn Merge::union(self : Merge, other : Merge) -> Merge {
  {
    r0: @cmp.minimum(self.r0, other.r0),
    c0: @cmp.minimum(self.c0, other.c0),
    r1: @cmp.maximum(self.r1, other.r1),
    c1: @cmp.maximum(self.c1, other.c1),
  }
}

///|
/// タブ区切りの文字。Excel と同じく、タブ、改行、" を含むセルは " で囲み、中の " は 2 つにする。行は CRLF で終える。
fn tsv_of(rows : Array[Array[String]]) -> String {
  let buf = StringBuilder()
  for row in rows {
    for j, cell in row {
      if j > 0 {
        buf.write_char('\t')
      }
      if cell.contains("\t") ||
        cell.contains("\n") ||
        cell.contains("\r") ||
        cell.contains("\"") {
        buf.write_char('"')
        buf.write_string(cell.replace_all(old="\"", new="\"\""))
        buf.write_char('"')
      } else {
        buf.write_string(cell)
      }
    }
    buf.write_string("\r\n")
  }
  buf.to_string()
}

///|
/// タブ区切りの文字を行とセルに分ける。" で始まるセルは、次の単独の " までを 1 つのセルにする（中のタブと改行を含む）。
/// 最後の改行の後は行にしない。行ごとのセルの数はそろえない。
fn parse_tsv(text : String) -> Array[Array[String]] {
  let rows : Array[Array[String]] = []
  let row : Array[String] = []
  let cell = StringBuilder()
  let chars = text.to_array()
  let n = chars.length()
  let mut i = 0
  let mut start = true
  let end_row = fn() {
    row.push(cell.to_string())
    cell.reset()
    rows.push(row.copy())
    row.clear()
  }
  while i < n {
    let ch = chars[i]
    if start && ch == '"' {
      // 囲んだセル。閉じる " の後は、タブか改行か終わりまで読み飛ばさずにそのまま足す
      i += 1
      while i < n {
        if chars[i] == '"' {
          if i + 1 < n && chars[i + 1] == '"' {
            cell.write_char('"')
            i += 2
            continue
          }
          i += 1
          break
        }
        cell.write_char(chars[i])
        i += 1
      }
      start = false
      continue
    }
    match ch {
      '\t' => {
        row.push(cell.to_string())
        cell.reset()
        start = true
      }
      '\r' if i + 1 < n && chars[i + 1] == '\n' => {
        end_row()
        start = true
        i += 1
      }
      '\n' | '\r' => {
        end_row()
        start = true
      }
      _ => {
        cell.write_char(ch)
        start = false
      }
    }
    i += 1
  }
  if !start || !row.is_empty() {
    end_row()
  }
  rows
}

///|
/// table の HTML。clip があれば data-xcel に入れる。
fn html_of(rows : Array[Array[String]], clip : Clip?) -> String {
  let buf = StringBuilder()
  buf.write_string("<meta charset=\"utf-8\"><table")
  if clip is Some(c) {
    buf.write_string(" data-xcel=\"")
    buf.write_string(html_escape(c.to_json().stringify()))
    buf.write_char('"')
  }
  buf.write_string(">")
  for row in rows {
    buf.write_string("<tr>")
    for cell in row {
      buf.write_string("<td>")
      buf.write_string(html_escape(cell))
      buf.write_string("</td>")
    }
    buf.write_string("</tr>")
  }
  buf.write_string("</table>")
  buf.to_string()
}

///|
fn html_escape(s : String) -> String {
  s
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&quot;")
}

///|
/// rows 行 cols 列の中身を選んだ範囲 sel に貼るときの範囲。sel の行と列が中身の整数倍なら sel 全体に敷き詰め（Excel と同じ）、
/// そうでなければ sel の左上から中身の大きさで貼る。
fn paste_area(rows : Int32, cols : Int32, sel : Merge) -> Merge {
  if sel.rows() % rows == 0 && sel.cols() % cols == 0 {
    sel
  } else {
    { r0: sel.r0, c0: sel.c0, r1: sel.r0 + rows - 1, c1: sel.c0 + cols - 1, }
  }
}

///|
/// 写す元の 1 つのセル。xcel 同士なら打った形と書式の番号、タブ区切りなら打った文字。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Source {
  Cell(@view.Entry, Int32)
  Typed(String)
}

///|
/// 貼る中身。origin は元の範囲の左上（式をずらす基準。タブ区切りなら使わない）。
priv struct PasteSource {
  origin : @core.CellRef
  rows : Array[Array[Source]]
  /// 書式を写すか（同じブックのときだけ。書式の番号はブックごとに違う）
  styles : Bool
  /// 式の相対参照を貼った位置へずらすか。同じブックからのコピーはずらし、ほかのアプリの文字はずらさない（打ったのと同じに読む）
  shift : Bool
}

///|
/// 貼る書き込み。area の各セルに、元の (行 % 行の数, 列 % 列の数) のセルを写す。式は貼った位置へずらし、
/// ずらせない式（読めない式）はそのまま書く。行が短いタブ区切りの欠けたセルは空にする。
fn paste_writes(
  src : PasteSource,
  area : Merge,
  date_system : @core.DateSystem,
  today~ : Int32?,
) -> Array[@view.CellWrite] {
  let rows = src.rows.length()
  let cols = src.rows.fold(init=1, (n, r) => @cmp.maximum(n, r.length()))
  let out : Array[@view.CellWrite] = []
  for r in area.r0..<=area.r1 {
    for c in area.c0..<=area.c1 {
      let i = (r - area.r0) % rows
      let j = (c - area.c0) % cols
      let at : @core.CellRef = { row: r, col: c, }
      match src.rows[i].get(j) {
        Some(Cell(entry, style)) => {
          let from : @core.CellRef = {
            row: src.origin.row + i,
            col: src.origin.col + j,
          }
          let entry : @view.Entry = match entry {
            // FIXME: 読めない式をずらさずに写している。フィル（fill.mbt の entry_at）と同じく、断って理由を出す
            Formula(f) if src.shift =>
              Formula(@formula.shift_formula(f, from, at) catch { _ => f })
            v => v
          }
          let style = if src.styles {
            Some(@view.StyleWrite::Set(style))
          } else {
            None
          }
          out.push({ at, entry, expect: None, style, kind: None, })
        }
        Some(Typed(text)) => {
          let input = @view.parse_input(text, date_system~, today~)
          out.push({
            at,
            entry: input.entry,
            expect: None,
            style: input.num_fmt.map(n => @view.StyleWrite::Typed(n)),
            kind: None,
          })
        }
        None =>
          out.push({
            at,
            entry: Value(Empty),
            expect: None,
            style: None,
            kind: None,
          })
      }
    }
  }
  out
}

///|
/// 結合の左上でない、結合の中のセルか。貼り付けはここへ書かない（左上の中身が結合の全体に見える。Excel と同じ）。
fn in_merge_body(merges : Array[Merge], at : @core.CellRef) -> Bool {
  merges
  .iter()
  .any(m => {
    at.row >= m.r0 &&
    at.row <= m.r1 &&
    at.col >= m.c0 &&
    at.col <= m.c1 &&
    !(at.row == m.r0 && at.col == m.c0)
  })
}

///|
/// 貼るときに何をするか。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum PasteKind {
  /// 同じブックの範囲を読み直して写す（式と書式）
  FromBook(Clip)
  /// タブ区切りの文字を、打ったときと同じに読む
  FromText
  /// 貼らずに帯に理由を出す
  Refuse(String)
}

///|
/// 貼る中身の data-xcel の clip、開いているファイル path、この画面でコピーか切り取りをした範囲 mine から、貼り方を決める。
/// path が空（--demo）なら、別の --demo の画面と区別できないので、同じブックと見なさずタブ区切りで貼る。
/// 切り取りは、この画面で切り取ったまま、まだ貼っていない範囲だけを貼る（Excel と同じく 1 回だけ）。
/// 貼った後に同じクリップボードを貼り直すと、空にした元の範囲を写してしまうため。
/// この画面（client）でコピーした範囲で、点線を捨てた後（番地のずれる編集か Esc。clip_after_event）は、範囲を読み直さず
/// タブ区切りで貼る。読み直すと、行が足された後なら、ずれた別のセルを写すため（コピーしたときの文字はクリップボードにある）。
/// 別の画面のコピーは、その画面の点線が残っているかを知れないので、読み直す。
fn paste_kind(
  clip : Clip?,
  path : String,
  mine : Clip?,
  client : String,
) -> PasteKind {
  match clip {
    Some(c) if path != "" && c.path == path && c.cut && mine != Some(c) =>
      Refuse(
        "切り取った範囲は 1 回だけ、切り取った画面でだけ貼れる。もう一度切り取ってから貼る",
      )
    Some(c) if path != "" &&
      c.path == path &&
      client != "" &&
      c.client == client &&
      mine != Some(c) => FromText
    Some(c) if path != "" && c.path == path => FromBook(c)
    _ => FromText
  }
}

///|
/// GET /api/range の返事の rows を、写す元のセルと表示の文字に読む。読めなければ None。
fn range_rows(j : Json) -> (Array[Array[Source]], Array[Array[String]])? {
  guard field(j, "rows") is Some(Array(rows)) else { return None }
  let cells : Array[Array[Source]] = []
  let texts : Array[Array[String]] = []
  for row in rows {
    guard row is Array(list) else { return None }
    let cs : Array[Source] = []
    let ts : Array[String] = []
    for cell in list {
      guard @view.entry_of_json(entry_fields(cell)) is Ok(entry) else {
        return None
      }
      cs.push(Cell(entry, num(field(cell, "style")).to_int()))
      ts.push(str(field(cell, "text")).unwrap_or(""))
    }
    cells.push(cs)
    texts.push(ts)
  }
  Some((cells, texts))
}

///|
/// セルの JSON から、Entry の欄（formula、value、error）だけを取り出す。
fn entry_fields(cell : Json) -> Json {
  let o : Map[String, Json] = Map([])
  if cell is Object(c) {
    for k in ["formula", "value", "error"] {
      if c.get(k) is Some(v) {
        o[k] = v
      }
    }
  }
  Json::object(o)
}

///|
/// 貼る前に断る理由。範囲がシートの外へ出る、書くセルが上限を超える、結合の一部にかかる。無ければ None。
fn paste_refusal(
  area : Merge,
  source : Int64,
  merges : Array[Merge],
) -> String? {
  if area.r1 >= @core.MAX_ROWS || area.c1 >= @core.MAX_COLS {
    return Some(
      "貼れない。シートの端を越える。左上をもっと上か左にして貼り直す",
    )
  }
  if area.count() > @view.cell_write_limit.to_int64() {
    // 敷き詰めで大きくなったなら選び方を、元が大きいならコピーの仕方を直す
    let fix = if area.count() > source {
      "貼る範囲を小さく選び直す"
    } else {
      "範囲を分けてコピーし直す"
    }
    return Some(
      "貼れない。\{group_digits(@view.cell_write_limit)} セルを超える。\{fix}",
    )
  }
  for m in merges {
    let overlaps = m.meets(area)
    let inside = m.r0 >= area.r0 &&
      m.r1 <= area.r1 &&
      m.c0 >= area.c0 &&
      m.c1 <= area.c1
    if overlaps && !inside {
      return Some(
        "貼れない。結合したセル \{merge_a1(m)} の一部にかかる。結合を解除するか、結合の全体を含めて選び直す",
      )
    }
  }
  None
}

///|
/// 切り取った範囲 c を、sheet の選んだ範囲 sel の左上へ動かす本文と、動かした先の範囲。
/// 敷き詰めず、元の大きさで動かす（Excel と同じ）。base は貼るときの版（切り取りの後の番地のずれは clip_after_event が防ぐ）。
fn move_of_cut(
  c : Clip,
  sheet : String,
  sel : Merge,
  version : Int32,
) -> (@view.MoveBody, Merge) {
  let dest : Merge = {
    r0: sel.r0,
    c0: sel.c0,
    r1: sel.r0 + c.range.r1 - c.range.r0,
    c1: sel.c0 + c.range.c1 - c.range.c0,
  }
  let body : @view.MoveBody = {
    mv: {
      from_sheet: c.sheet,
      from: {
        start: { row: c.range.r0, col: c.range.c0, },
        end: { row: c.range.r1, col: c.range.c1, },
      },
      to_sheet: sheet,
      to: { row: sel.r0, col: sel.c0, },
    },
    restore: [],
    expect: None,
    moved: None,
    base: Some(version),
    undoes: None,
  }
  (body, dest)
}

///|
/// SSE の event を受けた後の、コピーか切り取りの範囲。番地のずれる編集（行と列の挿入と削除の rows、範囲の移動の move、
/// シートの足し、名前の変更、削除の sheets）では捨てる（Excel も点線を消す）。控えた範囲は編集の前の番地なので、
/// そのまま貼ると、ずれた別のセルを写すか動かすため。値、書式、大きさ、結合、規則、コメントの変更では番地が変わらないので残す。
fn clip_after_event(clip : Clip?, kind : @view.ChangeKind) -> Clip? {
  match kind {
    Lines | Move | Sheets | Sort => None
    CellValues | Format | Fix | Size | Merge | Rules | Hidden | AutoFilter =>
      clip
  }
}
