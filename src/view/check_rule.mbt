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
}

///|
/// 1 件の提案が何を指すか。設計の単位はブック、シート、表、列、行、セルで、規則を足す段で使う単位を足す。
#derive(Eq, Debug)
pub(all) enum RuleUnit {
  Cell
}

///|
/// 規則に当たったものを直せるか。設計の値は、書式だけを直す、値を直す、案だけ、直し方を出さない、の 4 つで、
/// xcel fix を足す段で残りを足す。
#derive(Eq, Debug)
pub(all) enum Fixability {
  /// 直さない。直し方の案を出すだけ
  Proposes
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
  }
}

///|
/// 全部の規則。提案と `xcel rules` の並びはこの順。
pub fn CheckRule::all() -> Array[CheckRule] {
  [InconsistentFormula, OmitsAdjacent]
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
    Cell => "cell"
  }
}

///|
/// 返事の fix の綴り。
pub fn Fixability::name(self : Fixability) -> String {
  match self {
    Proposes => "propose"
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
}

///|
/// --profile も --rule も付けないとき。上限 100 は、取引先のブックでセルごとの規則が並んだとき、エージェントの読む量を
/// 抑えるため（設計の「出力の形の変わる所」）。
pub fn CheckOptions::default() -> CheckOptions {
  { profile: Default, rules: [], no_rules: [], limit: 100, }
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
  Ok({ profile, rules, no_rules, limit, })
}
