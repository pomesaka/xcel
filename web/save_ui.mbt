///|
/// 保存のボタン（帯の右）と ⌘S。開いたファイルに POST /api/save で上書きする。
/// 保存していない変更があるかは、画面が数えず、サーバーの版（version）と最後に保存した版（saved_version）の差で決める。
/// エージェントの xcel set も版を上げるので「保存していない」に入り、xcel save の event: saved で印が消える。

///|
/// 保存のボタンの状態。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum SaveView {
  /// ファイルを開いていない（--demo）。保存できない
  NoFile
  /// 保存の返事を待っている
  Saving
  /// 最後に保存した後に、版が上がっている
  Unsaved
  /// 保存していない変更は無い
  Saved
}

///|
fn save_view(
  has_file : Bool,
  version : Int32,
  saved_version : Int32,
  saving : Bool,
) -> SaveView {
  if !has_file {
    NoFile
  } else if saving {
    Saving
  } else if version > saved_version {
    Unsaved
  } else {
    Saved
  }
}

///|
/// ボタンの (文字, title, 押せないか, 保存していない印を出すか)。
fn save_button(v : SaveView) -> (String, String, Bool, Bool) {
  match v {
    NoFile =>
      (
        "保存", "--demo のブックはファイルが無いので保存できない",
        true, false,
      )
    Saving =>
      ("保存中…", "開いたファイルに書いている", true, true)
    Unsaved =>
      (
        "保存", "保存していない変更を、開いたファイルに書く（⌘S）",
        false, true,
      )
    Saved =>
      (
        "保存済み", "保存していない変更は無い（⌘S）", true, false,
      )
  }
}

///|
fn app_save_view(app : App) -> SaveView {
  save_view(
    app.book.path != "",
    app.version,
    app.book.saved_version,
    app.book.saving,
  )
}

///|
/// ボタンとタブの題を今の状態にする。版が変わるたびに呼ぶ（note_version）。
fn render_save(app : App) -> Unit {
  let v = app_save_view(app)
  let (label, title, disabled, unsaved) = save_button(v)
  set_save_button(label, title, disabled, unsaved, v is Saving, app.book.file)
}

///|
/// 保存の返事か event: saved か /api/book の、最後に保存した版 v を覚える。前より古い版は覚えない（返事と event の届く順が
/// 入れ替わっても戻さない）。サーバーを起動し直して版が 0 から数え直したときは、つなぎ直しの reload_version が上書きする。
fn take_saved(app : App, v : Int32) -> Unit {
  if v > app.book.saved_version {
    app.book.saved_version = v
  }
  render_save(app)
}

///|
/// 保存する（ボタンか ⌘S）。打っている途中と、保存していない変更が無いときは送らない。
fn save_book(app : App) -> Unit {
  if app.is_editing() {
    app.notify(n => {
      n.refused(
        "打っている途中は保存しない。Enter で確定してから保存する",
      )
    })
    return
  }
  match app_save_view(app) {
    Unsaved => ()
    NoFile => {
      app.notify(n => n.refused(save_button(NoFile).1))
      return
    }
    Saving | Saved => return
  }
  app.book.saving = true
  render_save(app)
  app.post(@view.Route::Save, "{}", fn(status, text) {
    app.book.saving = false
    let j = @json.parse(text) catch { _ => Json::null() }
    if status == 200 {
      match @view.SaveReply::of_json(j) {
        Ok(r) => {
          take_saved(app, r.version)
          announce("保存した", false)
        }
        // ファイルには書けている。印は event: saved が消す
        Err(m) =>
          app.notify(n => {
            n.refused(
              "保存したが、返事を読めなかった（\{m}）。xcel-serve と画面を同じ版でビルドし直す",
            )
          })
      }
      return
    }
    app.notify(n => {
      n.refused("保存できなかった: " + save_failure_text(status, j))
    })
    render_save(app)
  })
}

///|
/// 保存が断られたときの理由。サーバーの error を出す。返事が届かなかった（status が 0）か、読めない返事なら、そう書く。
fn save_failure_text(status : Int32, j : Json) -> String {
  match @view.error_of_reply(j) {
    Some(e) => e
    None if status == 0 =>
      "xcel-serve から返事が無い。xcel-serve が動いているかを確かめ、もう一度保存する"
    None =>
      "xcel-serve が読めない返事を返した。xcel-serve の端末に出た誤りを確かめる"
  }
}

///|
/// event: renamed で届いた新しい名前を持ち、帯のファイル名とタブの題を直す。保存していない印はそのまま（名前の変更は保存しない）。
fn take_renamed(app : App, r : @view.RenamedEvent) -> Unit {
  app.book.file = r.file
  app.book.path = r.path
  set_file_name(r.file)
  render_save(app)
}
