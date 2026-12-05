///|
/// 関数の値を呼べる深さの限り（native）。LAMBDA の文書は「再帰の呼び出しが多すぎれば #NUM! を返しうる」とだけ書き、
/// 数を書かない（https://support.microsoft.com/en-us/excel/functions/lambda-function）。
/// 限りはスタックが溢れない深さで決めている。本体に IF と LET のある再帰（テストの SUMTO）は、テストの実行で
/// 500 段は通り、1000 段でスタックが溢れて落ちた（2026-12-06、debug ビルド）。半分の 256 にしている。
/// FIXME: Excel の限りの数を確かめていない。本体の重い再帰は、256 段より前に溢れうる。
let max_calls : Int32 = 256
