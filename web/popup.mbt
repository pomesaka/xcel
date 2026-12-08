///|
/// 画面に浮いているメニュー。同時に開くのは 1 つだけで、開くと前のメニューを閉じる。
/// app.popup は、open_popup、close_popup と、下の出来事の関数（Popup::*）の返す値でだけ書く。
/// 右クリックのメニューは DOM が Esc、Tab、外の mousedown で閉じ、setup_context_menu の on_close で Closed にする。
/// ▼ のメニューは同じ閉じ方を cancel の出来事で受ける（on_filter_event）。
priv enum Popup {
  Closed
  /// ▼ を押し、列の値を取っている。中身はその押しの番号（App の filter_presses）。届く前にほかのメニューを開くか
  /// ▼ を押し直したら（同じ列でも）、前の押しの返事は届いても開かず、閉じもしない
  FilterLoading(Int32)
  /// 右クリックのメニュー（context_ui.mbt）
  LineMenu(OpenMenu)
  /// ▼ のメニュー（filter_ui.mbt）
  FilterMenu(FilterMenu)
}

///|
/// 番号 press の ▼ の押しの値が届き、メニュー m を開いてよいなら、開いた状態。待っている間にほかへ移っていたら None。
fn Popup::filter_arrived(self : Popup, press : Int32, m : FilterMenu) -> Popup? {
  match self {
    FilterLoading(p) if p == press => Some(FilterMenu(m))
    _ => None
  }
}

///|
/// 番号 press の ▼ の押しの値を読めなかったか、取る間にほかのシートを開いた。その押しを待っていたときだけ
/// Closed に戻す（待つ間にほかのメニューを開くか ▼ を押し直していたら、そちらを残す）。
fn Popup::filter_failed(self : Popup, press : Int32) -> Popup {
  match self {
    FilterLoading(p) if p == press => Closed
    p => p
  }
}

///|
/// 右クリックのメニューの項目を押した（DOM はその時点で閉じている）。開いていたメニューと、閉じた後の状態。
/// 開いていなければ None（DOM だけ残った古い押し）。
fn Popup::line_picked(self : Popup) -> (OpenMenu, Popup)? {
  match self {
    LineMenu(m) => Some((m, Closed))
    _ => None
  }
}

///|
/// 格子を押した。▼ の値を待っていたらやめる（届いても開かない）。開いているメニューは DOM が外の押しで閉じ、
/// その知らせ（on_close、cancel）で閉じるので、ここでは変えない。
fn Popup::grid_pressed(self : Popup) -> Popup {
  match self {
    FilterLoading(_) => Closed
    p => p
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
