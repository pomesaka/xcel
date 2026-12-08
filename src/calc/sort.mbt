///|
/// 行の並べ替え（@core.RowOrder）を当てる唯一の入口。CellWriter::apply_row_order は Calc の書き込み口で、ここから呼ぶ。
/// 動いた式の相対の参照を行の差だけずらし（@formula.sort_rewrite）、依存を作り直し、動いた式と、範囲を読む式と、
/// 空いたか埋まったセルに塞がれうるこぼれる式と、それらの下流を計算し直す。依存を作り直すので、評価で決まる参照と
/// 揮発性の関数は全部計算し直す。
/// 書き戻せない並べ替え（表やメモのあるシートなど）も通るので、受ける口（サーバー）は先に src/xlsx の Book::check_sort で確かめる。
pub fn Calc::sort_rows(
  self : Calc,
  order : @core.RowOrder,
) -> Result[(Report, @core.RowOrderReport), CalcError] {
  // 報告の式の形は移動と同じ（MovedFormula）なので、移動の報告の形から取る
  self
  .apply(Sort(order))
  .map(p => {
    (
      p.0,
      { rewritten: p.1.report.move_report().rewritten, changed: order.range, },
    )
  })
}
