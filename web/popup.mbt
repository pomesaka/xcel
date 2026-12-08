///|
/// 画面に浮いているメニュー。同時に開くのは 1 つだけで、開くと前のメニューを閉じる。
/// 右クリックのメニューは DOM が Esc、Tab、外の mousedown で閉じ、setup_context_menu の on_close で Closed にする。
/// ▼ のメニューは同じ閉じ方を cancel の出来事で受ける（on_filter_event）。
priv enum Popup {
  Closed
  /// ▼ を押し、列の値を取っている（列の位置）。届く前にほかのメニューを開くか別の ▼ を押したら、届いても開かない
  FilterLoading(Int32)
  /// 右クリックのメニュー（context_ui.mbt）
  LineMenu(OpenMenu)
  /// ▼ のメニュー（filter_ui.mbt）
  FilterMenu(FilterMenu)
}

///|
/// 列 col の ▼ の値が届き、メニュー m を開いてよいなら、開いた状態。待っている間にほかへ移っていたら None。
fn Popup::filter_arrived(self : Popup, col : Int32, m : FilterMenu) -> Popup? {
  match self {
    FilterLoading(c) if c == col => Some(FilterMenu(m))
    _ => None
  }
}

///|
/// 右クリックのメニューの DOM が、項目を押さずに閉じた。ほかの状態は変えない。
fn Popup::line_dismissed(self : Popup) -> Popup {
  match self {
    LineMenu(_) => Closed
    p => p
  }
}

///|
/// p を開き、前に開いていたメニューの DOM を閉じる。
fn open_popup(app : App, p : Popup) -> Unit {
  close_popup_dom(app.popup)
  app.popup = p
}

///|
/// 開いているメニューを閉じ、格子に focus を戻す。
fn close_popup(app : App) -> Unit {
  close_popup_dom(app.popup)
  app.popup = Closed
  focus_editor()
}

///|
fn close_popup_dom(p : Popup) -> Unit {
  match p {
    Closed | FilterLoading(_) => ()
    LineMenu(_) => hide_line_menu()
    FilterMenu(_) => close_filter_menu()
  }
}
