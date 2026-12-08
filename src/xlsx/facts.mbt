///|
/// 開いたときのシートの部品から決まる、行と列の編集と範囲の移動の確かめに使うもの。
/// 部品は開いた後に変わらない（保存しても Book は開いたときの zip を持ち続ける）ので、部品ごとに 1 回だけ読む。
/// WHY 覚える: 確かめのたびにシートの部品を展開して XML を読み直すと、実際のブック（式 6000 ほど）で行の挿入 1 回の 2 割を占めた
priv struct PartFacts {
  /// 行の編集と範囲の移動で断る理由（check_sheet_movable の列でない方）。断らなければ None
  rows : XlsxError?
  /// 列の編集で断る理由
  cols : XlsxError?
  /// `<hyperlinks>` の ref。範囲の移動は、元か先の範囲に掛かれば断る
  hyperlinks : Array[@core.Range]
  /// `<extLst>` の文字。ほかのシートを指すかを、範囲の移動で調べる
  ext_lists : Array[String]
  /// シートの直下の `<sortState>` とその `<sortCondition>` の ref（フィルターの外の並べ替えの状態）。行と列の編集は
  /// 割る帯の編集を、範囲の移動は元か先の範囲に掛かる移動を断る
  sort_state_refs : Array[@core.Range]
  /// 表、メモ、図の開いたときの位置。読めなければ断る理由（rows と cols にも入る）
  placed : Result[Placed, XlsxError]
}

///|
/// 部品の確かめの結果（PartFacts）と、シートの外の部品がシートを指すか（check_outside_names）の控え。
priv struct Facts {
  parts : Map[String, PartFacts]
  /// シートの部品ごとの、範囲の移動の後の行と列の編集の確かめに使うシート（Book::check_replayed）
  replayed : Map[String, ReplayedSheet]
  /// 開いたときのシートの名前ごとに、シートの外の部品（グラフ、ピボットのキャッシュ、表）がそのシートを指すときの断る理由
  outside : Map[String, XlsxError?]
}

///|
fn Facts::new() -> Facts {
  { parts: Map([]), outside: Map([]), replayed: Map([]), }
}

///|
/// ハイパーリンクの ref を、開いたときからの行の編集 lines を当てた今の番地にした一覧（消えたものは除く）。
/// ref は開いたときの番地なので、今の番地の範囲と比べるときはこれを通す。
fn PartFacts::hyperlinks_now(
  self : PartFacts,
  lines : Array[@core.LineEdit],
) -> Array[@core.Range] {
  self.hyperlinks.filter_map(r => map_range(lines, r))
}

///|
/// シートの直下の sortState と sortCondition の ref を、開いたときからの行の編集 lines を当てた今の番地にした一覧。
fn PartFacts::sort_state_now(
  self : PartFacts,
  lines : Array[@core.LineEdit],
) -> Array[@core.Range] {
  self.sort_state_refs.filter_map(r => map_range(lines, r))
}

///|
/// シートの部品の PartFacts。初めて聞かれたときに部品を読み、覚える。
fn Book::part_facts(
  self : Book,
  archive : Overlay,
  part : String,
) -> PartFacts raise XlsxError {
  if self.facts.parts.get(part) is Some(f) {
    return f
  }
  let (_, src) = part_text(archive, part)
  let top = top_level(part, src)
  let refused = (cols : Bool) => {
    refusal(() => check_sheet_movable(part, src, top, true, cols, []))
  }
  let slice = (s : Span) => src.slice(s.start, s.end)
  let hyperlinks = []
  let ext_lists = []
  let sort_state_refs = []
  // ref の読めない sortState は、保存の shift_sort_state が断るので、確かめでも同じに断る。rows に入れるので、範囲の
  // 移動と並べ替えも断る（並べ替えは sortState を書き直さないが、決まりに合わない部品なので広く断る）
  let mut sort_refused : XlsxError? = None
  for c in top.children {
    match c.worksheet() {
      Some(Hyperlinks) => hyperlinks.append(attr_refs(slice(c.span)))
      Some(ExtLst) => ext_lists.push(slice(c.span))
      Some(SortState) => {
        let e = element_of(part, slice(c.span))
        for el in [e, ..e.elements().filter(x => named(x, "sortCondition"))] {
          match el.attr("ref").bind(x => @core.Range::parse(x)) {
            Some(r) => sort_state_refs.push(r)
            None =>
              sort_refused = Some(
                fail(part, "<sortState> has an element without a readable ref"),
              )
          }
        }
      }
      _ => ()
    }
  }
  let placed : Result[Placed, XlsxError] = Ok(
    read_placed(archive, part, src, top, self.parts.tables),
  ) catch {
    e => Err(e)
  }
  let (rows, cols) = match (placed, sort_refused) {
    (Err(e), _) | (Ok(_), Some(e)) => (Some(e), Some(e))
    (Ok(_), None) => (refused(false), refused(true))
  }
  let f = { rows, cols, hyperlinks, ext_lists, sort_state_refs, placed, }
  self.facts.parts[part] = f
  f
}

///|
/// シートの外の部品が、開いたときの名前 names のどれかのシートを指せば断る。名前ごとに 1 回だけ調べる。
fn Book::check_outside(
  self : Book,
  archive : Overlay,
  names : Array[String],
) -> Unit raise XlsxError {
  for n in names {
    let refused = match self.facts.outside.get(n) {
      Some(r) => r
      None => {
        let r = refusal(() => check_outside_names(archive, [n]))
        self.facts.outside[n] = r
        r
      }
    }
    if refused is Some(e) {
      raise e
    }
  }
}

///|
/// 確かめを走らせ、断られたらその理由。
fn refusal(check : () -> Unit raise XlsxError) -> XlsxError? {
  check() catch {
    e => return Some(e)
  }
  None
}
