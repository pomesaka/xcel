///|
/// POST /api/rows/height と /api/cols/width。本文の形は @view.parse_size_body。変えたら Outcome::Changed を返し、event: size で流す。
/// 返事は `{"version", "sheet", "axis": "rows"|"cols", "at", "count", "size", "before": [{"at", "count", "height" か "width", "expect",
/// "fit"?}], "skipped": [{"at", "count", "height" か "width", "why"}]}`。at、count、size は範囲が 1 つの本文だけに付ける（並びの形で 1 つでも付ける）。
/// before は替える前の大きさを、同じ大きさ（と種類）が続く行か列ごとにまとめ、本文の範囲の順につないだもの（null は既定）。
/// 項目の expect はその範囲に書いた後の大きさで、fit は前の高さが中身に合わせた高さ（Fitted）だったときだけ true。
/// 元に戻すは、before を範囲の並び（heights か widths）にして sheet を足し、1 回で送る（項目の欄は本文と同じ）。
/// 書かずに skipped に今の大きさを返す行か列は 2 つ。why が changed は、範囲の expect と今の大きさが違う（元に戻すが、後から
/// ほかで変えた大きさを上書きしない）。why が custom は、expect の無い fit の範囲で、今の高さが手で決めた高さ（Custom）の行
/// （中身に合わせる書き込みが、人の決めた高さを変えない）。expect の付いた fit（元に戻す）は、送り手が今の大きさを知っているので
/// Custom の行も書く。
/// 範囲がいくつあっても、何かが変われば版は 1 つだけ上がる。
/// 大きさは値と式を変えないので、再計算せず、人の変更の記録（changes）にも入れない。断るとき（4xx）は何も変えない。
fn handle_size(
  state : State,
  edits : Edits,
  axis : @core.Axis,
  body : String,
) -> Result[Outcome, Refused] {
  let (req, fresh) = match
    admit_body(edits, body, j => @view.parse_size_body(j, axis), r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  apply_size(edits, fresh, sheet, axis, req.spans)
}

///|
/// POST /api/rows/fit。本文の形は @view.parse_fit_rows_body。範囲の行の文字を @view.estimate_px で見積もり、@view.fit_rows の
/// 範囲を POST /api/rows/height と同じ決まり（apply_size）で書く。返事も同じ形で、before を範囲の並びにして送れば元に戻せる。
fn handle_fit_rows(
  state : State,
  edits : Edits,
  body : String,
) -> Result[Outcome, Refused] {
  let (req, fresh) = match
    admit_body(edits, body, @view.parse_fit_rows_body, r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let spans = @view.fit_rows(
    state.book,
    sheet,
    req.at,
    req.count,
    @view.estimate_px,
  )
  apply_size(edits, fresh, sheet, Rows, spans)
}

///|
/// 確かめた本文の範囲 spans を sheet に書き、返事を作る（handle_size の決まり）。
fn apply_size(
  edits : Edits,
  fresh : @version.Fresh,
  sheet : @core.Sheet,
  axis : @core.Axis,
  spans : Array[@view.SizeSpan],
) -> Result[Outcome, Refused] {
  // 書かれた大きさと、それが中身に合わせた高さか。列はいつも false
  let written = (i : Int32) => {
    match axis {
      Rows =>
        match sheet.row_height_kind(i) {
          Some(Custom(h)) => (Some(h), false)
          Some(Fitted(h)) => (Some(h), true)
          None => (None, false)
        }
      Cols => (sheet.custom_column_width(i), false)
    }
  }
  let size_of = (i : Int32) => written(i).0
  // 範囲は重ならない（parse_size_body が断る）ので、全部を読んでから書いても、範囲ごとに読んで書くのと同じ
  let plans : Array[SizePlan] = []
  let skipped : Array[(Int32, Int32, Double?, String)] = []
  for sp in spans {
    let last = sp.at + sp.count - 1
    let (expected, changed_runs) = expected_runs(
      sp.at,
      last,
      size_of,
      sp.to.expect,
    )
    for r in changed_runs {
      skipped.push((r.0, r.1, r.2, "changed"))
    }
    // expect の無い fit は、手で決めた高さの行を書かず、その範囲を今の高さごとに skipped へ入れる（expect が無いので
    // expected は範囲の全部）
    let targets = if sp.to.fit && sp.to.expect is None {
      let custom = (i : Int32) => size_of(i) is Some(_) && !written(i).1
      let keep = []
      for r in runs_of(sp.at, last, custom) {
        if r.2 {
          for c in runs_of(r.0, r.0 + r.1 - 1, size_of) {
            skipped.push((c.0, c.1, c.2, "custom"))
          }
        } else {
          keep.push((r.0, r.0 + r.1 - 1))
        }
      }
      keep
    } else {
      expected
    }
    // 替える前の大きさを、同じ大きさと種類が続く範囲にまとめる
    let before = targets
      .iter()
      .flat_map(t => runs_of(t.0, t.1, written).iter())
      .collect()
    plans.push({ span: sp, targets, before, })
  }
  // fit の範囲は高さの数を持つ（null との組は parse_size_body が断る）
  let want = (sp : @view.SizeSpan) => (sp.to.size, sp.to.fit)
  let changed = plans
    .iter()
    .any(p => p.before.iter().any(b => b.2 != want(p.span)))
  if changed {
    let sizes : Array[@core.SizeChange] = []
    for p in plans {
      let sp = p.span
      let height : @core.RowHeight? = match want(sp) {
        (Some(h), true) => Some(Fitted(h))
        (Some(h), false) => Some(Custom(h))
        (None, _) => None
      }
      for t in p.targets {
        sizes.push(
          match axis {
            Rows => RowHeight(first=t.0, last=t.1, height~)
            Cols => ColumnWidth(min=t.0, max=t.1, width=sp.to.size)
          },
        )
      }
    }
    // 1 つでもシートの外なら、何も替えずに断る
    if sheet.set_sizes(sizes) is Err(e) {
      return Err(refused_of_model(e))
    }
  }
  let bumped = edits.version.bump_if(fresh, changed)
  let size_json = @view.size_json
  let before_items = []
  for p in plans {
    for b in p.before {
      let j : Map[String, Json] = {
        "at": Json::number(b.0.to_double()),
        "count": Json::number(b.1.to_double()),
        "expect": size_json(p.span.to.size),
      }
      j[@view.size_key(axis)] = size_json(b.2.0)
      if b.2.1 {
        j["fit"] = Json::boolean(true)
      }
      before_items.push(Json::object(j))
    }
  }
  let reply : Map[String, Json] = {
    "version": Json::number(edits.version.now.to_double()),
    "sheet": Json::string(sheet.name()),
    "axis": Json::string(@view.axis_name(axis)),
    "before": Json::array(before_items),
    "skipped": Json::array(
      skipped.map(b => {
        let j : Map[String, Json] = {
          "at": Json::number(b.0.to_double()),
          "count": Json::number(b.1.to_double()),
          "why": Json::string(b.3),
        }
        j[@view.size_key(axis)] = size_json(b.2)
        Json::object(j)
      }),
    ),
  }
  if spans is [sp] {
    reply["at"] = Json::number(sp.at.to_double())
    reply["count"] = Json::number(sp.count.to_double())
    reply["size"] = size_json(sp.to.size)
  }
  Ok(Outcome::of(Json::object(reply), bumped))
}

///|
/// 本文の 1 つの範囲に書くもの。
priv struct SizePlan {
  span : @view.SizeSpan
  /// 書く行か列の (最初, 最後)
  targets : Array[(Int32, Int32)]
  /// 替える前の大きさ（と中身に合わせた高さか）を、同じものが続く (最初, 数, 値) にまとめたもの
  before : Array[(Int32, Int32, (Double?, Bool))]
}
