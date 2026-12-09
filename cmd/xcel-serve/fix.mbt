///|
/// POST /api/fix。本文の形は @view.parse_fix_body。受けた時点のブックで、名指した規則の当たるセルを @view.fix_edits で
/// 直しの並びにし、書式は POST /api/format と同じ with_checked で、値は POST /api/set と同じ apply_set（plan_write）で当てる。
/// 値と書式とシートが混ざっても、版は 1 つだけ上げる。直すものが無いか dry_run なら、何も変えず版を上げない。
/// 返事は `{"version", "sheet"?, "dry_run", "fixed", "skipped", "failed", "renamed"?}`。fixed は当てた直し（plan の並びで、
/// 書式は FixEdit::to_json に style_before と style_after を足したもの）、skipped は fix_edits が直さないと決めたセル、
/// failed は当てようとして書けなかったもの（set が書かなかったセルと、シートが断った書式）。sheet は直した最初のシート。
/// 版は当てる前に上げるので、どれも書けなかったときも 1 つ上がる（failed に理由が入る）。値の直しは書き手の記録（エージェントの変更の一覧）に入る。
/// 書式の直しは記録に入らない（format と同じ）。戻すときは fixed の style_before を POST /api/format の restore で当てる。
/// 断るとき（4xx）は何も変えない。
fn handle_fix(
  state : State,
  edits : Edits,
  body : String,
  writer~ : Writer,
) -> Result[Outcome, Refused] {
  let (req, fresh) = match
    admit_body(edits, body, @view.parse_fix_body, r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  if req.sheet is Some(name) && state.sheet_named(name) is Err(r) {
    return Err(r)
  }
  let plan = match
    @view.fix_edits(state.book, req.rules, sheet?=req.sheet, range?=req.range) {
    Ok(p) => p
    Err(m) => return Err(refused(400, m))
  }
  // 直しを書式と値に分ける（どちらも plan の並びのまま）
  let formats : Array[
    (
      Array[@view.CheckRule],
      String,
      @core.CellRef,
      @core.FormatPatch,
      @core.BorderPatch?,
    ),
  ] = []
  let values : Array[(Array[@view.CheckRule], String, @view.CellWrite)] = []
  for e in plan.edits {
    match e.1 {
      Format(sheet~, at~, patch~, border~) =>
        formats.push((e.0, sheet, at, patch, border))
      Value(sheet~, write~) => values.push((e.0, sheet, write))
    }
  }
  // styles.xml の無いブックは、足した書式を保存できない。値の直しだけなら受ける
  if !formats.is_empty() && !state.opened.can_add_formats() {
    return Err(
      refused(
        409, "styles.xml の無いブックなので、書式の直しを当てられない",
      ),
    )
  }
  // 書式の差分は、ブックを変える前に全部確かめる（途中で断って半分だけ直さない）
  let styles = state.book.styles
  let checked = []
  for f in formats {
    match styles.resolve_patch(f.3) {
      Ok(c) => checked.push(c)
      Err(Unsupported(m) | Invalid(m)) =>
        return Err(refused(400, "num_fmt: \{m}"))
    }
  }
  let first_sheet = match plan.edits {
    [] => req.sheet
    [e, ..] =>
      match e.1 {
        Format(sheet~, ..) | Value(sheet~, ..) => Some(sheet)
      }
  }
  let reply = (
    fixed : Array[Json],
    failed : Array[Json],
    renamed : Array[@view.TableRename],
  ) => {
    let o : Map[String, Json] = {
      "version": Json::number(edits.version.now.to_double()),
      "dry_run": Json::boolean(req.dry_run),
      "fixed": Json::array(fixed),
      "skipped": Json::array(plan.skipped.map(k => k.to_json())),
      "failed": Json::array(failed),
    }
    if first_sheet is Some(s) {
      o["sheet"] = Json::string(s)
    }
    if !renamed.is_empty() {
      o["renamed"] = Json::array(renamed.map(r => r.to_json()))
    }
    Json::object(o)
  }
  if req.dry_run || plan.edits.is_empty() {
    return Ok(Unchanged(reply(plan.edits.map(e => e.1.to_json(e.0)), [], [])))
  }
  let bumped = edits.version.bump(fresh)
  // 当てた直しの JSON。fixed は、当てたものだけを plan の並び（dry_run と同じ）で出す
  let applied_formats : Map[(String, @core.CellRef), Json] = Map([])
  let applied_values : Map[(String, @core.CellRef), Json] = Map([])
  // 書けなかったもの（set が書かなかったセル、シートが断った書式）。直さないと決めた skipped と分ける
  let failed : Array[Json] = []
  let renamed : Array[@view.TableRename] = []
  // 書式。シートごとに (番地, 後の番号) を集めて set_styles で書く
  let by_sheet : Map[String, Array[(@core.CellRef, @core.StyleId)]] = Map([])
  let format_items : Map[String, Array[(@core.CellRef, Json)]] = Map([])
  for i, f in formats {
    let (rules, sheet, at, patch, border) = f
    let before = match state.book.sheet(sheet).bind(s => s.get(at)) {
      Some(c) => c.style
      None => 0
    }
    let after = styles.with_checked(before, checked[i], border?)
    // 書式が変わらないセル（同じ書式に当たった）は書かず、fixed にも入れない
    guard after.value != before else { continue }
    by_sheet.get_or_init(sheet, () => []).push((at, after))
    let item = match
      @view.FixEdit::Format(sheet~, at~, patch~, border~).to_json(rules) {
      Object(o) => o.copy()
      _ => Map([])
    }
    item["style_before"] = Json::number(before.to_double())
    item["style_after"] = Json::number(after.value.to_double())
    format_items.get_or_init(sheet, () => []).push((at, Json::object(item)))
  }
  for p in by_sheet {
    // 番地は fix_edits がシートのセルから取ったので、シートの外にならない。届けば、版を上げた後なので断らず failed に入れる
    let refusal = match state.book.sheet(p.0) {
      Some(s) =>
        match s.set_styles(p.1) {
          Ok(_) => None
          Err(e) => Some(refused_of_model(e).message)
        }
      None => Some(no_sheet_message(p.0))
    }
    match refusal {
      None =>
        for it in format_items.get(p.0).unwrap_or([]) {
          applied_formats[(p.0, it.0)] = it.1
        }
      Some(m) =>
        failed.push({ "sheet": Json::string(p.0), "why": Json::string(m) })
    }
  }
  // 値。シートごとに set と同じ道で書く（版は上で上げた 1 つ）
  let sheets : Array[String] = []
  for v in values {
    if !sheets.contains(v.1) {
      sheets.push(v.1)
    }
  }
  for name in sheets {
    let mine = values.filter(v => v.1 == name)
    let body = @view.SetBody::{
      sheet: name,
      cells: mine.map(v => v.2),
      base: None,
      undoes: None,
    }
    match apply_set(state, edits, body, writer~, Within(bumped)) {
      Ok(res) => {
        for v in mine {
          if res.written.iter().any(w => w.at == v.2.at) {
            applied_values[(name, v.2.at)] = @view.FixEdit::Value(
              sheet=name,
              write=v.2,
            ).to_json(v.0)
          }
        }
        for k in res.skipped {
          failed.push({
            "sheet": Json::string(name),
            "at": Json::string(k.at.to_a1()),
            "why": k.to_json(),
          })
        }
        // 表の見出しの文字を直すと列の名前が変わる（画面は打っている式の綴りを直す）
        renamed.append(res.renamed)
      }
      // シートは fix_edits が引いたので無くならない。届けば、版を上げた後なので断らず failed に入れる
      Err(r) =>
        failed.push({
          "sheet": Json::string(name),
          "why": Json::string(r.message),
        })
    }
  }
  let fixed = plan.edits.filter_map(e => {
    match e.1 {
      Format(sheet~, at~, ..) => applied_formats.get((sheet, at))
      Value(sheet~, write~) => applied_values.get((sheet, write.at))
    }
  })
  Ok(Changed(bumped, reply(fixed, failed, renamed)))
}
