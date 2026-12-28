# xcel

xcelは、ローカルで動くExcel互換の表計算。`.xlsx`をそのまま開き、人とClaude Codeが同じブックで一緒に作業する。エージェントはCLIで読み書きし、人はブラウザで見て直す。人はセルや範囲にコメントを付け、画面から直接Claude Codeのセッションへ送れる。MoonBitで、データの操作から画面まで書く。

作りは、同じ作者のホワイトボードxwbにならう。画面のコメントをClaude Codeへ届ける仕組み（Claude Codeのチャネル）も、xwbと同じ形にする。

## 何のために作るか

エージェントが取引先の`.xlsx`を扱うとき、いまはMarkdownに直してから読んでいる。直すと次が消える。

- 条件付き書式の色（ガントの棒）、結合セル、入力規則の選択肢、コメント
- 版の違い。新しい版が届くたびに全部を読み直す
- どちらが新しいか。原本と写しが2つになる

xcelは写しを作らず、原本の`.xlsx`を直接読む。条件付き書式は「どのセルに色が付くか」まで評価して返し、2つの版の差分をセル単位で出す。

## 互換の範囲

最終的にはExcelとの完全な互換を目指す。最初の版（MVP）では、実際に使うブックに出てくる書式と関数に加え、新しく書く式でよく使う関数（集計、条件、検索、文字、日付）を実装し、残りは使う場面が来た順に足す。どの範囲でも、解釈しない部品は壊さずに保存し直す。

目標にしないのは、複数人の同時編集（使うのは手元の1人と、そのエージェント）と、クラウドへの保存、共有。

## 到達点

1. **読む**（済み。CLIの使い方は[docs/agent-guide.md](docs/agent-guide.md)）: ブックを開き、CLIでシートごとの値、式、結合、条件付き書式の評価結果をJSONで出す。何も変えずに保存し直したファイルが、Excelで元と同じに見える。2つの版の差分（変わったセル）をCLIで出す
2. **見る**（済み。`xcel-serve <book.xlsx>`）: ブラウザでシートを表示する。固定した行と列、列の幅、書式、条件付き書式の色を再現する
3. **一緒に直す**（作った。保存したブックをExcelで開けるかと、実際のClaude Codeのセッションへコメントが届くかは未確認）: 人がブラウザで、エージェントがCLIで値と式を書き、再計算する。人の変更をエージェントが読める。人がセルや範囲に付けたコメントを、画面からClaude Codeへ送り、返事がそのコメントに付く
4. **つなぐ**（済み。`xcel table … --as xwb`）: xwb（ローカルのホワイトボード）のボードに、ブックの範囲を表として貼る。貼るのは値の写しで、ブックを変えても表は変わらない

要件の細かい決めごとは[docs/requirements.md](docs/requirements.md)にある。

## 使い始める

MoonBitの道具は[mise](https://mise.jdx.dev/)で入れる。

```sh
mise install
moon version --all
```

## コメントを Claude に届ける（Claude Code のチャネル）

人が画面でセルや範囲に付けたコメントは、Claude Code の[チャネル](https://code.claude.com/docs/en/channels-reference.md)（研究プレビューの機能）を通ってセッションに届く。Claude は CLI の`xcel reply`でそのコメントに返事を書き、`xcel resolve`で解決にする。チャネルは xwb と同じく届けるだけで、道具を持たない。

`moon build --target native --release`で`xcel`を作り、届けたいセッションのプロジェクトの`.mcp.json`に足す。

```json
{
  "mcpServers": {
    "xcel": { "command": "<xcel のリポジトリ>/_build/native/release/build/cmd/xcel/xcel.exe", "args": ["channel"] }
  }
}
```

セッションは旗を付けて起動する。

```sh
claude --dangerously-load-development-channels server:xcel
```

- 届け先は、作業フォルダの下にそのブックがあるセッション。フォルダを変えるなら`"args": ["channel", "--root", "<フォルダ>"]`。チャネルは、動いている`xcel-serve`の全部につなぐ（`XCEL_PORT`を変えて開いたブックにも届く）。サーバーは起動するとポート、PID、開いたブックを`~/.cache/xcel/servers/`に書き、終わるときに消す。CLI もこの記録で、渡したブックを開いたサーバーを探す
- 旗なしで起動したセッションは、届いた知らせを捨てる。`xcel channel`は親のプロセスの引数に旗があるかを見て、無ければ届け先に数えない。引数を読めない起動のしかたで届け先にならないときは、`env`に`XCEL_CHANNEL_FORCE=1`を入れる
- コメントは xlsx に書かず、ブックの横の`<book>.xlsx.xcel.json`に置く
- つながっているチャネルは`xcel channels`で見られる
