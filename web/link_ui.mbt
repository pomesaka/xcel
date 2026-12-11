///|
/// ⌘-クリックしたセルのリンク（HYPERLINK の式）を開く。行き先は、選んだときに取る /api/cell の link
/// （load_input が、⌘-クリックで待っていた返事（CellLoad::follow_on_arrival）で follow_link を呼ぶ）で、開いてよいかは @view.link_target で決める。
/// Excel と同じく、リンクのセルも書式のとおりに描き、下線や色は足さない。
/// FIXME: 行き先は押した後の fetch の返事で開くので、押した操作の外の window.open として、ブラウザ
/// （非同期の後に厳しいと言われる Safari。確かめていない）がポップアップを止めることがある。止めたら帯に出す。
/// 塊のセルにリンクの行き先を載せれば、押した時点で開ける

///|
/// ブックの中の行き先へ、どう移るか。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum LinkMove {
  /// 今のシートの中で選ぶ
  Here
  /// タブの i 番目のシートを開いてから選ぶ
  Open(Int32)
  /// 無いシートか、隠れたシート
  Missing
}

///|
/// 行き先のシート（None は今のシート）を、タブに出ているシートの中から探す（Excel のシート名は大文字小文字を
/// 区別しない）。current は今のシートの名前。
fn link_move(
  names : Array[String],
  current : String,
  sheet : String?,
) -> LinkMove {
  guard sheet is Some(name) else { return Here }
  let want = @core.name_key(name)
  if want == @core.name_key(current) {
    return Here
  }
  match names.search_by(n => @core.name_key(n) == want) {
    Some(i) => Open(i)
    None => Missing
  }
}

///|
/// 選んだセルの /api/cell の返事の link があれば開く。開けなければ、理由を帯に出す。
fn follow_link(app : App, link : String?) -> Unit {
  guard link is Some(link) else { return }
  let failed = match @view.link_target(link) {
    Web(u) =>
      if open_link(u) {
        ""
      } else {
        "ブラウザがリンク（\{u}）を開くのを止めた。ポップアップを許してから、もう一度 ⌘（Mac の外では Ctrl）を押しながら押す"
      }
    InBook(sheet~, range~) => go_to_link(app, sheet, range)
    Refused(why) => why
  }
  if failed != "" {
    app.notify(n => n.move_refused(failed))
  }
}

///|
/// ブックの中の行き先を選ぶ。別のシートなら、そのシートを開いてから選ぶ。開けなければ理由を返す。
fn go_to_link(
  app : App,
  sheet : String?,
  range : @core.Range,
  flash~ : Bool = false,
) -> String {
  guard app.sheet is Some(sv) else { return "" }
  match link_move(app.tabs.names, sv.name, sheet) {
    Here => {
      select_in_grid(app, sv, range, then=fn(app, sv) {
        if flash {
          reflash(app, sv.name, range)
        }
      })
      ""
    }
    Open(k) => {
      app.select_after_open = Some({
        sel: range,
        flash: if flash {
          Some(range)
        } else {
          None
        },
      })
      open_sheet(app, k)
      ""
    }
    Missing =>
      "リンクの行き先のシート（\{sheet.unwrap_or("")}）が無いか、隠れている"
  }
}

///|
/// 範囲 want を選び、then を呼ぶ。格子（値のある範囲の先に描く行と列）の外なら、そこまで描くように
/// シートの形を取り直してから選ぶ（then には取り直した形を渡す）。
fn select_in_grid(
  app : App,
  sv : SheetView,
  want : @core.Range,
  then~ : (App, SheetView) -> Unit = fn(_, _) { () },
) -> Unit {
  if want.end.row < sv.rows.count() && want.end.col < sv.cols.count() {
    select_clamped(app, sv, want)
    then(app, sv)
    return
  }
  // 格子の外なら、そこまで描くように形を取り直してから選ぶ
  stretch_reach(app, sv.name, want.end)
  reload_layout(app, sv.name, after=fn(app, sv) {
    select_clamped(app, sv, want)
    then(app, sv)
  })
}

///|
/// シート name で移ろうとした一番遠い行と列。まだ移ろうとしていなければ A1。
fn App::reach_of(self : App, name : String) -> @core.CellRef {
  self.reach.get(name).unwrap_or({ row: 0, col: 0, })
}

///|
/// シート name で移ろうとした一番遠い行と列を、far まで伸ばす。
fn stretch_reach(app : App, name : String, far : @core.CellRef) -> Unit {
  let now = app.reach_of(name)
  app.reach[name] = {
    row: @cmp.maximum(now.row, far.row),
    col: @cmp.maximum(now.col, far.col),
  }
}

///|
/// 範囲 want を、格子の端で切って選ぶ。切ったら帯にそう出す（シートの端より先を指したときだけ起きる）。
fn select_clamped(app : App, sv : SheetView, want : @core.Range) -> Unit {
  let fit = fn(p : @core.CellRef) -> @core.CellRef {
    {
      row: @cmp.minimum(p.row, sv.rows.count() - 1),
      col: @cmp.minimum(p.col, sv.cols.count() - 1),
    }
  }
  select_range(app, { start: fit(want.start), end: fit(want.end), })
  if fit(want.end) != want.end {
    app.notify(n => {
      n.move_refused(
        "選ぶ範囲（\{want.start.to_a1()}）がシートの端より先なので、シートの端を選んだ",
      )
    })
  }
}
