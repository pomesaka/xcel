---
name: verify-cells
description: xcel のセルの挿入と削除（POST /api/cells/insert と /api/cells/delete、CLI の insert-cells と delete-cells）を、実際のブックの複製を開いた release の xcel-serve に HTTP と CLI から当て、前後の読み、undo、保存と開き直し、calc-compare、XSD の検査で確かめる手順。
when_to_use: セルの挿入と削除、行と列の挿入と削除の undo、式の参照のずらし、条件付き書式と入力規則の範囲の分け方を変えたとき。画面からの確かめは .claude/skills/verify/SKILL.md を使う。
---

# セルの挿入と削除を HTTP と CLI で確かめる

コマンドはリポジトリの直下で、1 つずつ打つ。補助のスクリプトはこのフォルダにあり、作業のフォルダ（`XCEL_VERIFY_DIR`、既定 `~/.claude/tmp/xcel-cells-verify`）の決まった名前のファイル（`port`、`pid`、`version`、`book.xlsx`）で次のコマンドに値を渡すので、シェルの変数を持ち越さなくてよい。

能力の確かめのブック（`XCEL_CAPABILITY_XLSX`）は取引先の資料なので、スクリプトはセルの値とシート名を出さず、番地、件数、状態コードだけを出す。断る返事の `error` の文にはシート名が入るので、報告に写さない。

## 起動

```sh
.claude/skills/verify-cells/prepare.sh            # 作業コピーを写して release でビルドし、ブックを複製し、空きポートを選ぶ。省けば $XCEL_CAPABILITY_XLSX
.claude/skills/verify-cells/start.sh              # 複製を開く。「started pid=… port=…」が出れば使える
```

- `prepare.sh` は作業コピーを `$XCEL_VERIFY_DIR/snap` に写してからビルドする。ほかのセッションが同じ作業コピーで `moon build` しても、確かめているバイナリが入れ替わらない。写した版は `$XCEL_VERIFY_DIR/version` にある
- `start.sh` はログ（`serve.log`）の `open_ms` の行を待ち、ポートの持ち主が控えた PID かを確かめる

## 状態の確認

```sh
.claude/skills/verify-cells/status.sh
```

`OK pid=… port=… snap_version=…` が出れば操作してよい。PID が動いていない、ポートの持ち主が違う、開いているブックが `book.xlsx` でないときは `NG: …` で終わる。

## 操作

```sh
python3 -I .claude/skills/verify-cells/cells_flow.py     # down、right、up、left を HTTP と CLI で当て、前後を比べ、undo を送る
python3 -I .claude/skills/verify-cells/break_flow.py     # 間違えた本文、同時の 2 つ、書き込みやずれる編集を挟んだ undo、SSE
python3 -I .claude/skills/verify-cells/break_flow2.py    # 端の外への押し出し、古い base
python3 -I .claude/skills/verify-cells/formula_diff.py 0 H400:I401 left 8   # 1 つの操作で書き換わった式を前後で並べ、undo で戻す
```

- `cells_flow.py` は各ケースで、ブック全部のセルを `xcel read` で読み、操作し、読み直す。帯の中（`down` と `up` は範囲の列、`right` と `left` は範囲の行）のセルは期待どおりにずれたか、帯の外は同じ所にあるかを、型と値で比べる。式の値の違いは `band_bad` と `out_bad` に番地と `formula` で出る。帯を一部だけ含む範囲（`$G100:$J100` など）は変えない決まりなので、その式の値が変わるのは正しい。`formula_diff.py` で式の書き換えを見て、決まりどおりかを確かめる
- その後に返事の `undo` を逆の口（挿入なら `/api/rows/delete` か `/api/cols/delete`、削除なら `/api/rows/insert` か `/api/cols/insert`）へ送り、全部のセルと結合が前と同じか（`undo_restored`）、同じ `undo` の 2 回めが 409 か（`undo_again_status`）を見る。結果は `$XCEL_VERIFY_DIR/cells_flow.out.json` にも書く
- ケース（範囲と入口）は `cells_flow.py` の `CASES` にある。能力の確かめのブックの並び（最初のシートの B〜F 列と Q 列に式、結合が B3:E4 など、2 つめと 3 つめのシートにオートフィルター）に合わせてあるので、別のブックでは `xcel sheets` と `xcel read` の件数を見て選び直す
- HTTP は `x-xcel-token`（`~/.cache/xcel/token`）と `host: 127.0.0.1:<port>` の見出しが要る。CLI は `XCEL_PORT=<port>` を付けると、そのサーバーを通す（`xc.py` の `cli` と `http`）

## 証拠

```sh
python3 -I .claude/skills/verify-cells/save_flow.py     # 8 つの操作を当てて xcel save、サーバーを起動し直し、セル、結合、規則、条件付き書式の塗りが同じかを見る
.claude/skills/verify-cells/compare-saved.sh            # 保存したブックの calc-compare と XSD の検査
```

- `save_flow.py` は保存したブックを `$XCEL_VERIFY_DIR/saved.xlsx` に写し、サーバーを起動し直す（PID は `pid` に書き直す）。`cells_and_merged_same True` と、シートごとの `validations_same`、`cf_rules_same`、`cf_eval_same` が全部 True であること
- `compare-saved.sh` は `calc-compare` の「食い違い: 0」と、`scripts/xlsx-validate.py --baseline orig.xlsx saved.xlsx` の `errors` が 0 かを出す。`scripts/save-validate.sh --book <ブック>` は渡したブックをさらに編集し、渡したブックを基準（`--baseline`）にして比べるので、保存したブックが元から持つ誤りは数えない。セルの挿入と削除で入った誤りを見るのは `compare-saved.sh` のほう
- `cells_flow.py` の後に打ってもよい。`right` の挿入を undo で戻した後も、条件付き書式と入力規則の範囲は分かれたまま残る（覆うセルと評価した塗りは前と同じ）ので、そのときの保存では `sqref` が長くなる。分かれ方は `unzip -p "$XCEL_VERIFY_DIR/saved.xlsx" xl/worksheets/sheet1.xml | rg -o 'sqref="[^"]*"'` で見る
- 確かめた版は `$XCEL_VERIFY_DIR/version`

## 片付け

```sh
.claude/skills/verify-cells/stop.sh
```

`start.sh` が控えた PID だけを止める。`orig.xlsx`、`saved.xlsx`、`cells_flow.out.json`、`serve.log` は `$XCEL_VERIFY_DIR` に残る。取引先のブックの複製なので、報告を書き終えたら `$XCEL_VERIFY_DIR` の `*.xlsx` を消す。
