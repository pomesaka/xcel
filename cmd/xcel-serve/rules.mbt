///|
/// POST /api/validations と /api/cf。本文の形は @view.parse_rule_body、規則の形は @view.parse_validation と
/// @view.parse_cf_rule（読む形の xcel validations、xcel cf --rules と同じ）。返すのは（状態の番号, 返事, event: rules で流すか）。
/// 返事は `{"version", "sheet", "kind": "validation"|"cf", "op": "add"|"replace"|"delete", "before"?: 前の規則, "rule"?: 書いた規則}`。
/// before は置き換えか消した規則の読む形で、エージェントが元に戻すときの手がかり（規則の変更は xcel changes に入らない）。
/// 規則は値を変えないので計算し直さない。今と同じ中身への置き換えは、版を上げず流さない。断るとき（4xx）は何も変えない。
/// シートの拡張に x14 の規則があれば断る（範囲の重なりと priority を、見えない規則と比べられないため）。
/// 本文の expect が、指した番号の今の規則と違えば 409（rule_changed）。
fn handle_rules(
  state : State,
  edits : Edits,
  op : @view.RuleOp,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_rule_body(j, op) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  if check_base(edits, req.base) is Some(r) {
    return (r.status, error_json(r.message), false)
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return (404, error_json("シートが無い: " + req.sheet), false)
  }
  if state.opened is File(book~, ..) {
    let x14 = book.rule_extensions(sheet.name()) catch {
      e =>
        return (
          500,
          error_json("シートの拡張を読めない: \{e}"),
          false,
        )
    }
    if x14 {
      return (
        409,
        error_json(
          "シート \{sheet.name()} は拡張（x14）の条件付き書式か入力規則を持つので、規則を変えられない",
        ),
        false,
      )
    }
  }
  let result = match op {
    Validation => apply_validation(state, sheet, req.action, req.expect)
    Cf => apply_cf(state, sheet, req.action, req.expect)
  }
  match result {
    Err(r) => (r.status, error_json(r.message), false)
    Ok((reply, changed)) => {
      if changed {
        edits.version += 1
        // 条件付き書式の表と評価器はシートの規則から作るので、作り直させる
        state.cf.remove(sheet.name())
      }
      reply["version"] = Json::number(edits.version.to_double())
      reply["sheet"] = Json::string(sheet.name())
      reply["kind"] = Json::string(
        match op {
          Validation => "validation"
          Cf => "cf"
        },
      )
      reply["op"] = Json::string(req.action.name())
      (200, Json::object(reply), changed)
    }
  }
}

///|
/// 規則の式を書けないときの断り。式を替える関数（map_formulas）の中から外へ出すのに使う。
priv suberror RuleRefused {
  RuleRefused(Refused)
}

///|
/// 書く式の綴り。読めない式は断る。読む形の綴り（display_formula）が old のどれかと同じなら old の綴りを残す
/// （`_xlfn.` などの接頭辞を外して読んだ規則をそのまま書き戻したときに、ファイルの式を変えないため）。
fn rule_formula(text : String, old : Array[String]) -> String raise RuleRefused {
  for o in old {
    if @formula.display_formula(o) == text {
      return o
    }
  }
  let expr = @formula.parse(text) catch {
    e =>
      raise RuleRefused({
        status: 400,
        message: "式が読めない: =\{text}（\{@debug.to_string(e)}）",
      })
  }
  expr.to_formula()
}

///|
fn model_refused(e : @core.ModelError) -> Refused {
  match e {
    NoRule(r) => { status: 404, message: "規則が無い: \{r}", }
    OverlappingValidation(a, b) =>
      {
        status: 409,
        message: "範囲 \{a.to_a1()} がほかの入力規則の範囲 \{b.to_a1()} と重なる（1 つのセルに入力規則は 1 つ）",
      }
    EmptyRanges => { status: 400, message: "ranges が空", }
    OutOfBounds(m) =>
      { status: 400, message: "範囲がシートの端の外: \{m}", }
    other =>
      {
        status: 500,
        message: "規則の編集が想定しない誤りで断られた: \{@debug.to_string(other)}",
      }
  }
}

///|
/// expect が今の規則の読む形 now と違うときの断り。
fn rule_changed(expect : Json?, now : Json) -> Refused? {
  match expect {
    Some(e) if !@view.rule_expect_matches(e, now) =>
      Some({
        status: 409,
        message: "規則が読んだ後に変わった（番号がずれたか、中身が直された）。規則を読み直して送る",
      })
    _ => None
  }
}

///|
fn apply_validation(
  state : State,
  sheet : @core.Sheet,
  action : @view.RuleAction,
  expect : Json?,
) -> Result[(Map[String, Json], Bool), Refused] {
  let ev = () => state.calc.validation_evaluator(sheet.name())
  let find = (i : Int32) => {
    match sheet.validations().get(i) {
      Some(v) =>
        match rule_changed(expect, @view.validation_json(v, i)) {
          Some(r) => Err(r)
          None => Ok(v)
        }
      None =>
        Err({ status: 404, message: "入力規則が無い: index \{i}", })
    }
  }
  let reply : Map[String, Json] = Map([])
  let (at, j) = match action {
    Add(j) => (None, j)
    Replace(i, j) => (Some(i), j)
    Delete(i) => {
      // 選択肢を展開するので、消す前に読む形にする
      match find(i) {
        Ok(v) => reply["before"] = @view.validation_json(v, i, ev=ev())
        Err(r) => return Err(r)
      }
      guard sheet.remove_validation(i) is Ok(_) else {
        abort("確かめた入力規則を消せない: \{i}")
      }
      return Ok((reply, true))
    }
  }
  let before = match at {
    Some(i) =>
      match find(i) {
        Ok(v) => Some(v)
        Err(r) => return Err(r)
      }
    None => None
  }
  let parsed = match @view.parse_validation(j) {
    Ok(v) => v
    Err(m) => return Err({ status: 400, message: m, })
  }
  let old = match before {
    Some(b) => b.kind.formulas()
    None => []
  }
  let kind = parsed.kind.map_formulas(t => rule_formula(t, old)) catch {
    RuleRefused(r) => return Err(r)
  }
  let v = { ..parsed, kind, }
  if before is Some(b) {
    reply["before"] = @view.validation_json(b, at.unwrap(), ev=ev())
    if b == v {
      reply["rule"] = reply["before"]
      return Ok((reply, false))
    }
  }
  match sheet.put_validation(at, v) {
    Ok(_) => ()
    Err(e) => return Err(model_refused(e))
  }
  let index = at.unwrap_or(sheet.validations().length() - 1)
  reply["rule"] = @view.validation_json(v, index, ev=ev())
  Ok((reply, true))
}

///|
fn apply_cf(
  state : State,
  sheet : @core.Sheet,
  action : @view.RuleAction,
  expect : Json?,
) -> Result[(Map[String, Json], Bool), Refused] {
  // priority で規則を 1 つに決められないと、before と置き換える規則が食い違う
  if sheet.duplicate_cf_priorities() is [p, ..] {
    return Err({
      status: 409,
      message: "シート \{sheet.name()} は priority \{p} を持つ条件付き書式の規則が 2 つ以上あるので、規則を priority で指して変えられない",
    })
  }
  let styles = state.book.styles
  let find = (p : Int32) => {
    match sheet.cf_rules().search_by(e => e.rule.priority == p) {
      Some(k) => {
        let e = sheet.cf_rules()[k]
        match rule_changed(expect, @view.cf_rule_json(e, styles)) {
          Some(r) => Err(r)
          None => Ok(e)
        }
      }
      None =>
        Err({
          status: 404,
          message: "条件付き書式の規則が無い: priority \{p}",
        })
    }
  }
  let reply : Map[String, Json] = Map([])
  let (at, j) = match action {
    Add(j) => (None, j)
    Replace(p, j) => (Some(p), j)
    Delete(p) => {
      if find(p) is Err(r) {
        return Err(r)
      }
      guard sheet.remove_cf_rule(p) is Ok(e) else {
        abort("確かめた条件付き書式の規則を消せない: \{p}")
      }
      reply["before"] = @view.cf_rule_json(e, styles)
      return Ok((reply, true))
    }
  }
  let before = match at {
    Some(p) =>
      match find(p) {
        Ok(e) => Some(e)
        Err(r) => return Err(r)
      }
    None => None
  }
  let spec = match @view.parse_cf_rule(j, styles) {
    Ok(s) => s
    Err(m) => return Err({ status: 400, message: m, })
  }
  if before is Some(b) && b.rule.kind is Unsupported(t) {
    return Err({
      status: 409,
      message: "規則 \{b.rule.priority} は \{t} で中身を書けないので置き換えられない。消すことはできる",
    })
  }
  let priority = match (at, spec.priority) {
    (Some(p), Some(q)) if p != q =>
      return Err({
        status: 400,
        message: "priority \{p} の規則の置き換えに、違う priority \{q} が書かれている。並べ替えるなら消してから足す",
      })
    (Some(p), _) => p
    (None, Some(q)) => q
    (None, None) => sheet.next_cf_priority()
  }
  let old = match before {
    Some(b) => b.rule.kind.formulas()
    None => []
  }
  let kind = spec.kind.map_formulas(t => rule_formula(t, old)) catch {
    RuleRefused(r) => return Err(r)
  }
  // ファイルから読んだ dxf は、format に出ない項目（罫線など）を持ちうるので、中身が同じに見えても使い回さない。
  // 元の書式を使うときは、エージェントが dxf の番号で指す
  let reuse_from = match state.opened {
    File(book~, ..) => book.dxfs_read()
    _ => 0
  }
  // 新しい書式の番号は、規則を当ててから決める（断ったときに書式の表へ使わない dxf を残さないため）
  let dxf = match spec.format {
    NoFormat => None
    Dxf(i) => Some(i)
    New(d) =>
      match styles.find_dxf(d, reuse_from~) {
        Some(i) => Some(i)
        None => {
          if d.num_fmt is Some(_) {
            return Err({
              status: 400,
              message: "format.num_fmt を持つ新しい書式は書けない。ブックにある書式を使うなら、その dxf の番号を書く",
            })
          }
          if state.opened is File(book~, ..) && !book.has_styles() {
            return Err({
              status: 409,
              message: "ブックに styles.xml が無いので、条件付き書式の書式を足せない",
            })
          }
          Some(styles.dxfs.length())
        }
      }
  }
  let entry : @core.CfEntry = {
    ranges: spec.ranges,
    rule: { kind, priority, stop_if_true: spec.stop_if_true, dxf, },
  }
  if before is Some(b) {
    reply["before"] = @view.cf_rule_json(b, styles)
    if b == entry {
      reply["rule"] = reply["before"]
      return Ok((reply, false))
    }
  }
  match sheet.put_cf_rule(at, entry) {
    Ok(_) => ()
    Err(e) => return Err(model_refused(e))
  }
  if spec.format is New(d) {
    styles.with_dxf(d, reuse_from~) |> ignore
  }
  reply["rule"] = @view.cf_rule_json(entry, styles)
  Ok((reply, true))
}

///|
/// セル at に掛かる入力規則と、シートの中の番号。Excel は 1 つのセルに 1 つの規則しか許さないので、最初に見つかったもの
/// （@core.Sheet::validation_at と同じ決め。/api/cell と /api/validate は、確かめる規則と返す規則が食い違わないよう、ここだけを使う）。
fn validation_with_index(
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> (Int32, @core.DataValidation)? {
  for i, v in sheet.validations() {
    if v.ranges.iter().any(r => r.contains(at)) {
      return Some((i, v))
    }
  }
  None
}

///|
/// セル at に掛かる入力規則の読む形（@view.validation_json。選択肢を展開した choices を持つ）。規則が無ければ None。
/// GET /api/cell が返し、画面は選択肢の ▼ と、打った値を確かめるかを決めるのに使う。
fn validation_at_json(
  state : State,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> Json? {
  validation_with_index(sheet, at).map(p => {
    let ev = state.calc.validation_evaluator(sheet.name())
    @view.validation_json(p.1, p.0, ev~)
  })
}

///|
/// GET /api/validate。打った文字 input をセル at に書いたとしたら、掛かる入力規則に合うかを返す。書きはしない。
/// 画面が、打った値を書く前に、規則の error_style に従って断るか知らせるかを決める。Excel と同じく、規則を見るのは
/// 人がセルに打ったときだけで、貼り付け、フィル、CLI の書き込みは見ない。
/// 返事は `{"ok": true}`（合う。規則が無いか、show_error が偽で断らない規則も同じ）か、
/// `{"ok": false, "rule": 規則の読む形（choices は無い）}`（画面は rule の error_style と error で、断るか知らせるかを決める）。
/// 式は、セル at で評価した値を確かめる（Excel と同じ）。確かめられなければ `{"ok": null, "error": 理由}`。
fn validate_reply(
  state : State,
  sheet : @core.Sheet,
  at : @core.CellRef,
  input : String,
) -> Json {
  guard validation_with_index(sheet, at) is Some((index, v)) && v.show_error else {
    return { "ok": true }
  }
  let typed = @view.parse_input(
    input,
    date_system=state.book.date_system(),
    today=Some(state.now.floor().to_int()),
  )
  let value = match typed.entry {
    Value(x) => Ok(x)
    // 基準のセルを at にして、式の相対参照をずらさずに評価する
    Formula(f) =>
      (state.calc.validation_evaluator(sheet.name()).eval)(f, at, at)
  }
  // 規則の式（custom はふつう規則を掛けたセル自身を読む）は、at が打った値を持つとして評価する。ブックは書き換えない
  let checked = value.bind(x => {
    v.accepts(
      x,
      at,
      state.calc.validation_evaluator(sheet.name(), input={
        at,
        value: x,
        num_fmt: typed.num_fmt,
      }),
    )
  })
  match checked {
    Ok(true) => { "ok": true }
    // 画面が使うのは断り方（error_style、error）だけなので、選択肢は展開し直さない
    Ok(false) => { "ok": false, "rule": @view.validation_json(v, index) }
    Err(e) => { "ok": Json::null(), "error": Json::string(e) }
  }
}
