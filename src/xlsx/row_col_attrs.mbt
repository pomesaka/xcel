///|
/// 行（<row>）と列（<col>）の属性の書き方。

///|
/// 属性の組の並び。組は (属性の名前, 値) の並びで、None の値は「書かない（あれば外す）」。
/// 組の数と並びは、作る関数（row_info_attrs、col_attrs）ごとに情報によらず同じ。changed_attrs が添字で突き合わせるので、
/// 組を条件で抜かず、無い値は None で持つ
type AttrGroups = Array[Array[(String, String?)]]

///|
/// 属性の組の並び before から after への違い。違う組だけを、組の属性を全部そろえて返す（組は row_info_attrs、col_attrs）。
fn changed_attrs(
  before : AttrGroups,
  after : AttrGroups,
) -> Array[(String, String?)] {
  guard before.length() == after.length() else {
    abort(
      "changed_attrs: 組の数が違う（\{before.length()} と \{after.length()}）",
    )
  }
  let out = []
  for i, group in after {
    if before[i] != group {
      out.append(group)
    }
  }
  out
}

///|
/// 属性の組を、開きタグに書く文字（先頭に空白）にする。
fn attrs_text(groups : AttrGroups) -> String {
  let buf = StringBuilder()
  for group in groups {
    for a in group {
      if a.1 is Some(v) {
        buf.write_string(" \{a.0}=\"\{v}\"")
      }
    }
  }
  buf.to_string()
}

///|
/// 行の情報の属性（r と spans のほか）を、モデルの欄ごとの組で並べたもの。情報の無い行は、どの属性も持たない。
/// ht と customHeight、s と customFormat は組。印だけを比べると、高さや書式を変えたときに印を書き落とす
fn row_info_attrs(info : @core.RowInfo?) -> AttrGroups {
  let i = info.unwrap_or(@core.plain_row_info)
  [
    [
      ("s", i.style.map(n => n.to_string())),
      ("customFormat", i.style.map(_ => "1")),
    ],
    [
      ("ht", i.height.map(h => number_text_plain(h.points()))),
      (
        "customHeight",
        if i.height is Some(Custom(_)) {
          Some("1")
        } else {
          None
        },
      ),
    ],
    [("hidden", if i.hidden { Some("1") } else { None })],
    [
      (
        "outlineLevel",
        if i.outline_level > 0 {
          Some(i.outline_level.to_string())
        } else {
          None
        },
      ),
    ],
    [("collapsed", if i.collapsed { Some("1") } else { None })],
  ]
}

///|
/// 列の情報の属性を、モデルの欄ごとの組で並べたもの。幅の無い列は width を省く（CT_Col で省ける属性）。
/// width と customWidth は組。モデルは customWidth を持たないので、1 つずつ比べると幅を変えたときに印を書き落とす
fn col_attrs(c : @core.ColumnInfo) -> AttrGroups {
  [
    [("min", Some((c.min + 1).to_string()))],
    [("max", Some((c.max + 1).to_string()))],
    [
      ("width", c.width.map(number_text_plain)),
      ("customWidth", c.width.map(_ => "1")),
    ],
    [("style", c.style.map(n => n.to_string()))],
    [("hidden", if c.hidden { Some("1") } else { None })],
    [
      (
        "outlineLevel",
        if c.outline_level > 0 {
          Some(c.outline_level.to_string())
        } else {
          None
        },
      ),
    ],
    [("collapsed", if c.collapsed { Some("1") } else { None })],
  ]
}

///|
/// 新しい `<row>` の属性の文字（先頭に空白）。
fn row_attrs(row : Int32, info : @core.RowInfo?) -> String {
  " r=\"\{row + 1}\"" + attrs_text(row_info_attrs(info))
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
/// 各 `<col>` は、元の `<col>` のうちその範囲の始まりを含むものを写し、今の情報と違う属性の組だけを替える。
/// 元の `<col>` の無い列は、今の情報から新しく描く。
fn cols_rewrite(
  part : String,
  layout : SheetSource,
  all : Array[TextEdit],
  cols : Array[@core.ColumnInfo],
) -> Unit raise XlsxError {
  let src = layout.src
  let top = layout.top(part)
  let p = layout.prefix
  // 元にする <cols> の文字（無いか、行と列の編集が消していれば None）と、置き換える位置
  let (start, end, base) = match top.worksheet_child(Cols) {
    Some(i) => {
      let span = top.children[i].span
      (span.start, span.end, take_child_text(src, all, span))
    }
    None => {
      // sheetData は CT_Worksheet で必須。無い部品は決まりに合わないので、cols を足す位置を決めずに断る
      guard top.worksheet_child(SheetData) is Some(_) else {
        raise fail(part, "no sheetData")
      }
      let at = worksheet_insert_at(part, top, Cols)
      (at, at, None)
    }
  }
  let sources = match base {
    None => []
    Some(text) =>
      element_of(part, text)
      .elements()
      .filter(c => local_name(c.name) == "col")
      .collect()
  }
  let infos = sources.map(c => read_col(part, c))
  let out = StringBuilder()
  for c in cols {
    match infos.search_by(i => i.min <= c.min && c.min <= i.max) {
      Some(k) => {
        let e = element_of(part, sources[k].to_string())
        // 列の削除を元に戻すと、足し直した列が左の列から写した書式とグループを、消した列のものに戻す。
        // 書式のある列を既定の幅に戻すと、width の無い <col> になる
        // FIXME: Excel が width の無い <col> をシートの既定の幅で描くかは、実機で確かめていない
        for a in changed_attrs(col_attrs(infos[k]), col_attrs(c)) {
          match a.1 {
            Some(v) => set_attr(part, e, a.0, v)
            None => e.remove_attr(a.0) |> ignore
          }
        }
        out.write_string(e.to_string())
      }
      None => out.write_string("<\{p}col\{attrs_text(col_attrs(c))}/>")
    }
  }
  let text = if cols.is_empty() {
    ""
  } else {
    "<\{p}cols>" + out.to_string() + "</\{p}cols>"
  }
  all.push({ start, end, text, })
}
