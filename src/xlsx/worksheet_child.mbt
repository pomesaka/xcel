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
/// 行を動かすシートで残してよい子か。ほかの子（rowBreaks、ignoredErrors、sortState、protectedRanges、controls など）は
/// セルの位置を持ち、ずらせないので断る。表、メモ、図（tableParts、legacyDrawing、drawing）は placed.mbt がずらす。
fn WorksheetChild::movable(self : WorksheetChild) -> Bool {
  match self {
    SheetPr
    | Dimension
    | SheetViews
    | SheetFormatPr
    | Cols
    | SheetData
    | SheetCalcPr
    | SheetProtection
    | AutoFilter
    | MergeCells
    | PhoneticPr
    | ConditionalFormatting
    | DataValidations
    | Hyperlinks
    | PrintOptions
    | PageMargins
    | PageSetup
    | HeaderFooter
    | ColBreaks
    | Picture
    | ExtLst
    | TableParts
    | LegacyDrawing
    | Drawing => true
    ProtectedRanges
    | Scenarios
    | SortState
    | DataConsolidate
    | CustomSheetViews
    | RowBreaks
    | CustomProperties
    | CellWatches
    | IgnoredErrors
    | SmartTags
    | LegacyDrawingHF
    | DrawingHF
    | OleObjects
    | Controls
    | WebPublishItems => false
  }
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
