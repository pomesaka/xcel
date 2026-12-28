///|
/// 版を上げた event の見本を組む手伝い。値は作り物。

///|
fn sample_range(a1 : String) -> @core.Range {
  @core.Range::parse(a1).unwrap()
}

///|
fn sample_cell(a1 : String) -> @core.CellRef {
  @core.CellRef::parse(a1).unwrap()
}

///|
/// 版 v の番地の並び。
fn sample_layout(v : Int32) -> @view.RowsLayout {
  { version: v, same: [v], }
}

///|
/// シート sheet の written（番地, 書く前, 書いた後）を書いた値の書き込み。
fn set_change(
  sheet : String,
  written : Array[(String, @view.Entry, @view.Entry)],
) -> @view.Change {
  CellValues({
    version: 5,
    sheet,
    written: written.map(w => {
      at: sample_cell(w.0),
      before: w.1,
      after: w.2,
      style_before: None,
      style_after: None,
      before_kind: None,
    }),
    skipped: [],
    cells: [],
    circular: Json::null(),
    renamed: [],
    hints: [],
  })
}

///|
/// シート S の行と列かセルの挿入か削除 edit。
fn lines_change(edit : @core.LineEdit) -> @view.Change {
  Lines({
    version: 5,
    sheet: "S",
    edit,
    changed: 0,
    comments_removed: [],
    circular: Json::null(),
    undo: None,
    undo_blocked: None,
    restored: None,
    layout: sample_layout(5),
  })
}

///|
/// シートの編集 edit。
fn sheets_change(edit : @core.SheetEdit) -> @view.Change {
  Sheets({
    version: 5,
    edit,
    sheets: [],
    changed: 0,
    comments_removed: [],
    layout: Some(sample_layout(5)),
    undoable: false,
  })
}

///|
/// 直し。fixed は (シート, 番地, 値の直しか)。値の直しは " x" を "x" に直したことにする。
fn fix_change(
  sheet : String?,
  fixed : Array[(String, String, Bool)],
) -> @view.Change {
  Fix({
    version: 5,
    sheet,
    dry_run: false,
    fixed: fixed.map(f => {
      rules: [],
      sheet: f.0,
      at: Cell(sample_cell(f.1)),
      change: if f.2 {
        Value(before=Some(Value(Text(" x"))), after=Value(Text("x")))
      } else {
        Format(
          num_fmt=Some(Code("#,##0")),
          italic=None,
          underline=None,
          color=None,
          border=None,
          wrap=None,
          horizontal=None,
          vertical=None,
          styles=None,
        )
      },
    }),
    skipped: [],
    failed: [],
    renamed: [],
  })
}

///|
/// 種類ごとの、シート S を変えた見本。
fn sample_change(kind : @view.ChangeKind) -> @view.Change {
  match kind {
    CellValues => set_change("S", [("B2", Value(Empty), Value(Text("x")))])
    Format =>
      Format({
        version: 5,
        sheet: "S",
        range: Some(sample_range("A1:B2")),
        formatted: [],
        skipped: [],
        cells: [],
      })
    Merge =>
      Merge({
        version: 5,
        sheet: "S",
        change: Removed([sample_range("A1:B2")]),
        changed: 0,
      })
    Size =>
      Size({
        version: 5,
        sheet: "S",
        axis: Rows,
        single: None,
        before: [
          { at: 4, count: 1, to: { size: None, expect: None, fit: false, }, },
        ],
        skipped: [],
      })
    Hidden =>
      Hidden({
        version: 5,
        sheet: "S",
        axis: Rows,
        at: 4,
        count: 1,
        hidden: true,
        before: [{ at: 4, count: 1, hidden: false, }],
        skipped: [],
        changed: 0,
        circular: Json::null(),
      })
    AutoFilter =>
      AutoFilter({
        version: 5,
        sheet: "S",
        filter: { "range": "A1:D9" },
        rows: [],
        before_filter: Json::null(),
        before_rows: [],
        changed: 0,
        circular: Json::null(),
      })
    Freeze =>
      Freeze({
        version: 5,
        sheet: "S",
        freeze: Some({ rows: 1, cols: 0, }),
        before: None,
      })
    Lines => lines_change(Delete(axis=Rows, at=2, count=1, across=Whole))
    Move =>
      Move({
        version: 5,
        sheet: "S",
        from: sample_range("A1:B2"),
        to_sheet: "S",
        to: sample_range("E5:F6"),
        changed: 0,
        restored: @view.Restored::empty(),
        comments_moved: [],
        circular: Json::null(),
        undo: None,
        layout: Some(sample_layout(5)),
      })
    Sort =>
      Sort({
        version: 5,
        sheet: "S",
        range: sample_range("A2:C9"),
        moved: 2,
        changed: 0,
        restored: @view.Restored::empty(),
        comments_moved: [],
        circular: Json::null(),
        undo: None,
        layout: Some(sample_layout(5)),
      })
    Rules =>
      Rules({
        version: 5,
        sheet: "S",
        kind: Cf,
        action: "add",
        before: None,
        rule: None,
      })
    Sheets => sheets_change(Add(name="S"))
    Fix => fix_change(Some("S"), [("S", "B2", true)])
    Replace => {
      guard set_change("S", [("B2", Value(Text("ab")), Value(Text("xb")))])
        is CellValues(set) else {
        abort("set_change は CellValues を返す")
      }
      Replace({
        set,
        dry_run: false,
        replaced: [
          { at: sample_cell("B2"), before: "ab", after: "xb", count: 1, },
        ],
        kept: [],
      })
    }
  }
}

///|
/// change を書き手 client が書いた event。
fn sample_event(change : @view.Change, client : String) -> @view.ChangeEvent {
  { change, client, agent_writes: 0, }
}
