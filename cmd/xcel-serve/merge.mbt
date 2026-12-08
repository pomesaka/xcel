///|
/// 断る理由に並べる、塞いでいるセルの数の上限。
let merge_blocking_limit : Int32 = 20

///|
/// POST /api/merge と /api/unmerge。本文の形は @view.parse_merge_body。変えたら Outcome::Changed を返し、event: merge で流す。
/// 結合の返事は `{"version", "sheet", "merged": "B2:D4", "changed"}`、解除の返事は `{"version", "sheet", "removed": ["B2:D4", ...], "changed"}`。
/// changed は計算し直して値の変わったセルの数。
/// 結合は、既にある結合と重なる、左上のほかのセルに値か式がある、配列数式かこぼれる式の範囲に掛かる、のどれかなら 409 で断る。
/// Excel は左上のほかの値を消して結合するが、ここでは値を黙って消さないよう断り、消すかは書き手に任せる。
/// こぼれる式は結合へこぼせないので、結合と解除は Calc::merge と Calc::unmerge を通し、こぼれる式を計算し直す。
/// 人が書いたセルは変えないので、人の変更の記録（changes）には入れない。断るとき（4xx）は何も変えない。
/// こぼれる式の範囲に掛かる結合は先に断るので、計算し直しで値が変わるのは、今は解除だけ。
fn handle_merge(
  state : State,
  edits : Edits,
  op : @view.MergeOp,
  body : String,
) -> Outcome {
  let j = @json.parse(body) catch {
    _ => return Unchanged(400, error_json("本文が JSON でない"))
  }
  let req = match @view.parse_merge_body(j, op) {
    Ok(r) => r
    Err(m) => return Unchanged(400, error_json(m))
  }
  if check_base(edits, req.base) is Some(r) {
    return Unchanged(r.status, error_json(r.message))
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return Unchanged(404, error_json("シートが無い: " + req.sheet))
  }
  let range = req.range
  let reply : Map[String, Json] = { "sheet": Json::string(sheet.name()) }
  let changed = match op {
    Merge => {
      if sheet.merges().search_by(m => m.overlaps(range)) is Some(i) {
        let m = sheet.merges()[i].to_a1()
        return Unchanged(
          409,
          error_json(
            "既にある結合 \{m} と重なる。先に解除する",
          ),
        )
      }
      let blocking = merge_blocking(sheet, range)
      if !blocking.cells.is_empty() {
        let o : Map[String, Json] = {
          "error": Json::string(blocking.why),
          "blocking": Json::array(blocking.cells.map(c => Json::string(c))),
        }
        return Unchanged(409, Json::object(o))
      }
      // 重なりは上で確かめたので、断られたらサーバーの誤り
      let report = match state.calc.merge(sheet.name(), range) {
        Ok(r) => r
        Err(e) =>
          abort(
            "結合が断られた: \{range.to_a1()}: \{@debug.to_string(e)}",
          )
      }
      reply["merged"] = Json::string(range.to_a1())
      note_report(state, reply, report)
      true
    }
    Unmerge => {
      let (report, removed) = match state.calc.unmerge(sheet.name(), range) {
        Ok(p) => p
        Err(e) => abort("解除が断られた: \{@debug.to_string(e)}")
      }
      reply["removed"] = Json::array(removed.map(m => Json::string(m.to_a1())))
      note_report(state, reply, report)
      !removed.is_empty()
    }
  }
  let bumped = edits.version.bump_if(changed)
  reply["version"] = Json::number(edits.version.now.to_double())
  Outcome::of(Json::object(reply), bumped)
}

///|
/// 結合か解除で計算し直した結果を、返事の changed とサーバーの古さの印に写す。
fn note_report(
  state : State,
  reply : Map[String, Json],
  report : @calc.Report,
) -> Unit {
  state.note_stale(report)
  reply["changed"] = Json::number(report.changed.length().to_double())
}

///|
/// 結合を塞ぐセル（番地の A1、先頭から merge_blocking_limit 個）と、その理由。塞ぐものが無ければ cells は空。
priv struct Blocking {
  cells : Array[String]
  why : String
}

///|
/// 配列数式かこぼれる式の範囲に掛かるか（範囲は持ち主のセルの式が持つ）を先に見て、次に左上のほかの値と式を見る。
/// FIXME: @core.Sheet::merge_blocker の写し。口の前置き（Fresh）が入った後に、これを消して Calc::merge の MergeBlocked を
/// 409 に変える。それまでは 2 つを同じに保つ（食い違うと、下の Calc::merge の abort でサーバーが止まる）
fn merge_blocking(sheet : @core.Sheet, range : @core.Range) -> Blocking {
  let arrays = []
  let filled = []
  for p in sheet.content_cells() {
    let (at, c) = p
    if c.formula is Some({ kind: Array(r) | Spill(r), .. }) && r.overlaps(range) {
      arrays.push(at.to_a1())
    }
    if range.contains(at) &&
      at != range.start &&
      (c.formula is Some(_) || c.value != Empty) {
      filled.push(at.to_a1())
    }
  }
  let first = (xs : Array[String]) => {
    xs[:@cmp.minimum(xs.length(), merge_blocking_limit)].to_owned()
  }
  if !arrays.is_empty() {
    {
      cells: first(arrays),
      why: "配列数式かこぼれる式の範囲に掛かる（cells は式の持ち主のセル）",
    }
  } else {
    {
      cells: first(filled),
      why: "左上のほかのセルに値か式がある。消してから結合する",
    }
  }
}

///|
/// SSE の event: merge の返事に足す data。返事に op（"merge" か "unmerge"）を足したもの。
fn merge_data(reply : Json, op : @view.MergeOp) -> Json {
  let data = match reply {
    Object(o) => o.copy()
    _ => {}
  }
  data["op"] = Json::string(@view.merge_op_name(op))
  Json::object(data)
}
