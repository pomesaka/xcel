///|
/// worksheet の部品の根の直下の子（ECMA-376 Part 1 の 18.3.1.99 CT_Worksheet）。
/// 宣言の順が CT_Worksheet の順で、derive(Compare) をそのまま子の順に使う（worksheet_insert_at）。
#derive(Eq, Compare)
priv enum WorksheetChild {
  SheetPr
  Dimension
  SheetViews
  SheetFormatPr
  Cols
  SheetData
  SheetCalcPr
  SheetProtection
  ProtectedRanges
  Scenarios
  AutoFilter
  SortState
  DataConsolidate
  CustomSheetViews
  MergeCells
  PhoneticPr
  ConditionalFormatting
  DataValidations
  Hyperlinks
  PrintOptions
  PageMargins
  PageSetup
  HeaderFooter
  RowBreaks
  ColBreaks
  CustomProperties
  CellWatches
  IgnoredErrors
  SmartTags
  Drawing
  LegacyDrawing
  LegacyDrawingHF
  DrawingHF
  Picture
  OleObjects
  Controls
  WebPublishItems
  TableParts
  ExtLst
}

///|
/// 子の名前（接頭辞を除いた名前）と構成子の対応。parse はここからだけ引く。
let worksheet_children : Array[(String, WorksheetChild)] = [
  ("sheetPr", SheetPr),
  ("dimension", Dimension),
  ("sheetViews", SheetViews),
  ("sheetFormatPr", SheetFormatPr),
  ("cols", Cols),
  ("sheetData", SheetData),
  ("sheetCalcPr", SheetCalcPr),
  ("sheetProtection", SheetProtection),
  ("protectedRanges", ProtectedRanges),
  ("scenarios", Scenarios),
  ("autoFilter", AutoFilter),
  ("sortState", SortState),
  ("dataConsolidate", DataConsolidate),
  ("customSheetViews", CustomSheetViews),
  ("mergeCells", MergeCells),
  ("phoneticPr", PhoneticPr),
  ("conditionalFormatting", ConditionalFormatting),
  ("dataValidations", DataValidations),
  ("hyperlinks", Hyperlinks),
  ("printOptions", PrintOptions),
  ("pageMargins", PageMargins),
  ("pageSetup", PageSetup),
  ("headerFooter", HeaderFooter),
  ("rowBreaks", RowBreaks),
  ("colBreaks", ColBreaks),
  ("customProperties", CustomProperties),
  ("cellWatches", CellWatches),
  ("ignoredErrors", IgnoredErrors),
  ("smartTags", SmartTags),
  ("drawing", Drawing),
  ("legacyDrawing", LegacyDrawing),
  ("legacyDrawingHF", LegacyDrawingHF),
  ("drawingHF", DrawingHF),
  ("picture", Picture),
  ("oleObjects", OleObjects),
  ("controls", Controls),
  ("webPublishItems", WebPublishItems),
  ("tableParts", TableParts),
  ("extLst", ExtLst),
]

///|
/// 子の名前から。CT_Worksheet に無い名前（mc:AlternateContent など）は None。
fn WorksheetChild::parse(name : StringView) -> WorksheetChild? {
  for p in worksheet_children {
    if p.0[:] == name {
      return Some(p.1)
    }
  }
  None
}

///|
/// 子が行と列の編集でどう扱われるか。編集を受けられるかは、この表と、子ごとの条件の断り（WorksheetChild::check_lines）
/// だけで決める。どの構成子の子も、check_lines が条件で断ることがある（データテーブル、式の閾値、拡張など）。
priv enum LineHandling {
  /// 行と列の編集の当て直し（part_edits）が部品の文字をずらさない。位置を持たない子、モデルから書く子（セル、結合、
  /// 使っている範囲）、位置を持つが check_lines の条件の断りで守る子（列の改ページ、拡張）がある
  NoShift
  /// part_edits が ReplayedChild::replay で部品の文字をずらして書き直す
  Replayed(ReplayedChild)
  /// 関係の先の部品を placed.mbt がずらす（表、メモ、図）
  Placed(PlacedChild)
  /// セルの位置を持つのにずらせないので、行を動かすシートでは断る
  Refused
}

///|
/// lines() が Replayed の子。WorksheetChild の一部の写しで、作るのは lines() だけ。
priv enum ReplayedChild {
  SheetViews
  Cols
  AutoFilter
  SortState
  CustomSheetViews
  ConditionalFormatting
  DataValidations
  Hyperlinks
}

///|
/// lines() が Placed の子。WorksheetChild の一部の写しで、作るのは lines() だけ。
priv enum PlacedChild {
  Drawing
  LegacyDrawing
  TableParts
}

///|
fn WorksheetChild::lines(self : WorksheetChild) -> LineHandling {
  match self {
    SheetPr
    | SheetFormatPr
    | SheetCalcPr
    | SheetProtection
    | PhoneticPr
    | PrintOptions
    | PageMargins
    | PageSetup
    | HeaderFooter
    | ColBreaks
    | Picture
    | ExtLst => NoShift
    SheetViews => Replayed(SheetViews)
    Cols => Replayed(Cols)
    AutoFilter => Replayed(AutoFilter)
    SortState => Replayed(SortState)
    CustomSheetViews => Replayed(CustomSheetViews)
    ConditionalFormatting => Replayed(ConditionalFormatting)
    DataValidations => Replayed(DataValidations)
    Hyperlinks => Replayed(Hyperlinks)
    Dimension | SheetData | MergeCells => NoShift
    TableParts => Placed(TableParts)
    LegacyDrawing => Placed(LegacyDrawing)
    Drawing => Placed(Drawing)
    ProtectedRanges
    | Scenarios
    | DataConsolidate
    | RowBreaks
    | CustomProperties
    | CellWatches
    | IgnoredErrors
    | SmartTags
    | LegacyDrawingHF
    | DrawingHF
    | OleObjects
    | Controls
    | WebPublishItems => Refused
  }
}

///|
/// 子 c（種類が self）が、行と列の編集を受けられなければ断る。moving は行を動かすシートか、cols は列全体を
/// 動かすか、edited は行を動かすシートの名前（拡張がほかのシートを指すかを見る）。
fn WorksheetChild::check_lines(
  self : WorksheetChild,
  part : String,
  c : TopChild,
  src : Src,
  moving : Bool,
  cols : Bool,
  edited : Array[String],
) -> Unit raise XlsxError {
  // LineHandling の構成子を全部並べる。構成子を足したら、行を動かすシートで断るかをここで決める
  match self.lines() {
    Refused if moving => raise refuse_positions(part, c)
    Refused | NoShift | Replayed(_) | Placed(_) => ()
  }
  // 要るときだけ写す。sheetData は部品のほとんど（実際のブックで約 19MB）で、写すと保存の山がその分高くなる
  let text = () => src.slice(c.span.start, c.span.end)
  match self {
    // 列の改ページは列の位置を持ち、ずらさない
    ColBreaks if cols => raise refuse_columns(part, c)
    // ユーザー設定のビューのオートフィルターの絞り込みは、列の番号（colId）を持つ。選んだセルと表示の左上
    // （selection、pane の topLeftCell）はずらさないが、ずれても表示の位置が変わるだけで、ブックの中身は食い違わない。
    // 改ページと並べ替えの状態を持てば断る
    CustomSheetViews => {
      let text = text()
      if cols && text.contains("filterColumn") {
        raise refuse_columns(part, c)
      }
      if moving && (text.contains("Breaks") || text.contains("sortState")) {
        raise refuse_positions(part, c)
      }
    }
    SheetData if moving && text().contains("dataTable") =>
      raise fail(part, "a data table cannot be moved by a row or column edit")
    ConditionalFormatting if moving && text().contains("type=\"formula\"") =>
      raise fail(
        part, "a formula threshold of a color scale, data bar or icon set cannot be moved by a row or column edit",
      )
    ExtLst => {
      let text = text()
      let refers = moving || edited.iter().any(n => mentions_sheet(text, n))
      if refers && (text.contains("sqref") || text.contains("xm:f")) {
        raise fail(
          part, "the extension list (x14 rules or sparklines) holds cell positions that a row or column edit cannot move",
        )
      }
    }
    SheetPr
    | Dimension
    | SheetViews
    | SheetFormatPr
    | Cols
    | SheetData
    | SheetCalcPr
    | SheetProtection
    | ProtectedRanges
    | Scenarios
    | AutoFilter
    | SortState
    | DataConsolidate
    | MergeCells
    | PhoneticPr
    | ConditionalFormatting
    | DataValidations
    | Hyperlinks
    | PrintOptions
    | PageMargins
    | PageSetup
    | HeaderFooter
    | RowBreaks
    | ColBreaks
    | CustomProperties
    | CellWatches
    | IgnoredErrors
    | SmartTags
    | Drawing
    | LegacyDrawing
    | LegacyDrawingHF
    | DrawingHF
    | Picture
    | OleObjects
    | Controls
    | WebPublishItems
    | TableParts => ()
  }
}

///|
fn refuse_positions(part : String, c : TopChild) -> XlsxError {
  fail(
    part,
    "<\{c.name}> holds cell positions that a row or column edit cannot move",
  )
}

///|
fn refuse_columns(part : String, c : TopChild) -> XlsxError {
  fail(
    part,
    "<\{c.name}> holds column positions that a column edit cannot move",
  )
}

///|
/// worksheet の部品の根の直下の子としての種類。TopChild はブックと styles の部品でも使うので、欄には持たない。
fn TopChild::worksheet(self : TopChild) -> WorksheetChild? {
  WorksheetChild::parse(self.name)
}

///|
/// worksheet の部品の根の直下で、最初の kind の子の番号。
fn TopLevel::worksheet_child(self : TopLevel, kind : WorksheetChild) -> Int32? {
  self.children.search_by(c => c.worksheet() == Some(kind))
}

///|
/// worksheet の部品に無い子 kind を足す位置。CT_Worksheet で kind より後ろに来る最初の子の前、無ければ最後の子の後。
fn worksheet_insert_at(
  part : String,
  top : TopLevel,
  kind : WorksheetChild,
) -> Int32 raise XlsxError {
  match top.children.search_by(c => c.worksheet() is Some(k) && k > kind) {
    Some(k) => top.children[k].span.start
    None =>
      match top.children.last() {
        Some(c) => c.span.end
        None => raise fail(part, "no sheetData")
      }
  }
}

///|
/// 行の編集を当て直す part_edits が、子ごとの書き直しに渡す値。sheet は当て直した後のシート、cols_move は列全体を
/// 動かす編集があるか（帯の列の編集は、列の情報を動かさない）。
priv struct ReplayCx {
  part : String
  src : Src
  sheet : @core.Sheet
  before : SheetBefore
  edits : Replay
  moves : Array[@core.LineEdit]
  cols_move : Bool
}

///|
/// 行の編集で変わる子 c（種類が self）の、書き直した要素の全体。変わらなければ None。
fn ReplayedChild::replay(
  self : ReplayedChild,
  cx : ReplayCx,
  c : TopChild,
) -> String? raise XlsxError {
  let { part, src, sheet, before, edits, moves, cols_move, } = cx
  let text = () => src.slice(c.span.start, c.span.end)
  match self {
    AutoFilter => {
      let text = text()
      // 絞り込みの列の番号と並べ替えの状態の ref は、範囲が変わらなくても行か列が動けばずれる（足して消す、範囲が端で止まる）
      let refilter = (
          moves.iter().any(e => e.axis() is Cols) &&
          text.contains("filterColumn")
        ) ||
        (!moves.is_empty() && text.contains("sortState"))
      guard sheet.auto_filter() != before.auto_filter || refilter else {
        return None
      }
      match (sheet.auto_filter(), before.auto_filter) {
        (None, _) => Some("")
        (Some(af), Some(o)) if refilter =>
          auto_filter_edit(part, text, o.range, af.range, moves, r => {
            @core.inner_range_after(
              o.range,
              af.range,
              r,
              moves[:],
              header_rows=1,
              totals_rows=0,
            )
          })
        (Some(af), _) => {
          let tag = start_tag(part, src.slice(c.span.start, c.span.tag_end), [
            ("ref", Some(af.range.to_a1())),
          ])
          // 要素の全体を書く。auto_filter_rewrite は要素の全体の編集だけを拾い（take_child_text）、
          // 開始タグだけの編集だと、重ねて要素を書いて壊す
          Some(tag + src.slice(c.span.tag_end, c.span.end))
        }
      }
    }
    // シートの直下の並べ替えの状態。外の範囲が無いので境に合わせず、map_range でずらす（割る帯の編集は確かめで断る）
    SortState =>
      if moves.is_empty() {
        None
      } else {
        sort_state_edit(part, text(), r => map_range(moves, r))
      }
    SheetViews =>
      if sheet.freeze() != before.freeze {
        Some(freeze_views(part, text(), before.freeze, sheet.freeze()))
      } else {
        None
      }
    ConditionalFormatting =>
      conditional_edit(part, src, c.span, sheet.name(), edits)
    DataValidations => validations_edit(part, text(), sheet.name(), edits)
    CustomSheetViews =>
      if moves.is_empty() {
        None
      } else {
        custom_views_edit(part, text(), moves)
      }
    Cols => if cols_move { cols_edit(part, text(), moves) } else { None }
    Hyperlinks => {
      let moved = if moves.is_empty() {
        None
      } else {
        hyperlinks_edit(part, text(), moves)
      }
      match hyperlink_renames(part, moved.unwrap_or(text()), edits.renames) {
        Some(t) => Some(t)
        None => moved
      }
    }
  }
}

///|
/// モデルの差分から書き直す子（列、オートフィルター、結合、条件付き書式、入力規則）の編集を all に積む。orig は当て直した
/// 後の開いたときのシート、cur は今のシート。無い子を足す位置が同じになると積んだ順に書く（sort_edits）ので、
/// CT_Worksheet の順（worksheet_children の順）に積む。
fn model_rewrites(
  part : String,
  layout : SheetSource,
  all : Array[TextEdit],
  orig : @core.Sheet,
  cur : @core.Sheet,
) -> Unit raise XlsxError {
  for p in worksheet_children {
    match p.1 {
      Cols =>
        if orig.columns() != cur.columns() {
          cols_rewrite(part, layout, all, cur.columns())
        }
      AutoFilter =>
        if orig.auto_filter() != cur.auto_filter() {
          auto_filter_rewrite(part, layout, all, cur.auto_filter())
        }
      MergeCells =>
        if orig.merges() != cur.merges() {
          merges_rewrite(part, layout, all, cur.merges())
        }
      ConditionalFormatting =>
        if orig.conditional_formats() != cur.conditional_formats() {
          cf_rewrite(
            part,
            layout,
            all,
            orig.conditional_formats(),
            cur.conditional_formats(),
          )
        }
      DataValidations =>
        if orig.validations() != cur.validations() {
          validations_rewrite(
            part,
            layout,
            all,
            orig.validations(),
            cur.validations(),
          )
        }
      SheetViews =>
        if orig.freeze() != cur.freeze() {
          freeze_rewrite(part, layout, all, cur.freeze())
        }
      SheetPr
      | Dimension
      | SheetFormatPr
      | SheetData
      | SheetCalcPr
      | SheetProtection
      | ProtectedRanges
      | Scenarios
      | SortState
      | DataConsolidate
      | CustomSheetViews
      | PhoneticPr
      | Hyperlinks
      | PrintOptions
      | PageMargins
      | PageSetup
      | HeaderFooter
      | RowBreaks
      | ColBreaks
      | CustomProperties
      | CellWatches
      | IgnoredErrors
      | SmartTags
      | Drawing
      | LegacyDrawing
      | LegacyDrawingHF
      | DrawingHF
      | Picture
      | OleObjects
      | Controls
      | WebPublishItems
      | TableParts
      | ExtLst => ()
    }
  }
}

///|
/// 開くときに、シートの部品の根の直下の子 e（種類が self。sheetData でないもの）を下書き draft に読む。モデルに
/// 入れない子は何もしない。table_ids を渡すと、tableParts の関係の id を足す（表の部品はシートの関係の先にあり、ここでは
/// 読めない）。figures を渡すと、図に当たる子（drawing_kind）の種類と関係の id を足す（図の部品も関係の先にある。
/// 図を持つかは has_drawings が決める）。
fn WorksheetChild::read_into(
  self : WorksheetChild,
  part : String,
  draft : @core.SheetDraft,
  e : @xml.Element,
  table_ids : Array[String]?,
  figures : Array[(DrawingKind, String?)]?,
) -> Unit raise XlsxError {
  let sheet = draft.sheet()
  if figures is Some(out) && self.drawing_kind() is Some(k) {
    out.push((k, rel_id(element_attrs(e))))
  }
  match self {
    SheetFormatPr => {
      if attr_double(part, e, "defaultRowHeight") is Some(h) {
        sheet.set_default_row_height(h)
      }
      sheet.set_default_col_width(attr_double(part, e, "defaultColWidth"))
    }
    SheetViews =>
      if child(e, "sheetView").bind(v => child(v, "pane")) is Some(pane) &&
        pane.attr("state") is Some("frozen" | "frozenSplit") {
        let rows = attr_double(part, pane, "ySplit").unwrap_or(0.0).to_int()
        let cols = attr_double(part, pane, "xSplit").unwrap_or(0.0).to_int()
        model(part, sheet.set_freeze(Some({ rows, cols, })))
      }
    Cols =>
      for c in children(e, "col") {
        model(part, draft.add_columns(read_col(part, c)))
      }
    MergeCells =>
      for m in children(e, "mergeCell") {
        model(part, draft.add_merge(range_attr(part, m, "ref")))
      }
    AutoFilter =>
      model(
        part,
        draft.set_auto_filter(
          Some({
            range: range_attr(part, e, "ref"),
            columns: filter_columns(part, e),
          }),
        ),
      )
    ConditionalFormatting =>
      model(
        part,
        sheet.add_conditional_format({
          ranges: sqref(part, e),
          rules: {
            let rules = []
            for r in children(e, "cfRule") {
              rules.push(cf_rule(part, r))
            }
            rules
          },
        }),
      )
    DataValidations =>
      for dv in children(e, "dataValidation") {
        model(part, sheet.add_validation(validation(part, dv)))
      }
    TableParts =>
      if table_ids is Some(ids) {
        for t in children(e, "tablePart") {
          if rel_id(element_attrs(t)) is Some(id) {
            ids.push(id)
          }
        }
      }
    SheetPr
    | Dimension
    | SheetData
    | SheetCalcPr
    | SheetProtection
    | ProtectedRanges
    | Scenarios
    | SortState
    | DataConsolidate
    | CustomSheetViews
    | PhoneticPr
    | Hyperlinks
    | PrintOptions
    | PageMargins
    | PageSetup
    | HeaderFooter
    | RowBreaks
    | ColBreaks
    | CustomProperties
    | CellWatches
    | IgnoredErrors
    | SmartTags
    | Drawing
    | LegacyDrawing
    | LegacyDrawingHF
    | DrawingHF
    | Picture
    | OleObjects
    | Controls
    | WebPublishItems
    | ExtLst => ()
  }
}

///|
/// 確かめ（PartFacts）のために、シートの部品の子から集める、モデルの外の位置。
priv struct FactsAcc {
  /// `<hyperlinks>` の文字。関係を読んでから part_links で読む
  hyperlinks : Array[String]
  ext_lists : Array[String]
  sort_state_refs : Array[@core.Range]
  mut sort_refused : XlsxError?
  /// lines() が Placed の子。read_placed が関係の先の部品を読む
  placed : Array[(PlacedChild, TopChild)]
}

///|
/// 子 c（種類が self）から、確かめに要るもの（モデルの外の位置、Placed の子、断る理由）を acc に集める。
fn WorksheetChild::note_facts(
  self : WorksheetChild,
  part : String,
  c : TopChild,
  src : Src,
  acc : FactsAcc,
) -> Unit raise XlsxError {
  let text = () => src.slice(c.span.start, c.span.end)
  match self.lines() {
    Placed(p) => acc.placed.push((p, c))
    NoShift | Replayed(_) | Refused =>
      // Drawing、LegacyDrawing、TableParts は lines() が Placed なので、この腕に来ない。lines() を Placed でなくしたら、
      // 関係の先の部品は read_placed が読まなくなり、ここで集めるものも無い
      match self {
        Hyperlinks => acc.hyperlinks.push(text())
        ExtLst => acc.ext_lists.push(text())
        // ref の読めない sortState は、保存の shift_sort_state が断るので、確かめでも同じに断る。rows に入れるので、範囲の
        // 移動と並べ替えも断る（並べ替えは sortState を書き直さないが、決まりに合わない部品なので広く断る）
        SortState => {
          let e = element_of(part, text())
          for el in [e, ..e.elements().filter(x => named(x, "sortCondition"))] {
            match el.attr("ref").bind(x => @core.Range::parse(x)) {
              Some(r) => acc.sort_state_refs.push(r)
              None =>
                acc.sort_refused = Some(
                  fail(
                    part, "<sortState> has an element without a readable ref",
                  ),
                )
            }
          }
        }
        SheetPr
        | Dimension
        | SheetViews
        | SheetFormatPr
        | Cols
        | SheetData
        | SheetCalcPr
        | SheetProtection
        | ProtectedRanges
        | Scenarios
        | AutoFilter
        | DataConsolidate
        | CustomSheetViews
        | MergeCells
        | PhoneticPr
        | ConditionalFormatting
        | DataValidations
        | PrintOptions
        | PageMargins
        | PageSetup
        | HeaderFooter
        | RowBreaks
        | ColBreaks
        | CustomProperties
        | CellWatches
        | IgnoredErrors
        | SmartTags
        | LegacyDrawingHF
        | DrawingHF
        | Picture
        | OleObjects
        | Controls
        | WebPublishItems
        | Drawing
        | LegacyDrawing
        | TableParts => ()
      }
  }
}
