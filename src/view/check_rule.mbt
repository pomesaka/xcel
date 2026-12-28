///|
/// xcel check の提案の規則の登録。規則ごとの名前、単位、直せるか、どの表の型で既定に入るかを、CheckRule::spec の
/// 網羅の match の 1 か所で持つ。CLI の切り替え（--rule、--no-rule、--profile）、`xcel rules` の一覧、
/// docs/agent-guide.md の規則の表（scripts/check.sh が rules_markdown と比べる）は、どれもここから出す。
/// 設計は docs/design/book-lint-and-fit.md の「規則の登録と表の形」。
/// 名前を Rule にしないのは、条件付き書式と入力規則の「規則」（src/core/rules.mbt、src/view/rules.mbt）と混ざるため。

///|
/// 提案の規則。規則ごとに 1 つで、引数を持たない（見つけたものは Suggestion が持つ）。
#derive(Eq, Debug)
pub(all) enum CheckRule {
  /// 規則 1。隣と形の違う式
  InconsistentFormula
  /// 規則 2。範囲から外れた集計
  OmitsAdjacent
  /// セルを結合している
  MergedCells
  /// 行か列を隠したまま
  HiddenLines
  /// シートの名前が Sheet1 のまま
  DefaultSheetName
  /// 値も式も無いシート
  EmptySheet
  /// 数に読める文字
  NumberAsText
  /// 先頭か末尾の空白
  PaddingSpaces
  /// 1 未満の小数を 0 から書かない表示の形式
  LeadingDecimalPoint
  /// 1000 以上の数に桁区切りが無い
  MissingThousandsSeparator
  /// 数に単位を付けた文字
  UnitInCell
  /// 斜体（下線は段 E で足す。モデルがまだ読まない）
  ItalicOrUnderline
  /// リンクのセル（HYPERLINK の式か、ハイパーリンクの部品）に下線が無い
  UnstyledLink
  /// 太い罫線か、全セルの格子
  HeavyBorders
  /// 文字と塗りのコントラストが低い
  LowContrast
  /// 列の幅が全角 max_col_chars 字を超える
  ColumnTooWide
  /// 折り返したセルが max_lines 行を超える
  TooManyLines
  /// 行の高さが中身の高さとずれる
  RowHeightOff
  /// 折り返さない文字が、隣に値があるので途中で切れて見える
  TextClipped
  /// 折り返す行に、下に揃ったセルがある
  WrapBottomAligned
  /// 文字の多い連なりに、標準の揃え（右に寄る）の数がある
  NumberInTextColumn
  /// 同じ書式の 2 行の両方に、表を閉じる下の線がある（insert-rows で最後の行の書式を写した後など）
  DoubledBottomBorder
}

///|
/// 1 件の提案が何を指すか。設計の単位はブック、シート、表、列、行、セルで、規則を足す段で使う単位を足す。
#derive(Eq, Debug)
pub(all) enum RuleUnit {
  /// 1 シートに 1 件。当たったセルの数（count）と最初の 5 つの範囲（samples）を付ける
  Sheet
  /// 1 列に 1 件（`"at": "C:C"`）。count と samples を付ける
  Column
  /// 1 行に 1 件（`"at": "5:5"`）
  Row
  Cell
}

///|
/// 規則に当たったものを xcel fix で直せるか。
#derive(Eq, Debug)
pub(all) enum Fixability {
  /// 書式（表示の形式、斜体、罫線、折り返し、縦の揃え）と列の幅と行の高さだけを変えて直す。値は変えない
  Fixes
  /// セルの値を書き換えて直す。式が読む値が変わるので、--dry-run で先に見る
  FixesValues
  /// 直さない。直し方の案を出すだけ
  Proposes
  /// 直さず、直し方の案も出さない。ブックの中で直す手が無い（文を短くするか、ほかの所へ移すかは書き手が決める）
  Cannot
}

///|
/// 規則の既定の組を選ぶ名前。人が読む表と機械に渡す表の型と、型を選ばないとき（Default）。ブックには書かない。
#derive(Eq, Debug)
pub(all) enum Profile {
  /// --profile を付けないとき。取引先のブックで check を打っても書き方の提案が出ないよう、式の規則だけにする
  Default
  /// 人が読む表
  Report
  /// 機械に渡す表。見た目の規則（揃え、罫線、塗り、幅、固定）は既定に入れない
  Data
}

///|
/// 規則の属性。
#derive(Eq, Debug)
pub(all) struct RuleSpec {
  /// kebab-case。エージェントが規則で絞るので変えない
  name : String
  unit : RuleUnit
  fix : Fixability
  /// 既定で入る表の型
  profiles : Array[Profile]
}

///|
/// 規則の属性。規則を足すときは CheckRule に構成子を足し、ここに 1 行を足す（網羅の match が書き忘れを止める）。
pub fn CheckRule::spec(self : CheckRule) -> RuleSpec {
  let all_profiles = Profile::all()
  // --profile を付けないとき（Default）は式の規則だけ。取引先のブックで check を打っても、書き方の提案は出さない
  let both : Array[Profile] = [Report, Data]
  // 見た目の規則（表示の形式、単位の書き方、斜体、罫線、色）は人が読む表だけ。機械に渡す表では読み手が人でない
  let report : Array[Profile] = [Report]
  match self {
    // どちらの式が正しいかはブックの意味を知らないと決められないので、直さない（案だけ）
    InconsistentFormula =>
      {
        name: "inconsistent-formula",
        unit: Cell,
        fix: Proposes,
        profiles: all_profiles,
      }
    OmitsAdjacent =>
      {
        name: "omits-adjacent",
        unit: Cell,
        fix: Proposes,
        profiles: all_profiles,
      }
    // 結合を外すと見た目が崩れ、何をどこへ寄せるかはシートの意味で決まるので、案だけ。以下のシートの規則も同じ
    MergedCells =>
      { name: "merged-cells", unit: Sheet, fix: Proposes, profiles: both, }
    HiddenLines =>
      { name: "hidden-lines", unit: Sheet, fix: Proposes, profiles: both, }
    DefaultSheetName =>
      {
        name: "default-sheet-name",
        unit: Sheet,
        fix: Proposes,
        profiles: both,
      }
    EmptySheet =>
      { name: "empty-sheet", unit: Sheet, fix: Proposes, profiles: both, }
    NumberAsText =>
      {
        name: "number-as-text",
        unit: Column,
        fix: FixesValues,
        profiles: both,
      }
    PaddingSpaces =>
      {
        name: "padding-spaces",
        unit: Column,
        fix: FixesValues,
        profiles: both,
      }
    LeadingDecimalPoint =>
      {
        name: "leading-decimal-point",
        unit: Column,
        fix: Fixes,
        profiles: report,
      }
    MissingThousandsSeparator =>
      {
        name: "missing-thousands-separator",
        unit: Column,
        fix: Fixes,
        profiles: report,
      }
    // 見出しに単位を書くには、見出しの行がどこかを知る必要がある（表の形は段 D）ので、案だけ
    UnitInCell =>
      { name: "unit-in-cell", unit: Column, fix: Proposes, profiles: report, }
    ItalicOrUnderline =>
      {
        name: "italic-or-underline",
        unit: Sheet,
        fix: Fixes,
        profiles: report,
      }
    UnstyledLink =>
      { name: "unstyled-link", unit: Sheet, fix: Fixes, profiles: report, }
    HeavyBorders =>
      { name: "heavy-borders", unit: Sheet, fix: Fixes, profiles: report, }
    // どちらの色を変えるかは表の意図で決まるので、案だけ
    LowContrast =>
      { name: "low-contrast", unit: Sheet, fix: Proposes, profiles: report, }
    // 段 C。列の幅と行の高さと折り返しは見た目の規則なので、人が読む表だけ
    ColumnTooWide =>
      { name: "column-too-wide", unit: Column, fix: Fixes, profiles: report, }
    // 文を短くするか補足の列へ移すかは、文の意味で決まる
    TooManyLines =>
      { name: "too-many-lines", unit: Cell, fix: Cannot, profiles: report, }
    RowHeightOff =>
      { name: "row-height-off", unit: Row, fix: Fixes, profiles: report, }
    TextClipped =>
      { name: "text-clipped", unit: Cell, fix: Fixes, profiles: report, }
    WrapBottomAligned =>
      { name: "wrap-bottom-aligned", unit: Row, fix: Fixes, profiles: report, }
    NumberInTextColumn =>
      {
        name: "number-in-text-column",
        unit: Column,
        fix: Fixes,
        profiles: report,
      }
    DoubledBottomBorder =>
      {
        name: "doubled-bottom-border",
        unit: Row,
        fix: Fixes,
        profiles: report,
      }
  }
}

///|
/// 全部の規則。提案と `xcel rules` の並びはこの順。
pub fn CheckRule::all() -> Array[CheckRule] {
  [
    InconsistentFormula,
    OmitsAdjacent,
    MergedCells,
    HiddenLines,
    DefaultSheetName,
    EmptySheet,
    NumberAsText,
    PaddingSpaces,
    LeadingDecimalPoint,
    MissingThousandsSeparator,
    UnitInCell,
    ItalicOrUnderline,
    UnstyledLink,
    HeavyBorders,
    LowContrast,
    ColumnTooWide,
    TooManyLines,
    RowHeightOff,
    TextClipped,
    WrapBottomAligned,
    NumberInTextColumn,
    DoubledBottomBorder,
  ]
}

///|
/// CheckRule::all の中の位置。提案と直しを規則の順に並べるのに使う。
fn CheckRule::rank(self : CheckRule) -> Int32 {
  CheckRule::all().search(self).unwrap_or(0)
}

///|
/// 規則の名前（spec の name）から引く。知らない名前は None。
pub fn CheckRule::parse(name : String) -> CheckRule? {
  CheckRule::all()
  .search_by(r => r.spec().name == name)
  .map(i => CheckRule::all()[i])
}

///|
/// JSON と CLI の綴り。
pub fn RuleUnit::name(self : RuleUnit) -> String {
  match self {
    Sheet => "sheet"
    Column => "column"
    Row => "row"
    Cell => "cell"
  }
}

///|
/// 返事の fix の綴り。
pub fn Fixability::name(self : Fixability) -> String {
  match self {
    Fixes => "fix"
    FixesValues => "fix-values"
    Proposes => "propose"
    Cannot => "none"
  }
}

///|
/// 全部の型。
pub fn Profile::all() -> Array[Profile] {
  [Default, Report, Data]
}

///|
/// JSON と CLI の綴り。
pub fn Profile::name(self : Profile) -> String {
  match self {
    Default => "default"
    Report => "report"
    Data => "data"
  }
}

///|
/// CLI の --profile と本文の profile の値。`xcel rules` の profiles に出る綴りは、どれも受ける。
pub fn Profile::parse(s : String) -> Profile? {
  let all = Profile::all()
  all.search_by(p => p.name() == s).map(i => all[i])
}

///|
/// `xcel rules` の 1 件。
fn CheckRule::to_json(self : CheckRule) -> Json {
  let s = self.spec()
  {
    "name": Json::string(s.name),
    "unit": Json::string(s.unit.name()),
    "fix": Json::string(s.fix.name()),
    "profiles": Json::array(s.profiles.map(p => Json::string(p.name()))),
  }
}

///|
/// `xcel rules [--profile p]` の出力。profile を渡せば、その型で既定に入る規則だけ。
pub fn rules_json(profile : Profile?) -> Json {
  Json::array(
    CheckRule::all()
    .filter(r => {
      match profile {
        Some(p) => r.spec().profiles.contains(p)
        None => true
      }
    })
    .map(r => r.to_json()),
  )
}

///|
/// docs/agent-guide.md の規則の表。scripts/check.sh が、agent-guide の印の間の表と比べる。
pub fn rules_markdown() -> String {
  let mark = (r : CheckRule, p : Profile) => {
    if r.spec().profiles.contains(p) {
      "○"
    } else {
      ""
    }
  }
  let buf = StringBuilder()
  buf.write_string(
    "| 規則 | 単位 | 直す | 既定 | report | data |\n|---|---|---|---|---|---|\n",
  )
  for r in CheckRule::all() {
    let s = r.spec()
    buf.write_string(
      "| `\{s.name}` | \{s.unit.name()} | \{s.fix.name()} | \{mark(r, Default)} | \{mark(r, Report)} | \{mark(r, Data)} |\n",
    )
  }
  buf.to_string()
}

///|
/// check の提案の選び方。
#derive(Eq, Debug)
pub(all) struct CheckOptions {
  /// 既定の組を選ぶ表の型
  profile : Profile
  /// 既定の組に足す規則
  rules : Array[CheckRule]
  /// 既定の組から引く規則。rules と両方にあれば引く
  no_rules : Array[CheckRule]
  /// 1 つの規則で出す提案の上限。summary の件数は上限で切る前の数
  limit : Int32
  /// 段 C の規則の閾値
  limits : LayoutLimits
}

///|
/// --profile も --rule も付けないとき。上限 100 は、取引先のブックでセルごとの規則が並んだとき、エージェントの読む量を
/// 抑えるため（設計の「出力の形の変わる所」）。
pub fn CheckOptions::default() -> CheckOptions {
  {
    profile: Default,
    rules: [],
    no_rules: [],
    limit: 100,
    limits: LayoutLimits::default(),
  }
}

///|
/// 当てる規則。profile の既定の組に rules を足し、no_rules を引く。CheckRule::all の順。
pub fn CheckOptions::selected(self : CheckOptions) -> Array[CheckRule] {
  CheckRule::all().filter(r => {
    (r.spec().profiles.contains(self.profile) || self.rules.contains(r)) &&
    !self.no_rules.contains(r)
  })
}

///|
/// 本文（POST /api/read の check）の欄。parse_check_options で読み戻すと同じ値になる。
fn CheckOptions::put_json(self : CheckOptions, o : Map[String, Json]) -> Unit {
  o["profile"] = Json::string(self.profile.name())
  o["rules"] = Json::array(self.rules.map(r => Json::string(r.spec().name)))
  o["no_rules"] = Json::array(
    self.no_rules.map(r => Json::string(r.spec().name)),
  )
  o["limit"] = Json::number(self.limit.to_double())
  self.limits.put_json(o)
}

///|
/// 規則の名前の並び（`a,b` を分けたもの）を読む。知らない名前は Err（`xcel rules` を見るよう書く）。
pub fn parse_rule_names(
  names : Array[String],
) -> Result[Array[CheckRule], String] {
  let out = []
  for n in names {
    match CheckRule::parse(n) {
      Some(r) => out.push(r)
      None =>
        return Err(
          "知らない規則: \{n}。規則の名前は xcel rules で見る",
        )
    }
  }
  Ok(out)
}

///|
/// 本文の check の欄を読む。欄が無ければ CheckOptions::default の値。
fn parse_check_options(o : Map[String, Json]) -> Result[CheckOptions, String] {
  let d = CheckOptions::default()
  let profile = match o.get("profile") {
    None | Some(Null) => d.profile
    Some(String(s)) =>
      match Profile::parse(s) {
        Some(p) => p
        None => return Err("知らない profile: \{s}（report か data）")
      }
    Some(_) => return Err("profile は文字")
  }
  let names = (k : String) => {
    match o.get(k) {
      None | Some(Null) => Ok([])
      Some(Array(a)) => {
        let out = []
        for v in a {
          guard v is String(s) else {
            return Err("\{k} は規則の名前の配列")
          }
          out.push(s)
        }
        parse_rule_names(out)
      }
      Some(_) => Err("\{k} は規則の名前の配列")
    }
  }
  let rules = match names("rules") {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  let no_rules = match names("no_rules") {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  let limit = match o.get("limit") {
    None | Some(Null) => d.limit
    Some(Number(n, ..)) if n >= 1.0 && n == n.floor() && n < 2147483648.0 =>
      n.to_int()
    Some(_) => return Err("limit は 1 以上の整数")
  }
  let limits = match parse_layout_limits(o) {
    Ok(l) => l
    Err(e) => return Err(e)
  }
  Ok({ profile, rules, no_rules, limit, limits, })
}
