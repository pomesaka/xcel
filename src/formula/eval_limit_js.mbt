///|
/// 評価の再帰の深さの限り（js）。native（eval_limit_native.mbt）より小さいのは、node のスタックが浅いため。
/// 測った結果（2026-12-06、moon test の node）: 関数を 1 段ずつ入れ子にした木は、ABS、IF、MAP、SUMPRODUCT の
/// どれも 128 段で通り、MAP と SUMPRODUCT が 192 段で溢れた。js で式を計算するのはテストだけで、画面は計算しない。
let max_eval_depth : Int32 = 128
