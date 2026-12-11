///|
/// シートのハイパーリンク（`<hyperlinks>` の部品）を、今の範囲と行き先で読む。
/// モデルに持たず、保存と同じ当て直し（開いたときの部品に、記録した行の編集とシートの名前の変更を当てる）から導く。
/// WHY NOT モデルに範囲を持つ: 行と列の編集、範囲の移動、並べ替え、シートの編集と元に戻すの全部に、範囲と行き先を
/// 動かす処理が要り、保存の当て直し（lines.mbt の hyperlinks_edit と hyperlink_renames）と同じ規則を 2 か所に持つことになる。
/// 範囲の移動、並べ替え、ハイパーリンクに掛かる行と列の削除は保存で書き戻せないので断っており（moves.mbt、sort.mbt、
/// line_check.mbt）、今の位置は記録した行の編集だけで決まる。

///|
/// 今のシートのハイパーリンク 1 つ。range は `<hyperlink ref>` の範囲のまま（各セルに広げない）。
#derive(Eq, Debug)
pub(all) struct Hyperlink {
  range : @core.Range
  /// 行き先。関係の Target（外の URL か相対パス）と location（ブックの中の `Sheet2!A1`）を、両方あれば `Target#location`、
  /// location だけなら `#location` にした文字。開いてよいかは読む側が @view.link_target で決める
  target : String
}

///|
/// シートの部品の `<hyperlink>` 1 つ。開いたときのもの。
priv struct PartLink {
  at : @core.Range
  /// 関係の id（r:id）が指す Target。無いか、関係が見つからなければ None
  url : String?
  /// ブックの中の行き先（`#` は付かない）
  location : String?
}

///|
/// `<hyperlinks>` の文字から、ハイパーリンクを読む。ref の読めないものは除く（保存の hyperlinks_edit は断るので、保存までは届かない）。
/// rels は、シートの部品の関係。
fn part_links(
  part : String,
  text : String,
  rels : Array[Rel],
) -> Array[PartLink] raise XlsxError {
  let e = element_of(part, text)
  let out = []
  for h in children(e, "hyperlink") {
    guard h.attr("ref").bind(x => @core.Range::parse(x)) is Some(at) else {
      continue
    }
    let url = rel_id(element_attrs(h)).bind(id => {
      rels.search_by(r => r.id == id).map(i => rels[i].target)
    })
    out.push({ at, url, location: h.attr("location"), })
  }
  out
}

///|
/// 行き先の文字。Target も location も無ければ None。
fn PartLink::target(
  self : PartLink,
  renames : Array[(String, String?)],
) -> String? {
  let location = self.location.map(l => renamed_location(l, renames))
  match (self.url, location) {
    (Some(u), Some(l)) => Some("\{u}#\{l}")
    (Some(u), None) => Some(u)
    (None, Some(l)) => Some("#\{l}")
    (None, None) => None
  }
}

///|
/// location（`Sheet2!A1`）に、シートの名前の変更と削除（その時点の名前, 新しい名前。消したら None）を当てた順に当てる。
/// 消したシートを指す location は、Excel と同じく行き先の無いリンクとして元のまま残し、後の名前の変更（消した名前を
/// 別のシートに付ける）でも書き換えない（未検証）。
/// FIXME: Excel がシートの名前の変更でハイパーリンクの行き先を書き換えるかは、実機で確かめていない
fn renamed_location(loc : String, renames : Array[(String, String?)]) -> String {
  let mut now = loc
  for r in renames {
    match r.1 {
      None => if @formula.refers_to_sheet(now, r.0) { return loc }
      Some(to) =>
        if @formula.sheet_rename_rewrite(r.0, to)(now, "", 0, 0) is Some(t) {
          now = t
        }
    }
  }
  now
}

///|
/// 今のシート sheet のハイパーリンク。足したシート（開いたときに無かったシート）とグラフのシートは空。
/// 開いたときの部品は 1 回だけ読んで覚える（Book::part_facts）。
pub fn Book::hyperlinks(
  self : Book,
  sheet : String,
) -> Array[Hyperlink] raise XlsxError {
  let history = sheet_history(self)
  guard self.workbook.sheet_index(sheet) is Some(i) &&
    history.origins[i] is Some(k) &&
    self.parts.sheets.get(k) is Some(Some(part)) else {
    return []
  }
  let facts = self.part_facts(Overlay::new(self.zip), part)
  if facts.hyperlinks.is_empty() {
    return []
  }
  let lines = moves_of(history.lines, self.parts.sheet_names[k].0)
  let renames = history.renames()
  facts.hyperlinks.filter_map(h => {
    guard map_range(lines, h.at) is Some(range) &&
      h.target(renames) is Some(target) else {
      return None
    }
    Some({ range, target, })
  })
}
