///|
/// POST /api/rows/height と /api/cols/width。本文の形は @view.parse_size_body。変えたら Outcome::Changed を返し、event: size で流す。
/// 返事の形は @view.SizeReply。before は替える前の大きさを、同じ大きさ（と種類）が続く行か列ごとにまとめ、本文の範囲の順に
/// つないだもの。項目の expect はその範囲に書いた後の大きさで、fit は前の高さが中身に合わせた高さ（Fitted）だったときだけ true。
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
/// POST /api/rows/fit と /api/cols/fit。本文の形は @view.parse_fit_body。範囲の文字を @view.estimate_px で見積もり、
/// @view.fit_rows か @view.fit_cols の範囲を、POST /api/rows/height と /api/cols/width と同じ決まり（apply_size）で書く。
/// 返事も同じ形で、before を範囲の並びにして送れば元に戻せる。
fn handle_fit(
  state : State,
  edits : Edits,
  axis : @core.Axis,
  body : String,
) -> Result[Outcome, Refused] {
  let (req, fresh) = match
    admit_body(edits, body, j => @view.parse_fit_body(j, axis), r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let fit = match axis {
    Rows => @view.fit_rows
    Cols => @view.fit_cols
  }
  let spans = fit(state.book, sheet, req.at, req.count, @view.estimate_px)
  apply_size(edits, fresh, sheet, axis, spans)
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
  let skipped : Array[(Int32, Int32, Double?, @view.SizeSkipWhy)] = []
  for sp in spans {
    let last = sp.at + sp.count - 1
    let (expected, changed_runs) = expected_runs(
      sp.at,
      last,
      size_of,
      sp.to.expect,
    )
    for r in changed_runs {
      skipped.push((r.0, r.1, r.2, Changed))
    }
    // expect の無い fit は、手で決めた高さの行を書かず、その範囲を今の高さごとに skipped へ入れる（expect が無いので
    // expected は範囲の全部）
    let targets = if sp.to.fit && sp.to.expect is None {
      let custom = (i : Int32) => size_of(i) is Some(_) && !written(i).1
      let keep = []
      for r in runs_of(sp.at, last, custom) {
        if r.2 {
          for c in runs_of(r.0, r.0 + r.1 - 1, size_of) {
            skipped.push((c.0, c.1, c.2, Custom))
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
  let before : Array[@view.SizeSpan] = []
  for p in plans {
    for b in p.before {
      before.push({
        at: b.0,
        count: b.1,
        to: { size: b.2.0, expect: Some(p.span.to.size), fit: b.2.1, },
      })
    }
  }
  let reply : @view.SizeReply = {
    version: edits.version.now,
    sheet: sheet.name(),
    axis,
    single: match spans {
      [sp] => Some({ at: sp.at, count: sp.count, size: sp.to.size, })
      _ => None
    },
    before,
    skipped: skipped.map(b => { at: b.0, count: b.1, size: b.2, why: b.3, }),
  }
  Ok(Outcome::of(reply.to_json(), bumped))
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
