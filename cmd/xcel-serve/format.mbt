///|
/// POST /api/format。本文の形は @view.parse_format_body。変えたら Outcome::Changed を返し、event: format で流す。
/// 返事は `{"version", "sheet", "range"?, "formatted": [{"at", "style_before", "style_after"}], "skipped": [{"at", "why": "changed", "now"}], "cells": [{"at", "text"}]}`。
/// 書式は値と式を変えないので、再計算せず、人の変更の記録（changes）にも入れない。断るとき（4xx）は何も変えない。
fn handle_format(
  state : State,
  edits : Edits,
  body : String,
) -> Result[Outcome, Refused] {
  let parse = j => @view.parse_format_body(j)
  let (req, fresh) = match
    admit_body(edits, body, parse, r => {
      match r {
        Apply(base~, ..) | Restore(base~, ..) => base
      }
    }) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  apply_format(state, edits, req, fresh)
}

///|
fn apply_format(
  state : State,
  edits : Edits,
  req : @view.FormatBody,
  fresh : @version.Fresh,
) -> Result[Outcome, Refused] {
  let sheet_name = match req {
    Apply(sheet~, ..) | Restore(sheet~, ..) => sheet
  }
  let sheet = match state.sheet_named(sheet_name) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  // styles.xml の無いブックは、足した書式を保存できない
  if !state.opened.can_add_formats() {
    return Err(
      refused(
        409, "styles.xml の無いブックなので、書式を足せない",
      ),
    )
  }
  let styles = state.book.styles
  let style_of = (at : @core.CellRef) => {
    match sheet.get(at) {
      Some(c) => c.style
      None => 0
    }
  }
  // (番地, 前の番号, 後の番号)
  let changes : Array[(@core.CellRef, Int32, @core.StyleId)] = []
  // 元に戻す書式を当てなかったセルと、その今の書式の番号（書いた後にほかが書式を替えた）
  let skipped : Array[(@core.CellRef, Int32)] = []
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
      // 表示の形式は、セルを替える前に 1 回だけ確かめる（外隣のセルに罫線を足してから断らない）
      let checked = match styles.resolve_patch(patch) {
        Ok(p) => p
        Err(Unsupported(m) | Invalid(m)) =>
          return Err(refused(400, "num_fmt: \{m}"))
      }
      let pad = if border is Some(_) { 1 } else { 0 }
      for row = r.start.row - pad; row <= r.end.row + pad; row = row + 1 {
        for col = r.start.col - pad; col <= r.end.col + pad; col = col + 1 {
          let at : @core.CellRef = { row, col, }
          // 外隣のセルは、罫線の辺だけを替える
          let patch = if r.contains(at) {
            checked
          } else if sides.contains(at) {
            @core.CheckedPatch::none()
          } else {
            continue
          }
          let before = style_of(at)
          let after = styles.with_checked(before, patch, border?=sides.get(at))
          if after.value != before {
            changes.push((at, before, after))
          }
        }
      }
    }
    Restore(items~, ..) =>
      // 番号が書式の表に無ければ断る。セルを替えるのは下の set_style なので、ここで断れば、どのセルも替わらない
      for it in items {
        guard styles.checked(it.style) is Some(id) else {
          return Err(refused(400, "style \{it.style} が書式の表に無い"))
        }
        let now = style_of(it.at)
        if now != it.expect {
          skipped.push((it.at, now))
        } else if now != it.style {
          changes.push((it.at, now, id))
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
    if num_fmt(c.1) == num_fmt(c.2.value) {
      None
    } else {
      Some(text_of(c.0))
    }
  })
  // 番地は parse_format_body と border_patches がシートの中と確かめたので、人の入力からは届かない。届けば何も書かずに断り、
  // 上で足した書式の表の項目（numFmt、フォント、塗り、罫線、cellXfs）が使われずに残る
  if sheet.set_styles(changes.map(c => (c.0, c.2))) is Err(e) {
    return Err(refused_of_model(e))
  }
  let bumped = edits.version.bump_if(fresh, !changes.is_empty())
  let formatted = changes.map(c => {
    let j : Json = {
      "at": Json::string(c.0.to_a1()),
      "style_before": Json::number(c.1.to_double()),
      "style_after": Json::number(c.2.value.to_double()),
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
    "version": Json::number(edits.version.now.to_double()),
    "sheet": Json::string(sheet.name()),
    "formatted": Json::array(formatted),
    "skipped": Json::array(
      skipped.map(k => @view.StyleSkip::{ at: k.0, style_now: k.1, }.to_json()),
    ),
    "cells": Json::array(cells),
  }
  if range is Some(r) {
    data["range"] = Json::string(r.to_a1())
  }
  Ok(Outcome::of(Json::object(data), bumped))
}
