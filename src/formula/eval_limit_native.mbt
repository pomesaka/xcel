///|
/// 評価の再帰の深さの限り（native）。式の木の深さ（max_expr_depth）は構文解析が限るので、これを超えるのは、
/// 定義された名前の中へ重ねて入る評価と、自分を呼ぶ LAMBDA だけ。
/// 限りはスタックが溢れない深さで決めた。測った結果（2026-12-06、debug ビルドのテスト）: 関数を 1 段ずつ入れ子にした
/// 木（ABS、IF、LET、SUM、INDEX、IFERROR、MAP、SUMPRODUCT、XLOOKUP、TEXTJOIN、REDUCE、CHOOSE、SWITCH、FILTER、
/// LET の中の関数の値、SUMIFS）は 1,400 段まで通り、ABS は 2,000 段で溢れた。本体に IF と LET のある再帰
/// （テストの SUMTO、1 回の呼び出しで 4 段）は 800 回で通り、1,600 回で溢れた。
/// LAMBDA の文書は「再帰の呼び出しが多すぎれば #NUM! を返しうる」とだけ書き、数を書かない
/// （https://support.microsoft.com/en-us/excel/functions/lambda-function）。FIXME: Excel の再帰の限りを確かめていない。
let max_eval_depth : Int32 = 1000
