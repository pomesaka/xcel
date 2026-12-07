///|
/// オートフィルターの ▼ のメニューの、DOM に触れない決まり。今の条件は /api/sheet の filter（@view.filter_to_json の形）で受け、
/// 1 列を直したフィルター全体を POST /api/autofilter に base 付きで送る（@view.AutoFilterBody）。
/// xcel の解釈しない条件（kept）の列があるフィルターには、サーバーが条件を当て直させない（409）ので、どの列の ▼ も押せなくする。

///|
/// 画面が持つシートのオートフィルター。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum SheetFilter {
  /// 条件を直せる
  Editable(@core.AutoFilter)
  /// 解釈しない条件の列（kept。範囲の左の列から 0 で数えた位置）があり、条件を直せない。conditioned は条件のある列
  Locked(
    range~ : @core.Range,
    kept~ : Array[Int32],
    conditioned~ : Array[Int32],
  )
}

///|
/// /api/sheet の filter を読む。null か、読めない形なら None。
fn sheet_filter_of_json(j : Json) -> SheetFilter? {
  guard j is Object(o) &&
    o.get("range") is Some(String(text)) &&
    @core.Range::parse(text) is Some(range) &&
    o.get("columns") is Some(Array(cols)) else {
    return None
  }
  let kept = []
  let conditioned = []
  for c in cols {
    guard field(c, "col") is Some(String(letters)) &&
      @core.CellRef::parse(letters + "1") is Some(at) else {
      return None
    }
    let i = at.col - range.start.col
    conditioned.push(i)
    if field(c, "kept") is Some(True) {
      kept.push(i)
    }
  }
  if !kept.is_empty() {
    return Some(Locked(range~, kept~, conditioned~))
  }
  match @view.parse_filter(j, None, allow_kept=false) {
    Ok(Some(f)) => Some(Editable(f))
    _ => None
  }
}

///|
fn SheetFilter::range(self : SheetFilter) -> @core.Range {
  match self {
    Editable(f) => f.range
    Locked(range~, ..) => range
  }
}

///|
/// ▼ の見た目。i は範囲の左の列から 0 で数えた位置。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum FilterButton {
  /// 条件の無い列
  Plain
  /// 条件のある列（Excel は漏斗の印にする）
  Filtered
  /// 押せない（解釈しない条件の列か、それを持つフィルターの列）
  Disabled
}

///|
fn SheetFilter::button(self : SheetFilter, i : Int32) -> FilterButton {
  match self {
    Editable(f) =>
      if f.columns.iter().any(c => c.col == i) {
        Filtered
      } else {
        Plain
      }
    Locked(..) => Disabled
  }
}

///|
/// 見出しのセル（格子の左上からの x、y、幅、高さ）の中の ▼ の四角。右下に寄せ、セルが小さければ縮める。
fn filter_button_rect(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> (Double, Double, Double, Double) {
  let size = @cmp.minimum(16.0, @cmp.minimum(w, h) - 2.0)
  (x + w - size - 1.0, y + h - size - 1.0, size, size)
}

///|
/// 値の一覧の 1 行。text は表示の文字（比べるのは大文字と小文字を区別しない。サーバーと同じ）。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct FilterChoice {
  text : String
  checked : Bool
}

///|
/// 列のセルの表示の文字（見出しの次の行から範囲の最後まで。隠れた行も入れる）から、値の一覧と空白の有無を作る。
/// 同じ文字（大文字と小文字は区別しない）は 1 つにし、最初に出た綴りで出す。並びは辞書順（lexical_compare）。
/// 今の条件 current が Values なら、一覧に入るものだけに印を付け、条件が無ければ全部に付ける。
/// FIXME: Excel は数を数の大きさの順に、日付を年と月のまとまりで並べる。今は表示の文字の辞書順
fn filter_choices(
  texts : Array[String],
  current : @core.FilterCriterion?,
) -> (Array[FilterChoice], FilterChoice?) {
  let seen : Map[String, String] = Map([])
  let order = []
  let mut has_blank = false
  for t in texts {
    if t == "" {
      has_blank = true
      continue
    }
    let k = t.to_lower()
    if !seen.contains(k) {
      seen[k] = t
      order.push(t)
    }
  }
  order.sort_by((a, b) => a.to_lower().lexical_compare(b.to_lower()))
  let (picked, blank) = match current {
    Some(Values(values~, blank~)) =>
      (Some(values.map(v => v.to_lower())), blank)
    _ => (None, true)
  }
  let choices = order.map(t => {
    text: t,
    checked: match picked {
      Some(list) => list.contains(t.to_lower())
      None => true
    },
  })
  (choices, if has_blank { Some({ text: "", checked: blank, }) } else { None })
}

///|
/// 一覧の印から列の条件を作る。全部に印があれば None（条件を外す）。どれにも印が無ければ Err（サーバーも断る）。
fn criterion_of_choices(
  choices : Array[FilterChoice],
  blank : FilterChoice?,
) -> Result[@core.FilterCriterion?, String] {
  let values = choices.filter(c => c.checked).map(c => c.text)
  let blank_on = blank.map(b => b.checked).unwrap_or(false)
  if values.length() == choices.length() &&
    blank.map(b => b.checked).unwrap_or(true) {
    return Ok(None)
  }
  if values.is_empty() && !blank_on {
    return Err("見せる値を 1 つ以上選ぶ")
  }
  Ok(Some(Values(values~, blank=blank_on)))
}

///|
/// 比べる条件から列の条件を作る。value の空の条件は入れない。1 つも無ければ Err。
fn criterion_of_conds(
  conds : Array[@core.FilterCond],
  all : Bool,
) -> Result[@core.FilterCriterion?, String] {
  let used = conds.filter(c => c.value != "")
  guard !used.is_empty() else { return Err("比べる値を書く") }
  Ok(Some(Custom(all~, conds=used)))
}

///|
/// f の列 i（範囲の左から 0）の条件を criterion に替えたフィルター。None は条件を外す。列の順は保つ。
fn with_column(
  f : @core.AutoFilter,
  i : Int32,
  criterion : @core.FilterCriterion?,
) -> @core.AutoFilter {
  let columns = f.columns.filter(c => c.col != i)
  match criterion {
    Some(cr) => columns.push({ col: i, criterion: cr, })
    None => ()
  }
  columns.sort_by((a, b) => a.col.compare(b.col))
  { ..f, columns, }
}

///|
/// POST /api/autofilter の返事から、元に戻す本文（返事の before に sheet を足す）を作る。読めなければ None。
fn filter_undo_of_reply(reply : Json) -> Json? {
  guard field(reply, "sheet") is Some(String(sheet)) &&
    field(reply, "before") is Some(Object(before)) else {
    return None
  }
  let o = before.copy()
  o["sheet"] = Json::string(sheet)
  Some(Json::object(o))
}

///|
/// open_filter_menu に渡す JSON。current は列の今の条件。比べる条件の欄は、今の条件が Custom ならその値で埋める。
fn filter_menu_json(
  title : String,
  current : @core.FilterCriterion?,
  choices : Array[FilterChoice],
  blank : FilterChoice?,
) -> Json {
  let (kind, all, conds) = match current {
    Some(Custom(all~, conds~)) => ("custom", all, conds)
    _ => ("values", true, [])
  }
  let cond = (i : Int32) => {
    match conds.get(i) {
      Some(c) => [Json::string(c.op.name()), Json::string(c.value)]
      None => [Json::string("greaterThanOrEqual"), Json::string("")]
    }
  }
  {
    "title": Json::string(title),
    "kind": Json::string(kind),
    "choices": Json::array(
      choices.map(c => {
        Json::object({
          "text": Json::string(c.text),
          "checked": Json::boolean(c.checked),
        })
      }),
    ),
    "blank": match blank {
      Some(b) => Json::object({ "checked": Json::boolean(b.checked) })
      None => Json::null()
    },
    "all": Json::boolean(all),
    "conds": Json::array([Json::array(cond(0)), Json::array(cond(1))]),
  }
}

///|
/// メニューの OK（setup_filter_menu の form の JSON）から列の条件を作る。choices と blank は開いたときに出した一覧。
fn criterion_of_form(
  form : Json,
  choices : Array[FilterChoice],
  blank : FilterChoice?,
) -> Result[@core.FilterCriterion?, String] {
  match field(form, "kind") {
    Some(String("custom")) => {
      guard field(form, "conds") is Some(Array(items)) else {
        return Err("比べる条件が読めない")
      }
      let conds : Array[@core.FilterCond] = []
      for it in items {
        guard it is Array([String(op_name), String(value)]) &&
          @core.CmpOp::parse(op_name) is Some(op) else {
          return Err("比べる条件が読めない")
        }
        conds.push({ op, value: value.trim().to_owned(), })
      }
      criterion_of_conds(conds, field(form, "all") is Some(True))
    }
    _ => {
      guard field(form, "checked") is Some(Array(checked)) &&
        checked.length() == choices.length() else {
        return Err("値の一覧が読めない")
      }
      let picked = choices.mapi((i, c) => { ..c, checked: checked[i] is True, })
      let b = blank.map(b => {
        ..b,
        checked: field(form, "blank") is Some(True),
      })
      criterion_of_choices(picked, b)
    }
  }
}

///|
/// 帯の「フィルター」と ⌘⇧L で何をするか。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum FilterToggle {
  /// この範囲に条件の無いフィルターを付ける
  Add(@core.Range)
  /// 1 つのセルを選んでいる。そのセル（行, 列）から値の続く範囲をサーバー（GET /api/region）に聞いて付ける
  /// within は、行か列を丸ごと選んだときの選んだ範囲。聞いた範囲をその中に絞る（シートの終わりまで付けない）
  AskRegion(Int32, Int32, within~ : @core.Range?)
  /// 今のフィルターを外す
  Remove
}

///|
/// 選んだ範囲 m（結合で広げた後）が 1 つのセルか、1 つの結合とちょうど同じか。フィルターの範囲をサーバーに聞くのはこのとき。
fn single_target(merges : Array[Merge], m : Merge) -> Bool {
  (m.r0 == m.r1 && m.c0 == m.c1) || merges.contains(m)
}

///|
/// filter はシートの今のフィルター、range は選んだ範囲（結合で広げた後）、single は 1 つのセルか 1 つの結合だけを選んでいるか、
/// whole は行か列を丸ごと（全部を含む）選んでいるか、cursor は打つ先。フィルターがあれば、選んだ範囲によらず外す（Excel と同じ）。
/// 丸ごと選んだときは格子の終わりまでが範囲なので、値の続く範囲を聞き、選んだ行か列に絞る。
fn filter_toggle(
  filter : SheetFilter?,
  range : @core.Range,
  single~ : Bool,
  whole~ : Bool,
  cursor : @core.CellRef,
) -> FilterToggle {
  if filter is Some(_) {
    Remove
  } else if single {
    AskRegion(cursor.row, cursor.col, within=None)
  } else if whole {
    AskRegion(cursor.row, cursor.col, within=Some(range))
  } else {
    Add(range)
  }
}

///|
/// 付ける本文。expect は null（送るまでにほかで付いていれば 409 で断らせる）。
fn filter_add_body(
  sheet : String,
  range : @core.Range,
  base : Int32,
) -> @view.AutoFilterBody {
  {
    sheet,
    filter: Some({ range, columns: [], }),
    rows: None,
    expect: Some(None),
    base: Some(base),
  }
}

///|
/// 外す本文。条件を直せるフィルターは今のフィルターを expect に送り、ほかで変わっていれば断らせる。
/// 解釈しない条件のフィルター（Locked）は画面が条件の全体を持たないので、expect を省く。
fn filter_remove_body(
  sheet : String,
  filter : SheetFilter,
  base : Int32,
) -> @view.AutoFilterBody {
  {
    sheet,
    filter: None,
    rows: None,
    expect: match filter {
      Editable(f) => Some(Some(f))
      Locked(..) => None
    },
    base: Some(base),
  }
}

///|
/// GET /api/region の返事から付ける範囲を読む。within があれば、その中に絞る。打つ先の周りの範囲（range）が
/// within と 2 セル以上で重ならなければ、シートのセルのある範囲（used）を within に絞る（全部を選んで、打つ先が
/// 値の外にあるとき）。範囲が 1 つのセル（周りに値が無い）か、読めない返事なら断りの文。
fn filter_range_of_region(
  reply : Json,
  within? : @core.Range,
) -> Result[@core.Range, String] {
  guard str(field(reply, "range")) is Some(a1) &&
    @core.Range::parse(a1) is Some(region) else {
    return Err(
      "フィルターを付ける範囲を決められなかった。範囲を選んでから押す",
    )
  }
  let refuse = Err("フィルターを付ける範囲を選んでから押す")
  guard within is Some(w) else {
    return if region.start == region.end { refuse } else { Ok(region) }
  }
  match clip_range(region, w) {
    Some(r) => Ok(r)
    None =>
      match str(field(reply, "used")).bind(a1 => @core.Range::parse(a1)) {
        Some(used) => clip_range(used, w).map(r => Ok(r)).unwrap_or(refuse)
        None => refuse
      }
  }
}

///|
/// a を w に絞った範囲。重ならないか、1 つのセルになれば None。
fn clip_range(a : @core.Range, w : @core.Range) -> @core.Range? {
  let r : @core.Range = {
    start: {
      row: @cmp.maximum(a.start.row, w.start.row),
      col: @cmp.maximum(a.start.col, w.start.col),
    },
    end: {
      row: @cmp.minimum(a.end.row, w.end.row),
      col: @cmp.minimum(a.end.col, w.end.col),
    },
  }
  if r.start.row > r.end.row || r.start.col > r.end.col || r.start == r.end {
    None
  } else {
    Some(r)
  }
}
