///|
/// 断る理由に並べる、塞いでいるセルの数の上限。
let merge_blocking_limit : Int32 = 20

///|
/// POST /api/merge と /api/unmerge。本文の形は @view.parse_merge_body。返すのは（状態の番号, 返事, event: merge で流すか）。
/// 結合の返事は `{"version", "sheet", "merged": "B2:D4"}`、解除の返事は `{"version", "sheet", "removed": ["B2:D4", ...]}`。
/// 結合は、既にある結合と重なる、左上のほかのセルに値か式がある、配列数式かこぼれる式の範囲に掛かる、のどれかなら 409 で断る。
/// Excel は左上のほかの値を消して結合するが、ここでは値を黙って消さないよう断り、消すかは書き手に任せる。
/// 結合は値と式を変えないので、再計算せず、人の変更の記録（changes）にも入れない。断るとき（4xx）は何も変えない。
/// FIXME: calc は結合を見ないので、後からこぼれる式が結合のセルへ広がっても #SPILL! にならない（Excel はなる）。
/// calc が結合を塞ぐものとして見るようになれば、結合の変更で再計算が要る
fn handle_merge(
  state : State,
  edits : Edits,
  op : @view.MergeOp,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_merge_body(j, op) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  if check_base(edits, req.base) is Some(r) {
    return (r.status, error_json(r.message), false)
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return (404, error_json("シートが無い: " + req.sheet), false)
  }
  let range = req.range
  let reply : Map[String, Json] = { "sheet": Json::string(sheet.name()) }
  let changed = match op {
    Merge => {
      if sheet.merges().search_by(m => m.overlaps(range)) is Some(i) {
        let m = sheet.merges()[i].to_a1()
        return (
          409,
          error_json(
            "既にある結合 \{m} と重なる。先に解除する",
          ),
          false,
        )
      }
      let blocking = merge_blocking(sheet, range)
      if !blocking.cells.is_empty() {
        let o : Map[String, Json] = {
          "error": Json::string(blocking.why),
          "blocking": Json::array(blocking.cells.map(c => Json::string(c))),
        }
        return (409, Json::object(o), false)
      }
      // 重なりは上で確かめたので、断られたらサーバーの誤り
      guard sheet.add_merge(range) is Ok(_) else {
        abort("結合が断られた: \{range.to_a1()}")
      }
      reply["merged"] = Json::string(range.to_a1())
      true
    }
    Unmerge => {
      let removed = sheet.merges().filter(m => m.overlaps(range))
      for m in removed {
        sheet.remove_merge(m)
      }
      reply["removed"] = Json::array(removed.map(m => Json::string(m.to_a1())))
      !removed.is_empty()
    }
  }
  if changed {
    edits.version += 1
  }
  reply["version"] = Json::number(edits.version.to_double())
  (200, Json::object(reply), changed)
}

///|
/// 結合を塞ぐセル（番地の A1、先頭から merge_blocking_limit 個）と、その理由。塞ぐものが無ければ cells は空。
priv struct Blocking {
  cells : Array[String]
  why : String
}

///|
/// 配列数式かこぼれる式の範囲に掛かるか（範囲は持ち主のセルの式が持つ）を先に見て、次に左上のほかの値と式を見る。
fn merge_blocking(sheet : @core.Sheet, range : @core.Range) -> Blocking {
  let arrays = []
  let filled = []
  for p in sheet.cells() {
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
/// SSE の event: merge の 1 件。data は返事に op（"merge" か "unmerge"）を足したもの。
fn merge_event(reply : Json, op : @view.MergeOp, client : String) -> String {
  let data = match reply {
    Object(o) => o.copy()
    _ => {}
  }
  data["op"] = Json::string(@view.merge_op_name(op))
  change_event("merge", Json::object(data), client)
}
