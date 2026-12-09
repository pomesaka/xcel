"""docs/agent-guide.md の check の規則の表が、規則の登録（xcel rules --markdown）と同じかを確かめる。

使い方:
  python3 -I scripts/rules-doc.py <xcel rules --markdown の出力のファイル>            # 食い違えば終了コード 1
  python3 -I scripts/rules-doc.py --self-test <同じファイル>                      # 壊した写しで落ちることを確かめる

表は agent-guide の `<!-- rules:begin -->` と `<!-- rules:end -->` の間に置く。印が無ければ落とす
（比べる物が無いまま通り続けるのを止める）。self-test は文書を読むだけで書き換えない。
"""
import sys
from pathlib import Path

DOC = Path(__file__).resolve().parent.parent / "docs" / "agent-guide.md"
BEGIN = "<!-- rules:begin -->"
END = "<!-- rules:end -->"


def mismatch(doc: str, table: str) -> str | None:
    """食い違いの理由。同じなら None。"""
    if doc.count(BEGIN) != 1 or doc.count(END) != 1:
        return f"{DOC.name} に {BEGIN} と {END} が 1 つずつ無い"
    inner = doc.split(BEGIN, 1)[1].split(END, 1)[0]
    if inner.strip() != table.strip():
        return (
            f"{DOC.name} の check の規則の表が、規則の登録と違う。"
            "`moon run cmd/xcel -- rules --markdown` の出力を印の間に貼る"
        )
    return None


def self_test(doc: str, table: str) -> None:
    lines = table.strip().split("\n")
    rows = lines[2:]
    variants = {
        "行を消す": "\n".join(lines[:-1]),
        "直すを書き換える": table.replace("propose", "fix", 1),
        "行の順を入れ替える": "\n".join(lines[:2] + rows[::-1]) if len(rows) > 1 else None,
    }
    for name, broken in variants.items():
        if broken is None:
            continue
        assert mismatch(doc, broken) is not None, f"self-test: {name} で落ちない"
    for name, broken_doc in {
        "begin の印が無い": doc.replace(BEGIN, ""),
        "end の印が無い": doc.replace(END, ""),
    }.items():
        assert mismatch(broken_doc, table) is not None, f"self-test: {name} で落ちない"


def main() -> int:
    args = sys.argv[1:]
    test = args[:1] == ["--self-test"]
    if test:
        args = args[1:]
    if len(args) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    table = Path(args[0]).read_text(encoding="utf-8")
    doc = DOC.read_text(encoding="utf-8")
    if test:
        self_test(doc, table)
        return 0
    reason = mismatch(doc, table)
    if reason:
        print(reason, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
