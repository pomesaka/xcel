///|
test "CheckRule: 登録の名前で引き戻せ、名前は重ならず、知らない名前は None" {
  let names = @view.CheckRule::all().map(r => r.spec().name)
  for r in @view.CheckRule::all() {
    assert_eq(@view.CheckRule::parse(r.spec().name), Some(r))
  }
  for i, n in names {
    assert_eq(names.search(n), Some(i), msg=n)
  }
  for bad in ["bogus", "", "Inconsistent-Formula"] {
    assert_eq(@view.CheckRule::parse(bad), None, msg=bad)
  }
  assert_eq(@view.CheckRule::InconsistentFormula.spec(), @view.RuleSpec::{
    name: "inconsistent-formula",
    unit: Cell,
    fix: Proposes,
    profiles: [Default, Report, Data],
  })
  assert_eq(@view.CheckRule::ColumnTooWide.spec(), @view.RuleSpec::{
    name: "column-too-wide",
    unit: Column,
    fix: Fixes,
    profiles: [Report],
  })
  assert_eq(@view.CheckRule::TooManyLines.spec().fix.name(), "none")
}

///|
test "rules_json と rules_markdown: 登録の順に、名前、単位、直すか、既定の型を出す" {
  let names = (j : Json) => {
    guard j is Array(a) else { return [] }
    a.map(x => {
      guard x is Object(o) && o.get("name") is Some(String(n)) else {
        return "?"
      }
      n
    })
  }
  let formulas = ["inconsistent-formula", "omits-adjacent"]
  let both = [
    "merged-cells", "hidden-lines", "default-sheet-name", "empty-sheet", "number-as-text",
    "padding-spaces",
  ]
  let report_only = [
    "leading-decimal-point", "missing-thousands-separator", "unit-in-cell", "italic-or-underline",
    "unstyled-link", "heavy-borders", "low-contrast", "column-too-wide", "too-many-lines",
    "row-height-off", "text-clipped", "wrap-bottom-aligned", "number-in-text-column",
    "doubled-bottom-border",
  ]
  assert_eq(names(@view.rules_json(None)), [..formulas, ..both, ..report_only])
  assert_eq(names(@view.rules_json(Some(Default))), formulas)
  assert_eq(
    names(@view.rules_json(Some(Report))),
    [..formulas, ..both, ..report_only],
  )
  assert_eq(names(@view.rules_json(Some(Data))), [..formulas, ..both])
  // 1 件の形は単位と直し方ごとに 1 つずつ
  guard @view.rules_json(None) is Array(all) else { fail("not array") }
  assert_eq(all[0], {
    "name": "inconsistent-formula",
    "unit": "cell",
    "fix": "propose",
    "profiles": ["default", "report", "data"],
  })
  assert_eq(all[2], {
    "name": "merged-cells",
    "unit": "sheet",
    "fix": "propose",
    "profiles": ["report", "data"],
  })
  assert_eq(all[6], {
    "name": "number-as-text",
    "unit": "column",
    "fix": "fix-values",
    "profiles": ["report", "data"],
  })
  assert_eq(all[8], {
    "name": "leading-decimal-point",
    "unit": "column",
    "fix": "fix",
    "profiles": ["report"],
  })
  let md = @view.rules_markdown()
  assert_true(
    md.has_prefix(
      "| 規則 | 単位 | 直す | 既定 | report | data |\n|---|---|---|---|---|---|\n| `inconsistent-formula` | cell | propose | ○ | ○ | ○ |\n",
    ),
    msg=md,
  )
  assert_true(
    md.contains("| `merged-cells` | sheet | propose |  | ○ | ○ |\n"),
    msg=md,
  )
  assert_true(
    md.contains("| `low-contrast` | sheet | propose |  | ○ |  |\n"),
    msg=md,
  )
  assert_eq(md.split("\n").count(), 22 + 3)
}

///|
test "CheckOptions::selected: 型の既定の組に rules を足し no_rules を引き、登録の順で重ねない" {
  let d = @view.CheckOptions::default()
  assert_eq(d, {
    profile: Default,
    rules: [],
    no_rules: [],
    limit: 100,
    limits: @view.LayoutLimits::default(),
  })
  let cases : Array[(String, @view.CheckOptions, Array[@view.CheckRule])] = [
    ("既定", d, [InconsistentFormula, OmitsAdjacent]),
    ("report は全部", { ..d, profile: Report, }, @view.CheckRule::all()),
    (
      "data は見た目の規則を除く",
      { ..d, profile: Data, },
      [
        InconsistentFormula,
        OmitsAdjacent,
        MergedCells,
        HiddenLines,
        DefaultSheetName,
        EmptySheet,
        NumberAsText,
        PaddingSpaces,
      ],
    ),
    (
      "data に見た目の規則を足す",
      { ..d, profile: Data, rules: [LowContrast], no_rules: [EmptySheet], },
      [
        InconsistentFormula,
        OmitsAdjacent,
        MergedCells,
        HiddenLines,
        DefaultSheetName,
        NumberAsText,
        PaddingSpaces,
        LowContrast,
      ],
    ),
    ("引く", { ..d, no_rules: [InconsistentFormula], }, [OmitsAdjacent]),
    (
      "足して引くと外れる",
      { ..d, rules: [OmitsAdjacent], no_rules: [OmitsAdjacent], },
      [InconsistentFormula],
    ),
    (
      "重ねて逆順に足しても登録の順で 1 つ",
      { ..d, rules: [OmitsAdjacent, InconsistentFormula, OmitsAdjacent], },
      [InconsistentFormula, OmitsAdjacent],
    ),
    (
      "全部を引く",
      { ..d, no_rules: [InconsistentFormula, OmitsAdjacent], },
      [],
    ),
  ]
  for c in cases {
    assert_eq((c.0, c.1.selected()), (c.0, c.2))
  }
}

///|
test "Suggestion::to_json: 規則の名前と直せるかを付け、式は = を付けない" {
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  assert_eq(
    @view.Suggestion::InconsistentFormula(
      sheet="S",
      at=at("B2"),
      expected="A2*2",
      formula="A2*3",
    ).to_json(),
    {
      "rule": "inconsistent-formula",
      "sheet": "S",
      "at": "B2",
      "expected": "A2*2",
      "formula": "A2*3",
      "fix": "propose",
    },
  )
  assert_eq(
    @view.Suggestion::OmitsAdjacent(
      sheet="S",
      at=at("A5"),
      formula="SUM(A1:A3)",
      adjacent=@core.Range::parse("A4").unwrap(),
    ).to_json(),
    {
      "rule": "omits-adjacent",
      "sheet": "S",
      "at": "A5",
      "formula": "SUM(A1:A3)",
      "adjacent": "A4",
      "fix": "propose",
    },
  )
}
