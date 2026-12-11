///|
/// 入力規則と条件付き書式の規則の JSON。読む形（xcel validations、xcel cf --rules）と書く形（xcel set-validation、
/// xcel set-cf、POST /api/validations と /api/cf）を同じ形にし、読んだ規則 1 つをそのまま直して書けるようにする。
/// 式は `=` を付けない綴りで、読むときは display_formula の綴りで返す。式が読めるかはここでは確かめない（呼ぶ側が
/// @formula で確かめる。view は core のほかに依存しないため）。

///|
fn comparison_fields(obj : Map[String, Json], c : @core.Comparison) -> Unit {
  obj["operator"] = Json::string(c.operator())
  obj["formulas"] = Json::array(
    c.formulas().map(f => Json::string(@formula.display_formula(f))),
  )
}

///|
fn ranges_json(ranges : Array[@core.Range]) -> Json {
  Json::array(ranges.map(r => Json::string(r.to_a1())))
}

///|
fn message_json(m : @core.ValidationMessage) -> Json {
  { "title": Json::string(m.title), "text": Json::string(m.text) }
}

///|
fn error_style_name(s : @core.ErrorStyle) -> String {
  match s {
    Stop => "stop"
    Warning => "warning"
    Information => "information"
  }
}

///|
/// 入力規則 1 つの読む形。index はシートの中の順（0 から）。ev を渡すと、選択肢の規則に choices（展開した値。
/// 別のシートの範囲や名前も展開し、空のセルは入れない）か、展開できなければ choices_error（理由）を足す。
pub fn validation_json(
  v : @core.DataValidation,
  index : Int32,
  ev? : @core.ValidationEvaluator,
) -> Json {
  let obj : Map[String, Json] = {
    "index": Json::number(index.to_double()),
    "ranges": ranges_json(v.ranges),
  }
  match v.kind {
    AnyValue => obj["type"] = Json::string("any")
    List(src) => {
      obj["type"] = Json::string("list")
      obj["source"] = Json::string(@formula.display_formula(src))
    }
    Whole(c) => {
      obj["type"] = Json::string("whole")
      comparison_fields(obj, c)
    }
    Decimal(c) => {
      obj["type"] = Json::string("decimal")
      comparison_fields(obj, c)
    }
    Date(c) => {
      obj["type"] = Json::string("date")
      comparison_fields(obj, c)
    }
    Time(c) => {
      obj["type"] = Json::string("time")
      comparison_fields(obj, c)
    }
    TextLength(c) => {
      obj["type"] = Json::string("text_length")
      comparison_fields(obj, c)
    }
    Custom(f) => {
      obj["type"] = Json::string("custom")
      obj["formula"] = Json::string(@formula.display_formula(f))
    }
  }
  obj["allow_blank"] = Json::boolean(v.allow_blank)
  obj["show_dropdown"] = Json::boolean(v.show_dropdown)
  obj["error_style"] = Json::string(error_style_name(v.error_style))
  obj["show_prompt"] = Json::boolean(v.show_prompt)
  obj["show_error"] = Json::boolean(v.show_error)
  if v.prompt is Some(m) {
    obj["prompt"] = message_json(m)
  }
  if v.error is Some(m) {
    obj["error"] = message_json(m)
  }
  if ev is Some(ev) {
    match v.choices(ev) {
      Some(Ok(values)) => obj["choices"] = Json::array(values.map(value_json))
      Some(Err(reason)) => obj["choices_error"] = Json::string(reason)
      None => ()
    }
  }
  Json::object(obj)
}

///|
/// 条件付き書式の書式（dxf）の読む形。色は #RRGGBB にする。5 つの欄を全部出し、書かれていない項目は null にする
/// （bold: false の「太字を外す」と、指定の無いことを分けるため）。
fn diff_format_json(d : @core.DiffFormat, ctx : @core.ColorContext) -> Json {
  let opt = (s : String?) => {
    match s {
      Some(s) => Json::string(s)
      None => Json::null()
    }
  }
  let opt_bool = (b : Bool?) => {
    match b {
      Some(b) => Json::boolean(b)
      None => Json::null()
    }
  }
  let fill = match d.fill {
    Some(Solid(c)) => opt(c.to_hex(ctx))
    Some(NoFill) => Json::string("none")
    Some(Other(name)) => Json::string(name)
    None => Json::null()
  }
  {
    "fill": fill,
    "font_color": opt(d.font_color.bind(c => c.to_hex(ctx))),
    "bold": opt_bool(d.bold),
    "italic": opt_bool(d.italic),
    "num_fmt": opt(d.num_fmt),
  }
}

///|
/// 条件付き書式の規則 1 つの読む形。dxf はブックの書式の表の番号で、format はその中身（dxf が無いか、表の外を
/// 指せば両方 null）。format は 5 つの項目しか出さないので、書き戻すときは dxf の番号で元の書式を指す。
pub fn cf_rule_json(e : @core.CfEntry, styles : @core.StyleTable) -> Json {
  let r = e.rule
  let obj : Map[String, Json] = {
    "priority": Json::number(r.priority.to_double()),
    "ranges": ranges_json(e.ranges),
  }
  match r.kind {
    Expression(f) => {
      obj["type"] = Json::string("expression")
      obj["formula"] = Json::string(@formula.display_formula(f))
    }
    CellIs(c) => {
      obj["type"] = Json::string("cell_is")
      comparison_fields(obj, c)
    }
    DuplicateValues => obj["type"] = Json::string("duplicate_values")
    UniqueValues => obj["type"] = Json::string("unique_values")
    Unsupported(t) => {
      obj["type"] = Json::string("other")
      obj["xlsx_type"] = Json::string(t)
    }
  }
  obj["stop_if_true"] = Json::boolean(r.stop_if_true)
  match r.dxf.bind(i => styles.dxfs.get(i).map(d => (i, d))) {
    Some((i, d)) => {
      obj["dxf"] = Json::number(i.to_double())
      obj["format"] = diff_format_json(d, styles.colors())
    }
    None => {
      obj["dxf"] = Json::null()
      obj["format"] = Json::null()
    }
  }
  Json::object(obj)
}

///|
/// 式の欄の文字。先頭の `=` は外す。空は断る。
fn formula_field(o : Map[String, Json], key : String) -> Result[String, String] {
  guard o.get(key) is Some(String(s)) else {
    return Err("\{key} に式を文字で書く")
  }
  let t = match s.strip_prefix("=") {
    Some(rest) => rest.to_owned()
    None => s
  }
  guard t.trim() != "" else { return Err("\{key} の式が空") }
  Ok(t)
}

///|
fn ranges_field(o : Map[String, Json]) -> Result[Array[@core.Range], String] {
  guard o.get("ranges") is Some(Array(items)) && items.length() > 0 else {
    return Err("ranges に範囲の配列（[\"B2:B30\"]）を書く")
  }
  let out = []
  for item in items {
    guard item is String(s) && @core.Range::parse(s) is Some(r) else {
      return Err(
        "ranges の要素は範囲（B2:B30）の文字にする: \{item.stringify()}",
      )
    }
    out.push(r)
  }
  Ok(out)
}

///|
fn bool_field(
  o : Map[String, Json],
  key : String,
  default : Bool,
) -> Result[Bool, String] {
  match o.get(key) {
    None | Some(Null) => Ok(default)
    Some(True) => Ok(true)
    Some(False) => Ok(false)
    Some(_) => Err("\{key} は true か false にする")
  }
}

///|
/// operator と formulas の比べ。operator を省くと between（Excel の入力規則の既定）。
fn comparison_field(o : Map[String, Json]) -> Result[@core.Comparison, String] {
  let op = match o.get("operator") {
    None | Some(Null) => "between"
    Some(String(s)) => s
    Some(_) => return Err("operator は文字にする")
  }
  guard o.get("formulas") is Some(Array(items)) else {
    return Err("formulas に式の配列を書く")
  }
  let fs = []
  for item in items {
    guard item is String(s) else {
      return Err("formulas の要素は式の文字にする")
    }
    let t = match s.strip_prefix("=") {
      Some(rest) => rest.to_owned()
      None => s
    }
    guard t.trim() != "" else { return Err("formulas に空の式がある") }
    fs.push(t)
  }
  guard @core.comparison_operators.contains(op) else {
    let names = @core.comparison_operators.join("、")
    return Err("operator は \{names} のどれか: \{op}")
  }
  match @core.Comparison::of_operator(op, fs) {
    Some(c) => Ok(c)
    None => {
      let want = if op == "between" || op == "notBetween" { 2 } else { 1 }
      Err("operator \{op} の formulas は式を \{want} つ書く")
    }
  }
}

///|
/// type に合わない欄があれば断る（エージェントが type を変えたのに古い欄を残した、を見つけるため）。
fn reject_fields(
  o : Map[String, Json],
  kind : String,
  keys : Array[String],
) -> Result[Unit, String] {
  for k in keys {
    if o.get(k) is Some(v) && !(v is Null) {
      return Err("type \{kind} の規則に \{k} は書けない")
    }
  }
  Ok(())
}

///|
fn message_field(
  o : Map[String, Json],
  key : String,
) -> Result[@core.ValidationMessage?, String] {
  match o.get(key) {
    None | Some(Null) => Ok(None)
    Some(Object(m)) => {
      let text = (k : String) => {
        match m.get(k) {
          None | Some(Null) => Ok("")
          Some(String(s)) => Ok(s)
          Some(_) => Err("\{key}.\{k} は文字にする")
        }
      }
      let title = match text("title") {
        Ok(t) => t
        Err(e) => return Err(e)
      }
      let body = match text("text") {
        Ok(t) => t
        Err(e) => return Err(e)
      }
      Ok(Some({ title, text: body, }))
    }
    Some(_) => Err("\{key} は {\"title\", \"text\"} にする")
  }
}

///|
/// 入力規則 1 つの書く形（validation_json と同じ形）を読む。index、choices、choices_error は読むだけの欄なので見ない。
/// 省いた欄は Excel の画面で規則を作ったときの既定（空を許す、ドロップダウンを出す、停止、メッセージを出す）にする。
pub fn parse_validation(j : Json) -> Result[@core.DataValidation, String] {
  guard j is Object(o) else {
    return Err("規則は JSON のオブジェクトで書く")
  }
  let ranges = match ranges_field(o) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  guard o.get("type") is Some(String(kind)) else {
    return Err(
      "type に any、list、whole、decimal、date、time、text_length、custom のどれかを書く",
    )
  }
  let compare = ["source", "formula"]
  let others = ["operator", "formulas"]
  let checked : Result[@core.ValidationKind, String] = match kind {
    "any" =>
      reject_fields(o, kind, compare + others).map(_ => {
        @core.ValidationKind::AnyValue
      })
    "list" =>
      reject_fields(o, kind, ["formula"] + others).bind(_ => {
        formula_field(o, "source").map(s => @core.ValidationKind::List(s))
      })
    "custom" =>
      reject_fields(o, kind, ["source"] + others).bind(_ => {
        formula_field(o, "formula").map(f => @core.ValidationKind::Custom(f))
      })
    "whole" | "decimal" | "date" | "time" | "text_length" =>
      reject_fields(o, kind, compare).bind(_ => {
        comparison_field(o).map(c => {
          match kind {
            "whole" => @core.ValidationKind::Whole(c)
            "decimal" => Decimal(c)
            "date" => Date(c)
            "time" => Time(c)
            _ => TextLength(c)
          }
        })
      })
    _ =>
      Err(
        "type は any、list、whole、decimal、date、time、text_length、custom のどれか: \{kind}",
      )
  }
  let kind = match checked {
    Ok(k) => k
    Err(e) => return Err(e)
  }
  let error_style : @core.ErrorStyle = match o.get("error_style") {
    None | Some(Null) | Some(String("stop")) => Stop
    Some(String("warning")) => Warning
    Some(String("information")) => Information
    Some(_) =>
      return Err("error_style は stop、warning、information のどれか")
  }
  let flag = (key : String) => bool_field(o, key, true)
  let allow_blank = match flag("allow_blank") {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let show_dropdown = match flag("show_dropdown") {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let show_prompt = match flag("show_prompt") {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let show_error = match flag("show_error") {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let prompt = match message_field(o, "prompt") {
    Ok(m) => m
    Err(e) => return Err(e)
  }
  let error = match message_field(o, "error") {
    Ok(m) => m
    Err(e) => return Err(e)
  }
  Ok({
    ranges,
    kind,
    allow_blank,
    show_dropdown,
    error_style,
    show_prompt,
    show_error,
    prompt,
    error,
  })
}

///|
/// 条件付き書式の規則が当てる書式。
#derive(Eq, Debug)
pub(all) enum CfFormat {
  NoFormat
  /// ブックの書式の表にある書式の番号（読む形の dxf）。罫線のように format に出ない項目も元のまま当てる
  Dxf(Int32)
  /// 中身で書いた書式。番号は呼ぶ側が StyleTable::with_dxf で決める
  New(@core.DiffFormat)
}

///|
/// 条件付き書式の規則 1 つの書く形。
#derive(Eq, Debug)
pub(all) struct CfRuleSpec {
  ranges : Array[@core.Range]
  kind : @core.CfKind
  /// 省くと、足すときは最後、置き換えるときは元の番号
  priority : Int32?
  stop_if_true : Bool
  format : CfFormat
}

///|
fn color_field(
  o : Map[String, Json],
  key : String,
) -> Result[@core.Color?, String] {
  match o.get(key) {
    None | Some(Null) => Ok(None)
    Some(String(s)) if s.has_prefix("#") && s.length() == 7 =>
      match @core.parse_argb_hex(s.exact_view(start=1)) {
        Some(v) => Ok(Some(Rgb(v)))
        None => Err("format.\{key} は #RRGGBB にする: \{s}")
      }
    Some(_) => Err("format.\{key} は #RRGGBB にする")
  }
}

///|
fn format_field(o : Map[String, Json]) -> Result[@core.DiffFormat?, String] {
  let f = match o.get("format") {
    None | Some(Null) => return Ok(None)
    Some(Object(f)) => f
    Some(_) =>
      return Err(
        "format は {\"fill\", \"font_color\", \"bold\", \"italic\", \"num_fmt\"} か null にする",
      )
  }
  for k, _ in f {
    guard ["fill", "font_color", "bold", "italic", "num_fmt"].contains(k) else {
      return Err("format に \{k} は書けない")
    }
  }
  let fill : @core.Fill? = match f.get("fill") {
    Some(String("none")) => Some(NoFill)
    _ =>
      match color_field(f, "fill") {
        Ok(c) => c.map(c => @core.Fill::Solid(c))
        Err(e) => return Err(e)
      }
  }
  let font_color = match color_field(f, "font_color") {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let opt_bool = (key : String) => {
    match f.get(key) {
      None | Some(Null) => Ok(None)
      Some(True) => Ok(Some(true))
      Some(False) => Ok(Some(false))
      Some(_) => Err("format.\{key} は true か false にする")
    }
  }
  let bold = match opt_bool("bold") {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let italic = match opt_bool("italic") {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let num_fmt = match f.get("num_fmt") {
    None | Some(Null) => None
    Some(String(s)) if s != "" => Some(s)
    Some(_) => return Err("format.num_fmt は表示の形式の文字にする")
  }
  Ok(Some({ num_fmt, bold, italic, font_color, fill, }))
}

///|
/// 条件付き書式の規則 1 つの書く形（cf_rule_json と同じ形）を読む。type が other の規則は中身を書けないので断る。
/// 書式は、dxf があればその番号の書式（format は省くか、読む形と同じ中身にする。違えば、format を変えたのに
/// dxf を残した書き方なので断る）。dxf が無ければ format の中身。
pub fn parse_cf_rule(
  j : Json,
  styles : @core.StyleTable,
) -> Result[CfRuleSpec, String] {
  guard j is Object(o) else {
    return Err("規則は JSON のオブジェクトで書く")
  }
  let ranges = match ranges_field(o) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  guard o.get("type") is Some(String(kind)) else {
    return Err(
      "type に expression、cell_is、duplicate_values、unique_values のどれかを書く",
    )
  }
  let checked : Result[@core.CfKind, String] = match kind {
    "expression" =>
      reject_fields(o, kind, ["operator", "formulas"]).bind(_ => {
        formula_field(o, "formula").map(f => @core.CfKind::Expression(f))
      })
    "cell_is" =>
      reject_fields(o, kind, ["formula"]).bind(_ => {
        match o.get("operator") {
          Some(String(_)) =>
            comparison_field(o).map(c => @core.CfKind::CellIs(c))
          _ => Err("cell_is の規則は operator を書く")
        }
      })
    "duplicate_values" =>
      reject_fields(o, kind, ["formula", "operator", "formulas"]).map(_ => {
        @core.CfKind::DuplicateValues
      })
    "unique_values" =>
      reject_fields(o, kind, ["formula", "operator", "formulas"]).map(_ => {
        @core.CfKind::UniqueValues
      })
    "other" =>
      Err(
        "type other の規則（色のスケール、データバーなど）は中身を書けない。消すだけができる",
      )
    _ =>
      Err(
        "type は expression、cell_is、duplicate_values、unique_values のどれか: \{kind}",
      )
  }
  let kind = match checked {
    Ok(k) => k
    Err(e) => return Err(e)
  }
  let priority = match o.get("priority") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "priority") {
        Some(p) if p >= 1 => Some(p)
        _ => return Err("priority は 1 以上の整数にする")
      }
  }
  let stop_if_true = match bool_field(o, "stop_if_true", false) {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let format : CfFormat = match o.get("dxf") {
    None | Some(Null) =>
      match format_field(o) {
        Ok(Some(d)) => New(d)
        Ok(None) => NoFormat
        Err(e) => return Err(e)
      }
    Some(_) => {
      guard int_field(o, "dxf") is Some(i) && styles.dxfs.get(i) is Some(d) else {
        return Err(
          "dxf はブックの書式の番号（0 から \{styles.dxfs.length() - 1}）にする",
        )
      }
      match o.get("format") {
        None => ()
        Some(f) if f == diff_format_json(d, styles.colors()) => ()
        Some(_) =>
          return Err(
            "format が dxf \{i} の書式と違う。書式を変えるなら dxf を null にして format を書く",
          )
      }
      Dxf(i)
    }
  }
  Ok({ ranges, kind, priority, stop_if_true, format, })
}

///|
/// 規則の口の種類。
#derive(Eq, Debug)
pub(all) enum RuleOp {
  /// 入力規則。index で指す
  Validation
  /// 条件付き書式の規則。priority で指す
  Cf
}

///|
/// 規則を指す欄の名前。入力規則は index、条件付き書式は priority。
pub fn rule_key(op : RuleOp) -> String {
  match op {
    Validation => "index"
    Cf => "priority"
  }
}

///|
/// 規則の編集。規則（JSON）は口ごとに parse_validation か parse_cf_rule で読む（読み方が口で違うので、ここでは
/// JSON のまま持つ）。番号は入力規則なら index、条件付き書式なら priority。
#derive(Eq, Debug)
pub(all) enum RuleAction {
  Add(Json)
  Replace(Int32, Json)
  Delete(Int32)
}

///|
/// 返事の op。
pub fn RuleAction::name(self : RuleAction) -> String {
  match self {
    Add(_) => "add"
    Replace(_, _) => "replace"
    Delete(_) => "delete"
  }
}

///|
/// POST /api/validations と /api/cf の本文。`{"sheet", "index" か "priority"?, "rule": 規則 か null, "expect"?: 規則, "base"?}`。
/// 番号が無ければ足し、あれば rule で置き換えるか、rule が null なら消す。
/// expect は、置き換えるか消すときに、送る側が読んだその番号の規則（読む形のまま）。今の規則と違えば断る
/// （rule_expect_matches）。読んだ後にほかで規則が足されるか消されると番号がずれ、別の規則を書き換えるため。
/// 規則は丸ごと送るので、同じ規則へのほかの直しも上書きする。省けば比べない。
#derive(Eq, Debug)
pub(all) struct RuleBody {
  sheet : String
  action : RuleAction
  expect : Json?
  base : Int32?
}

///|
/// 読む形で比べない欄。index は番号（中身で比べる）、choices と choices_error はセルの値から作る。
let rule_expect_ignored : Array[String] = ["index", "choices", "choices_error"]

///|
/// expect（読んだ規則の読む形）が、今の規則の読む形 now と同じか。rule_expect_ignored の欄は見ない。
/// 欄の順は問わない。
pub fn rule_expect_matches(expect : Json, now : Json) -> Bool {
  guard expect is Object(e) && now is Object(n) else { return false }
  let keep = (m : Map[String, Json]) => {
    let out : Map[String, Json] = Map([])
    for k, v in m {
      if !rule_expect_ignored.contains(k) {
        out[k] = v
      }
    }
    Json::object(out)
  }
  json_same(keep(e), keep(n))
}

///|
/// 2 つの JSON が同じか。オブジェクトは欄の順を問わない。
fn json_same(a : Json, b : Json) -> Bool {
  match (a, b) {
    (Object(x), Object(y)) => {
      if x.length() != y.length() {
        return false
      }
      for k, v in x {
        guard y.get(k) is Some(w) && json_same(v, w) else { return false }
      }
      true
    }
    (Array(x), Array(y)) => {
      if x.length() != y.length() {
        return false
      }
      for i, v in x {
        if !json_same(v, y[i]) {
          return false
        }
      }
      true
    }
    _ => a == b
  }
}

///|
pub fn parse_rule_body(j : Json, op : RuleOp) -> Result[RuleBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  let key = rule_key(op)
  let at = match o.get(key) {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, key) {
        Some(i) => Some(i)
        None => return Err("\{key} は 0 以上の整数にする")
      }
  }
  let rule = match o.get("rule") {
    None | Some(Null) => None
    Some(Object(_) as r) => Some(r)
    Some(_) =>
      return Err("rule は規則のオブジェクトか null にする")
  }
  let action : RuleAction = match (at, rule) {
    (None, Some(r)) => Add(r)
    (Some(i), Some(r)) => Replace(i, r)
    (Some(i), None) => Delete(i)
    (None, None) =>
      return Err("足すなら rule を、消すなら \{key} を書く")
  }
  let expect = match o.get("expect") {
    None | Some(Null) => None
    Some(Object(_) as e) => {
      if action is Add(_) {
        return Err(
          "expect は置き換えるか消すとき（\{key} と一緒）だけ書く",
        )
      }
      Some(e)
    }
    Some(_) =>
      return Err("expect は読んだ規則のオブジェクトにする")
  }
  let base = match o.get("base") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "base") {
        Some(b) => Some(b)
        None =>
          return Err("base に読んだ版（0 以上の整数）を書く")
      }
  }
  Ok({ sheet, action, expect, base, })
}

///|
pub fn RuleBody::to_json(self : RuleBody, op : RuleOp) -> Json {
  let (at, rule) = match self.action {
    Add(r) => (None, r)
    Replace(i, r) => (Some(i), r)
    Delete(i) => (Some(i), Json::null())
  }
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "rule": rule,
  }
  if at is Some(i) {
    o[rule_key(op)] = Json::number(i.to_double())
  }
  if self.expect is Some(e) {
    o["expect"] = e
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// 値の JSON。空は null、エラー値は #N/A のような文字。
pub fn value_json(v : @core.Value) -> Json {
  match v {
    Empty => Json::null()
    Number(x) => Json::number(x)
    Text(s) => Json::string(s)
    Bool(b) => Json::boolean(b)
    Error(e) => Json::string(e.to_excel())
  }
}

///|
/// POST /api/validations と /api/cf の返事（event: rules の data も同じ形）。サーバーは to_json で書き、画面は event の data を
/// of_json で読む。
/// `{"version", "sheet", "kind": "validation"|"cf", "op": "add"|"replace"|"delete", "before"?: 前の規則, "rule"?: 書いた規則}`。
/// before は置き換えか消した規則の読む形で、エージェントが元に戻すときの手がかり（規則の変更は xcel changes に入らない）。
/// 今と同じ中身への置き換えは、rule に before と同じものを入れる。
#derive(Eq, Debug)
pub(all) struct RuleReply {
  version : Int32
  sheet : String
  kind : RuleOp
  /// RuleAction::name の綴り
  action : String
  before : Json?
  rule : Json?
}

///|
pub fn RuleReply::to_json(self : RuleReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "kind": Json::string(
      match self.kind {
        Validation => "validation"
        Cf => "cf"
      },
    ),
    "op": Json::string(self.action),
  }
  if self.before is Some(b) {
    o["before"] = b
  }
  if self.rule is Some(r) {
    o["rule"] = r
  }
  Json::object(o)
}

///|
pub fn RuleReply::of_json(j : Json) -> Result[RuleReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let sheet = match reply_text(o, "sheet") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let kind = match o.get("kind") {
    Some(String("validation")) => RuleOp::Validation
    Some(String("cf")) => Cf
    _ => return Err("kind が validation でも cf でもない")
  }
  let action = match o.get("op") {
    Some(String("add" | "replace" | "delete" as a)) => a
    _ => return Err("op が add、replace、delete のどれでもない")
  }
  Ok({
    version,
    sheet,
    kind,
    action,
    before: o.get("before"),
    rule: o.get("rule"),
  })
}
