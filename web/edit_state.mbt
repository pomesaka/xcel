///|
/// 打つ先のセルの編集の状態と出来事の関数は web/edit のパッケージにある。web からは出来事の関数が返した値でしか
/// app.edit を置き換えられない（Edit を外から組めない）。
using @edit {
  type Edit,
  type Typing,
  type Suggest,
  type PointEdit,
  type EditClash,
  type ClashCommit,
  type Author,
}

///|
/// 編集しているか。
fn App::is_editing(self : App) -> Bool {
  self.edit.is_typing()
}

///|
/// 打っている間なら、出来事の関数 f で打っている状態を置き換える。編集していなければ何もしない。
fn App::update_typing(self : App, f : (Typing) -> Typing) -> Unit {
  self.edit = self.edit.update_typing(f)
}

///|
/// 打っている間の状態。編集していなければ None。
fn App::typing(self : App) -> Typing? {
  self.edit.typing()
}
