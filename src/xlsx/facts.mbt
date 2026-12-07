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
  for c in top.children {
    match c.worksheet() {
      Some(Hyperlinks) => hyperlinks.append(attr_refs(slice(c.span)))
      Some(ExtLst) => ext_lists.push(slice(c.span))
      _ => ()
    }
  }
  let placed : Result[Placed, XlsxError] = Ok(
    read_placed(archive, part, src, top, self.parts.tables),
  ) catch {
    e => Err(e)
  }
  let (rows, cols) = match placed {
    Ok(_) => (refused(false), refused(true))
    Err(e) => (Some(e), Some(e))
  }
  let f = { rows, cols, hyperlinks, ext_lists, placed, }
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
