///|
/// workbook.xml の externalReferences の順に externalLink の部品を読み、外部のブックとして wb に足す（式の `[n]` は
/// n 番目）。部品は読むだけで、保存はバイト列のまま写す（解釈しない部品と同じ）。外部のブックでない参照（DDE、OLE）と
/// 読めない部品は None で足して番号を保ち、読めない部品は warnings に書く（その参照の式は #REF! になる）。
/// 根拠: ECMA-376 Part 1 の 18.14（externalLink、externalBook、sheetNames、definedNames、sheetDataSet）。
fn[P : PartSource] read_externals(
  archive : P,
  workbook_part : String,
  root : @xml.Element,
  rels : Array[Rel],
  wb : @core.Workbook,
  warnings : Array[String],
) -> Unit {
  guard child(root, "externalReferences") is Some(refs) else { return }
  for r in children(refs, "externalReference") {
    let rid = relationship_id(r)
    guard rels.search_by(x => Some(x.id) == rid) is Some(k) else {
      warnings.push(
        "an external reference of \{workbook_part} is not read: no relationship",
      )
      wb.add_external(None)
      continue
    }
    let part = rels[k].target
    let book = read_external_book(archive, part) catch {
      e => {
        warnings.push("the external link \{part} is not read: \{e}")
        None
      }
    }
    wb.add_external(book)
  }
}

///|
/// externalLink の部品の externalBook。外部のブックでなければ None。
fn[P : PartSource] read_external_book(
  archive : P,
  part : String,
) -> @core.ExternalBook? raise XlsxError {
  let root = parse_part(archive, part)
  guard child(root, "externalBook") is Some(book) else { return None }
  let sheets : Array[String] = []
  if child(book, "sheetNames") is Some(e) {
    for n in children(e, "sheetName") {
      guard n.attr("val") is Some(v) else {
        raise fail(part, "sheetName without a val")
      }
      sheets.push(v)
    }
  }
  let names : Array[@core.ExternalName] = []
  if child(book, "definedNames") is Some(e) {
    for d in children(e, "definedName") {
      guard d.attr("name") is Some(name) else {
        raise fail(part, "definedName without a name")
      }
      let text = d.attr("refersTo").unwrap_or("")
      names.push({
        name,
        sheet: attr_int(part, d, "sheetId"),
        refers_to: if text.has_prefix("=") {
          text.unsafe_substring(start=1, end=text.length())
        } else {
          text
        },
      })
    }
  }
  let cells : Array[@core.ExternalCells] = sheets.map(_ => {
    values: Map([]),
    refresh_error: false,
  })
  if child(book, "sheetDataSet") is Some(set) {
    for data in children(set, "sheetData") {
      guard attr_int(part, data, "sheetId") is Some(i) &&
        i >= 0 &&
        i < cells.length() else {
        raise fail(part, "sheetData with a sheetId outside sheetNames")
      }
      let sheet_cells : Map[@core.CellRef, @core.Value] = Map([])
      cells[i] = {
        values: sheet_cells,
        refresh_error: attr_bool(part, data, "refreshError", false),
      }
      for row in children(data, "row") {
        for c in children(row, "cell") {
          guard c.attr("r").bind(a => @core.CellRef::parse(a)) is Some(at) else {
            raise fail(part, "cell without a valid r")
          }
          sheet_cells[at] = external_value(part, c)
        }
      }
    }
  }
  Some({ sheets, names, cells, })
}

///|
/// 控えのセルの値。t は n（既定）、str、b、e。ほかの t（ECMA-376 の ST_CellType の d、s、inlineStr）は Excel が
/// 控えに書くのを見ていないので読まず、部品ごと断る。そのセルだけを空として読むと、そのセルを指す式が正しそうな値に
/// なって気づけないため。断ると外部のブックは無いものになり、指す式は #REF! で、開くときの warnings に出る。
fn external_value(
  part : String,
  c : @xml.Element,
) -> @core.Value raise XlsxError {
  let v = match child(c, "v") {
    Some(e) => e.text()
    None => return Empty
  }
  match c.attr("t").unwrap_or("n") {
    "n" => if v.is_empty() { Empty } else { Number(parse_number(part, v)) }
    "str" => Text(decode_xstring(v))
    "b" => Bool(parse_bool(part, v))
    "e" =>
      match @core.ErrorValue::from_excel(v) {
        Some(e) => Error(e)
        None => raise fail(part, "unknown error value \{v}")
      }
    t => raise fail(part, "unknown cell type t=\"\{t}\" in an external link")
  }
}
