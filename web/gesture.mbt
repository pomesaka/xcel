///|
/// 格子で指（ボタン）が掴んでいる操作。押してから離すまで、同時に 1 つだけ。参照を差すドラッグは、編集を終えれば
/// 一緒に消えるよう、ここでなく編集の中（Typing.held）に置く。
priv enum Gesture {
  /// 何も掴んでいない
  Free
  /// 見出しの境を掴んで、行の高さか列の幅を変えている（resize.mbt）
  Sizing(Resizing)
  /// フィルのハンドルを掴んでいる（fill_ui.mbt）
  Filling(Filling)
  /// 行か列の見出しを押して、丸ごと選ぶ範囲を広げている向き
  Selecting(@core.Axis)
}
