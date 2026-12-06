///|
/// POST /api/format。本文の形は @view.parse_format_body。返すのは（状態の番号, 返事, event: format で流すか）。
/// 返事は `{"version", "sheet", "range"?, "formatted": [{"at", "style_before", "style_after"}], "skipped": [{"at", "why": "changed", "now"}], "cells": [{"at", "text"}]}`。
/// 書式は値と式を変えないので、再計算せず、人の変更の記録（changes）にも入れない。断るとき（4xx）は何も変えない。
fn handle_format(
  state : State,
  edits : Edits,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_format_body(j) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  match apply_format(state, edits, req) {
    Ok((data, wrote)) => (200, data, wrote)
    Err(r) => (r.status, error_json(r.message), false)
  }
}

///|
fn apply_format(
  state : State,
  edits : Edits,
  req : @view.FormatBody,
) -> Result[(Json, Bool), Refused] {
  let (sheet_name, base) = match req {
    Apply(sheet~, base~, ..) | Restore(sheet~, base~, ..) => (sheet, base)
  }
  if check_base(edits, base) is Some(r) {
    return Err(r)
  }
  guard state.book.sheet(sheet_name) is Some(sheet) else {
    return Err({ status: 404, message: "シートが無い: " + sheet_name, })
  }
  // styles.xml の無いブックは、足した書式を保存できない
  if !state.opened.can_add_formats() {
    return Err({
      status: 409,
      message: "styles.xml の無いブックなので、書式を足せない",
    })
  }
  let styles = state.book.styles
  let style_of = (at : @core.CellRef) => {
    match sheet.get(at) {
      Some(c) => c.style
      None => 0
    }
  }
  // (番地, 前の番号, 後の番号)
  let changes : Array[(@core.CellRef, Int32, Int32)] = []
  let skipped : Array[Json] = []
  let range = match req {
    Apply(range~, ..) => Some(range)
    Restore(..) => None
  }
  match req {
    Apply(range=r, patch~, border~, ..) => {
      // 罫線は範囲に対する操作なので、セルごとの辺の替え方に開く（範囲の外隣のセルも替わる）
      let sides : Map[@core.CellRef, @core.BorderPatch] = Map([])
      if border is Some(b) {
        for p in @core.border_patches(b, r) {
          sides[p.0] = p.1
        }
      }
      // 書式の番号がブックに無ければ、セルを替える前に断る（外隣のセルに罫線を足してから断らない）
      if patch.num_fmt is Some(spec) &&
        styles.check_num_fmt(spec) is Err(Unsupported(m) | Invalid(m)) {
        return Err({ status: 400, message: "num_fmt: \{m}", })
      }
      let pad = if border is Some(_) { 1 } else { 0 }
      for row = r.start.row - pad; row <= r.end.row + pad; row = row + 1 {
        for col = r.start.col - pad; col <= r.end.col + pad; col = col + 1 {
          let at : @core.CellRef = { row, col, }
          let inside = r.contains(at)
          // 外隣のセルは、罫線の辺だけを替える
          let patch : @core.FormatPatch = if inside {
            { ..patch, border: sides.get(at), }
          } else if sides.get(at) is Some(side) {
            {
              num_fmt: None,
              bold: None,
              fill: None,
              horizontal: None,
              wrap: None,
              border: Some(side),
            }
          } else {
            continue
          }
          let before = style_of(at)
          // 書式の文字は parse_format_body が、番号は上で確かめた
          let after = match styles.with_format(before, patch) {
            Ok(after) => after
            Err(Unsupported(m) | Invalid(m)) =>
              return Err({ status: 400, message: "num_fmt: \{m}", })
          }
          if after != before {
            changes.push((at, before, after))
          }
        }
      }
    }
    Restore(items~, ..) => {
      for it in items {
        guard it.style < styles.cell_formats.length() else {
          return Err({
            status: 400,
            message: "style \{it.style} が書式の表に無い",
          })
        }
      }
      for it in items {
        let now = style_of(it.at)
        if now != it.expect {
          skipped.push({
            "at": Json::string(it.at.to_a1()),
            "why": "changed",
            "now": Json::number(now.to_double()),
          })
        } else if now != it.style {
          changes.push((it.at, now, it.style))
        }
      }
    }
  }
  let text_of = (at : @core.CellRef) => {
    match @view.cell_view(state.book, sheet, at) {
      Some(v) => v.text
      None => ""
    }
  }
  // 表示の形式を替えるセルの、替える前の表示の文字。表に無い書式の番号は 0 番として比べる
  let num_fmt = (style : Int32) => {
    styles.cell_formats[styles.in_table(style)].num_fmt_id
  }
  let texts_before = changes.map(c => {
    if num_fmt(c.1) == num_fmt(c.2) {
      None
    } else {
      Some(text_of(c.0))
    }
  })
  for c in changes {
    // 番地は parse_format_body がシートの範囲の中と確かめたので、断られたらサーバーの誤り
    guard sheet.set_style(c.0, c.2) is Ok(_) else {
      abort("set_style が \{c.0.to_a1()} を断った")
    }
  }
  if !changes.is_empty() {
    edits.version += 1
  }
  let formatted = changes.map(c => {
    let j : Json = {
      "at": Json::string(c.0.to_a1()),
      "style_before": Json::number(c.1.to_double()),
      "style_after": Json::number(c.2.to_double()),
    }
    j
  })
  // 表示の文字が変わったセルの今の文字
  let cells : Array[Json] = []
  for i, c in changes {
    guard texts_before[i] is Some(before) else { continue }
    let after = text_of(c.0)
    if after != before {
      cells.push({
        "at": Json::string(c.0.to_a1()),
        "text": Json::string(after),
      })
    }
  }
  let data : Map[String, Json] = {
    "version": Json::number(edits.version.to_double()),
    "sheet": Json::string(sheet.name()),
    "formatted": Json::array(formatted),
    "skipped": Json::array(skipped),
    "cells": Json::array(cells),
  }
  if range is Some(r) {
    data["range"] = Json::string(r.to_a1())
  }
  Ok((Json::object(data), !changes.is_empty()))
}
