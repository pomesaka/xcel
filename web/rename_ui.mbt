///|
/// 打っている文字を、列の名前の変更に合わせて直した結果。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum DraftRename {
  /// 直すところが無い（式でないか、変えた列を名指さない）
  Same
  /// 直した文字
  Rewritten(String)
  /// 打っている途中で式を読めず、直せない。変えた列を名指していそうな件（表[前の名前]→今の名前）
  Unreadable(Array[String])
}

///|
/// 打っている文字 text（sheet の at のセル）を、ほかの書き手がした列の名前の変更に合わせて直す。
/// サーバーがブックの式を直すのと同じ @formula.column_rewrite を通す（行の編集で番地がずれたときは、古い base の
/// 書き込みをサーバーが 409 で断るので書く前に分かるが、列の名前の変更は番地をずらさないので、古い綴りが通って
/// #REF! になる。そのため、打っている文字を直す）。
fn rename_draft(
  text : String,
  renamed : Array[@view.TableRename],
  sheet : String,
  at : @core.CellRef,
) -> DraftRename {
  guard text.has_prefix("=") else { return Same }
  let mut body = text[1:].to_owned()
  let stuck = []
  for r in renamed {
    let rw = @formula.column_rewrite(r.table, r.from, Some(r.to))
    let inside = r.sheet == sheet && r.range.contains(at)
    let f = if inside { rw.inside } else { rw.outside }
    match f(body, sheet, 0, 0) {
      Some(out) => body = @formula.display_formula(out)
      // 打っている途中の式は読めないことが多い。前の名前を含むときだけ、直せなかったと知らせる
      None if @core.name_key(body).contains(@core.name_key(r.from)) =>
        stuck.push("\{r.table}[\{r.from}]→\{r.to}")
      None => ()
    }
  }
  let now = "=" + body
  if !stuck.is_empty() {
    Unreadable(stuck)
  } else if now == text {
    Same
  } else {
    Rewritten(now)
  }
}

///|
/// ほかの書き手が表の見出しを書いて変えた列の名前 renamed（値の書き込みと直しの返事の renamed）を、打っている式に当てる。
/// 直せたら打っている欄の文字を差し替え（caret は同じ文字数だけずらす）、直せなければ帯で知らせる（そのまま確定すると
/// #REF! になるため）。
fn follow_renamed(app : App, renamed : Array[@view.TableRename]) -> Unit {
  guard app.is_editing() && app.sheet is Some(sv) else { return }
  if renamed.is_empty() {
    return
  }
  let text = input_text_now()
  match rename_draft(text, renamed, sv.name, app.sel.cursor) {
    Same => ()
    Rewritten(now) => {
      let caret = input_caret() + now.length() - text.length()
      set_input_text_caret(
        now,
        @cmp.maximum(0, @cmp.minimum(caret, now.length())),
      )
    }
    Unreadable(names) =>
      app.notify(n => {
        n.refused(
          "ほかで表の列の名前が変わった（\{names.join("、")}）。打っている式の綴りを直してから確定する",
        )
      })
  }
}
