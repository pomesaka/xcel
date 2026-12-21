///|
/// ⌘-クリックしたセルのリンクを開く。行き先は塊が持つ（塊の links。HYPERLINK の式、ハイパーリンクの部品、値の文字の順に
/// サーバーが @view.cell_link で決める）ので、押した操作の中で window.open する（返事を待ってから開くと、ブラウザが
/// ポップアップとして止めることがある）。開いてよいかは @view.link_target で決める。
/// Excel と同じく、リンクのセルも書式のとおりに描き、下線や色は足さない。リンクと分かる手がかりは、セルの下に出す札
/// （行き先と開き方）と、開くキー（⌘、Mac の外では Ctrl）を押している間の指のカーソルで出す。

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
  if @core.same_name(name, current) {
    return Here
  }
  match @core.find_name(names, name) {
    Some(i) => Open(i)
    None => Missing
  }
}

///|
/// 押したセルのリンクの行き先 link があれば開く。開けなければ、理由を帯に出す。
fn follow_link(app : App, link : String?) -> Unit {
  guard link is Some(link) else { return }
  let failed = match @view.link_target(link) {
    Web(u) =>
      if open_link(u) {
        ""
      } else {
        "ブラウザがリンク（\{u}）を開くのを止めた。ポップアップを許してから、もう一度 ⌘（Mac の外では Ctrl）を押しながら押す"
      }
    // ブックのフォルダの下のファイル。サーバーの /files/ が、cookie のトークンで出す
    File(path, fragment~) => {
      let u = @view.file_url(path, fragment?)
      if open_link(u) {
        ""
      } else {
        "ブラウザがリンク（\{path}）を開くのを止めた。ポップアップを許してから、もう一度 ⌘（Mac の外では Ctrl）を押しながら押す"
      }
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

///|
/// リンクとそのセル（結合なら左上）。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct LinkAt {
  at : @core.CellRef
  link : String
}

///|
/// セルの下に出すリンクの札（render_link）。
priv struct LinkCard {
  /// Mac か。開くキー（⌘ か Ctrl）と札の綴りを、開く操作の判定（setup_editing）と同じ値で決める
  mac : Bool
  /// ポインタを載せているセル。格子の外か見出しの上なら None
  mut hover : @core.CellRef?
  /// 前に描いた札（中身と位置の文字）。同じなら DOM に書かない
  mut drawn : String
}

///|
fn LinkCard::new() -> LinkCard {
  { mac: is_mac(), hover: None, drawn: "", }
}

///|
/// 札に出すリンク。ポインタを載せたセルのリンクだけを出す。打つ先のセルの札は出さない（選んでいる間ずっと、下のセル
/// の中身を隠すため）。編集している打つ先のセルに載せても出さない（打っている欄の下に重ねない）。
fn link_to_show(
  hover : LinkAt?,
  cursor : @core.CellRef,
  editing~ : Bool,
) -> LinkAt? {
  match hover {
    Some(h) if editing && h.at == cursor => None
    _ => hover
  }
}

///|
/// 札の開き方の文。キーは開く操作の判定と同じく、Mac なら ⌘、ほかは Ctrl。
fn link_hint(mac : Bool) -> String {
  if mac {
    "⌘-クリックで開く"
  } else {
    "Ctrl+クリックで開く"
  }
}

///|
/// 格子の上のカーソル。見出しの境は大きさを変える形、フィルハンドルは十字、開くキーを押しながらリンクのセルに
/// 載せたときだけ指（ふつうのクリックはセルを選ぶので、キーを押していないときは指にしない）。ほかは既定。
fn grid_cursor(
  border : @core.Axis?,
  on_fill~ : Bool,
  link_held~ : Bool,
  over_link~ : Bool,
) -> String {
  match border {
    Some(Cols) => "col-resize"
    Some(Rows) => "row-resize"
    None =>
      if on_fill {
        "crosshair"
      } else if link_held && over_link {
        "pointer"
      } else {
        ""
      }
  }
}

///|
/// ポインタをセル at に載せた。札が変わるなら描き直す。
fn hover_link(app : App, at : @core.CellRef?) -> Unit {
  if app.link.hover != at {
    app.link.hover = at
    schedule(app)
  }
}

///|
/// セル at のリンク。
fn link_at(sv : SheetView, at : @core.CellRef?) -> LinkAt? {
  at.bind(p => sv.link(p.row, p.col).map(link => { at: p, link, }))
}

///|
/// 札を描き直す（draw の終わりに呼ぶ）。出すリンクが無いか、セルが見えなければ隠す。
fn render_link(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let (key, at) = match
    link_to_show(
      link_at(sv, app.link.hover),
      app.sel.cursor,
      editing=app.is_editing(),
    ) {
    None => ("", "")
    Some(l) =>
      match cell_in_view(sv, l.at.row, l.at.col, vw, vh) {
        None => ("", "")
        Some((x, y, w, h)) =>
          (
            (
              {
                "at": Json::array([
                  Json::number(l.at.row.to_double()),
                  Json::number(l.at.col.to_double()),
                ]),
                "link": Json::string(l.link),
                "hint": Json::string(link_hint(app.link.mac)),
              } : Json).stringify(),
            (
              {
                "x": Json::number(x),
                "y": Json::number(y),
                "w": Json::number(w),
                "h": Json::number(h),
                // セルの上に置くときも、上の端は列の見出しの下で止める
                "top": Json::number(gutter_h),
              } : Json).stringify(),
          )
      }
  }
  if key != app.link.drawn {
    app.link.drawn = key
    show_link_card(key)
  }
  if at != "" {
    place_link_card(at)
  }
}
