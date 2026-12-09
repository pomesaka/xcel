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
}

///|
test "rules_json と rules_markdown: 登録の順に、名前、単位、直すか、既定の型を出す" {
  let both : Json = [
    {
      "name": "inconsistent-formula",
      "unit": "cell",
      "fix": "propose",
      "profiles": ["default", "report", "data"],
    },
    {
      "name": "omits-adjacent",
      "unit": "cell",
      "fix": "propose",
      "profiles": ["default", "report", "data"],
    },
  ]
  assert_eq(@view.rules_json(None), both)
  assert_eq(@view.rules_json(Some(Report)), both)
  assert_eq(@view.rules_json(Some(Data)), both)
  assert_eq(
    @view.rules_markdown(),
    "| 規則 | 単位 | 直す | 既定 | report | data |\n|---|---|---|---|---|---|\n| `inconsistent-formula` | cell | propose | ○ | ○ | ○ |\n| `omits-adjacent` | cell | propose | ○ | ○ | ○ |\n",
  )
}

///|
test "CheckOptions::selected: 型の既定の組に rules を足し no_rules を引き、登録の順で重ねない" {
  let d = @view.CheckOptions::default()
  assert_eq(d, { profile: Default, rules: [], no_rules: [], limit: 100, })
  let cases : Array[(String, @view.CheckOptions, Array[@view.CheckRule])] = [
    ("既定", d, [InconsistentFormula, OmitsAdjacent]),
    ("report", { ..d, profile: Report, }, [InconsistentFormula, OmitsAdjacent]),
    ("data", { ..d, profile: Data, }, [InconsistentFormula, OmitsAdjacent]),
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
