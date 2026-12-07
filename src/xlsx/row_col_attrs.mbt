///|
/// 行（<row>）と列（<col>）の属性の書き方。

///|
/// 新しく足す行の開始タグの属性。行の情報（高さ、隠す、書式、グループ）を写す。
fn row_attrs(row : Int32, info : @core.RowInfo?) -> String {
  let buf = StringBuilder()
  buf.write_string(" r=\"\{row + 1}\"")
  guard info is Some(i) else { return buf.to_string() }
  if i.style is Some(s) {
    buf.write_string(" s=\"\{s}\" customFormat=\"1\"")
  }
  match i.height {
    Some(Custom(h)) =>
      buf.write_string(" ht=\"\{number_text_plain(h)}\" customHeight=\"1\"")
    Some(Fitted(h)) => buf.write_string(" ht=\"\{number_text_plain(h)}\"")
    None => ()
  }
  if i.hidden {
    buf.write_string(" hidden=\"1\"")
  }
  if i.outline_level > 0 {
    buf.write_string(" outlineLevel=\"\{i.outline_level}\"")
  }
  if i.collapsed {
    buf.write_string(" collapsed=\"1\"")
  }
  buf.to_string()
}

///|
/// 高さのような数を、整数なら小数点なしで書く。
fn number_text_plain(x : Double) -> String {
  if x == x.floor() && x.abs() < 1.0e15 {
    x.to_int64().to_string()
  } else {
    x.to_string()
  }
}

///|
/// `<cols>` を、今の列の情報 cols に書き直す編集を all に入れる。行と列の編集で part_edits が `<cols>` を書き直していれば、
/// その文字を元にする（all のその編集を置き換える）。
/// 各 `<col>` は、元の `<col>` のうちその範囲の始まりを含むものを写し、範囲と幅と隠れだけを替える。元の `<col>` と幅と隠れのほか
/// （書式、グループ）が違う範囲と、元の `<col>` の無い列で幅と隠れのほかを持つ範囲は書けないので断る。
fn cols_rewrite(
  part : String,
  layout : SheetLayout,
  all : Array[(Int32, Int32, String)],
  cols : Array[@core.ColumnInfo],
) -> Unit raise XlsxError {
  let src = layout.src
  let top = top_level(part, src)
  let p = layout.prefix
  // 元にする <cols> の文字と、置き換える位置
  let (start, end, base) = match top.children.search_by(c => c.name == "cols") {
    Some(i) => {
      let span = top.children[i].span
      let text = match
        all.search_by(e => e.0 == span.start && e.1 == span.end) {
        Some(j) => all.remove(j).2
        None => src.slice(span.start, span.end)
      }
      (span.start, span.end, text)
    }
    None => {
      // CT_Worksheet で cols は sheetData の直前
      guard top.children.search_by(c => c.name == "sheetData") is Some(i) else {
        raise fail(part, "no sheetData")
      }
      let at = top.children[i].span.start
      (at, at, "")
    }
  }
  let sources = if base == "" {
    []
  } else {
    element_of(part, base)
    .elements()
    .filter(c => local_name(c.name) == "col")
    .collect()
  }
  let infos = sources.map(c => read_col(part, c))
  let out = StringBuilder()
  for c in cols {
    match infos.search_by(i => i.min <= c.min && c.min <= i.max) {
      Some(k) => {
        let src_info = infos[k]
        let e = element_of(part, sources[k].to_string())
        // 書式とグループ。列の削除を元に戻すと、足し直した列が左の列から写した書式とグループを、消した列のものに戻す
        if c.style != src_info.style {
          match c.style {
            Some(n) => set_attr(part, e, "style", n.to_string())
            None => e.remove_attr("style") |> ignore
          }
        }
        if c.outline_level != src_info.outline_level {
          if c.outline_level > 0 {
            set_attr(part, e, "outlineLevel", c.outline_level.to_string())
          } else {
            e.remove_attr("outlineLevel") |> ignore
          }
        }
        if c.collapsed != src_info.collapsed {
          if c.collapsed {
            set_attr(part, e, "collapsed", "1")
          } else {
            e.remove_attr("collapsed") |> ignore
          }
        }
        set_attr(part, e, "min", (c.min + 1).to_string())
        set_attr(part, e, "max", (c.max + 1).to_string())
        if c.width != src_info.width {
          match c.width {
            Some(w) => {
              set_attr(part, e, "width", number_text_plain(w))
              set_attr(part, e, "customWidth", "1")
            }
            // 書式のある列を既定の幅に戻すと、width の無い <col> になる。ECMA-376 の CT_Col で width は省ける属性。
            // FIXME: Excel がこの <col> をシートの既定の幅で描くかは、実機で確かめていない
            None => {
              e.remove_attr("width") |> ignore
              e.remove_attr("customWidth") |> ignore
            }
          }
        }
        if c.hidden != src_info.hidden {
          if c.hidden {
            set_attr(part, e, "hidden", "1")
          } else {
            e.remove_attr("hidden") |> ignore
          }
        }
        out.write_string(e.to_string())
      }
      None => {
        // 幅の無い隠れた列は width を省く（省ける属性）
        let width = match c.width {
          Some(w) => " width=\"\{number_text_plain(w)}\" customWidth=\"1\""
          None => ""
        }
        let style = match c.style {
          Some(n) => " style=\"\{n}\""
          None => ""
        }
        let hidden = if c.hidden { " hidden=\"1\"" } else { "" }
        let level = if c.outline_level > 0 {
          " outlineLevel=\"\{c.outline_level}\""
        } else {
          ""
        }
        let collapsed = if c.collapsed { " collapsed=\"1\"" } else { "" }
        out.write_string(
          "<\{p}col min=\"\{c.min + 1}\" max=\"\{c.max + 1}\"\{width}\{style}\{hidden}\{level}\{collapsed}/>",
        )
      }
    }
  }
  let text = if cols.is_empty() {
    ""
  } else {
    "<\{p}cols>" + out.to_string() + "</\{p}cols>"
  }
  all.push((start, end, text))
}
