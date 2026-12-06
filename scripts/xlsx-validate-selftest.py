#!/usr/bin/env python3
"""scripts/xlsx-validate.py が、わざと壊したブックで落ちることを確かめる。

    python3 -I scripts/xlsx-validate-selftest.py

scripts/make-check-book.py のブックを、壊し方ごとに 1 か所だけ書き換えて検査に通す。壊していないブックは
誤りが 0 件、壊したブックは、期待した部品に期待した文の誤りが出ることを見る。ケースごとに 1 行
（ok か NG、ケースの名前）を出し、1 つでも NG なら終了コード 1。
"""

import importlib.util
import os
import subprocess
import sys
import tempfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
# 下で読み込む 2 つのスクリプトの .pyc を scripts/__pycache__ に書かない
sys.dont_write_bytecode = True


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, file))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


validator = load("xlsx_validate", "xlsx-validate.py")
maker = load("make_check_book", "make-check-book.py")


def replace(part, old, new):
    """part の文字の old（1 つだけある）を new にする壊し方。"""

    def f(parts):
        text = parts[part]
        assert text.count(old) == 1, (part, old, text.count(old))
        parts[part] = text.replace(old, new)

    return f


def drop(part):
    def f(parts):
        del parts[part]

    return f


# (名前, 壊し方, 誤りが出る部品, 誤りの文に含まれる語)
CASES = [
    ("cellXfs の count を 1 つずらす", replace("xl/styles.xml", '<cellXfs count="3">', '<cellXfs count="4">'),
     "xl/styles.xml", "cellXfs"),
    ("fonts の count を 1 つずらす", replace("xl/styles.xml", '<fonts count="2">', '<fonts count="1">'),
     "xl/styles.xml", "fonts"),
    ("dxfs の count を 1 つずらす", replace("xl/styles.xml", '<dxfs count="1">', '<dxfs count="2">'),
     "xl/styles.xml", "dxfs"),
    ("sharedStrings の uniqueCount を 1 つずらす",
     replace("xl/sharedStrings.xml", 'uniqueCount="3"', 'uniqueCount="4"'), "xl/sharedStrings.xml", "uniqueCount"),
    ("metadata の cellMetadata の count を 1 つずらす",
     replace("xl/metadata.xml", '<cellMetadata count="1">', '<cellMetadata count="2">'), "xl/metadata.xml",
     "cellMetadata"),
    ("mergeCells の count を 1 つずらす",
     replace("xl/worksheets/sheet1.xml", '<mergeCells count="1">', '<mergeCells count="2">'),
     "xl/worksheets/sheet1.xml", "mergeCells"),
    ("rels の先の部品を消す", drop("xl/sharedStrings.xml"), "xl/_rels/workbook.xml.rels", "Target"),
    ("rels の Target を無い部品にする",
     replace("xl/_rels/workbook.xml.rels", 'Target="metadata.xml"', 'Target="nothing.xml"'),
     "xl/_rels/workbook.xml.rels", "nothing.xml"),
    ("rels の Id を重ねる", replace("xl/_rels/workbook.xml.rels", 'Id="rId5"', 'Id="rId4"'),
     "xl/_rels/workbook.xml.rels", "Id"),
    ("Override の指す部品を消す", drop("xl/metadata.xml"), "[Content_Types].xml", "Override"),
    ("部品の型を消す（Override も Default も無い）",
     lambda parts: [
         replace("[Content_Types].xml", '<Default Extension="xml" ContentType="application/xml"/>', "")(parts),
         replace("[Content_Types].xml",
                 '<Override PartName="/xl/worksheets/sheet2.xml" '
                 'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>', "")(parts),
     ],
     "xl/worksheets/sheet2.xml", "型"),
    ("シートの r:id を関係に無いものにする", replace("xl/workbook.xml", 'r:id="rId2"', 'r:id="rId9"'),
     "xl/workbook.xml", "r:id"),
    ("シートの名前を重ねる", replace("xl/workbook.xml", '<sheet name="B"', '<sheet name="a"'),
     "xl/workbook.xml", "名前"),
    ("sheetId を重ねる", replace("xl/workbook.xml", 'sheetId="2"', 'sheetId="1"'), "xl/workbook.xml", "sheetId"),
    ("localSheetId をシートの数の外にする", replace("xl/workbook.xml", 'localSheetId="1"', 'localSheetId="2"'),
     "xl/workbook.xml", "localSheetId"),
    ("セルの s を cellXfs の数の外にする", replace("xl/worksheets/sheet1.xml", 's="2"', 's="3"'),
     "xl/worksheets/sheet1.xml", "cellXfs"),
    ("共有文字列の番号を数の外にする",
     replace("xl/worksheets/sheet1.xml", '<c r="A3" t="s"><v>2</v>', '<c r="A3" t="s"><v>3</v>'),
     "xl/worksheets/sheet1.xml", "共有文字列"),
    ("cm を metadata の数の外にする", replace("xl/worksheets/sheet1.xml", 'cm="1"', 'cm="2"'),
     "xl/worksheets/sheet1.xml", "cm"),
    ("numFmtId を重ねる",
     replace("xl/styles.xml", '<numFmts count="1"><numFmt numFmtId="164" formatCode="0.0%"/>',
             '<numFmts count="2"><numFmt numFmtId="164" formatCode="0.0%"/><numFmt numFmtId="164" formatCode="0"/>'),
     "xl/styles.xml", "numFmtId"),
    ("xf の numFmtId を numFmts に無いものにする",
     replace("xl/styles.xml", '<xf numFmtId="164"', '<xf numFmtId="165"'), "xl/styles.xml", "numFmtId"),
    ("xf の fontId を数の外にする", replace("xl/styles.xml", 'fontId="1"', 'fontId="2"'), "xl/styles.xml", "fontId"),
    ("cfRule の dxfId を数の外にする", replace("xl/worksheets/sheet1.xml", 'dxfId="0"', 'dxfId="1"'),
     "xl/worksheets/sheet1.xml", "dxfId"),
    ("行の番号を逆にする",
     replace("xl/worksheets/sheet1.xml", '<row r="3">', '<row r="1">'), "xl/worksheets/sheet1.xml", "行"),
    ("結合を重ねる",
     replace("xl/worksheets/sheet1.xml", '<mergeCells count="1"><mergeCell ref="F1:G2"/>',
             '<mergeCells count="2"><mergeCell ref="F1:G2"/><mergeCell ref="G2:H3"/>'),
     "xl/worksheets/sheet1.xml", "重なる"),
    ("XSD に無い要素を足す（count などの数は合う）",
     replace("xl/worksheets/sheet1.xml", "<sheetData>", "<nosuch/><sheetData>"), "xl/worksheets/sheet1.xml", "XSD"),
    ("XSD に合わない属性の値にする",
     replace("xl/worksheets/sheet1.xml", 'operator="greaterThan"', 'operator="bigger"'),
     "xl/worksheets/sheet1.xml", "XSD"),
]


def build(path, mutate):
    parts = dict(maker.PARTS)
    if mutate:
        mutate(parts)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, text in parts.items():
            z.writestr(name, text.encode("utf-8"))


def main():
    xsd_dir = subprocess.run(
        [os.path.join(HERE, "fetch-ecma-xsd.sh")], capture_output=True, text=True, check=True
    ).stdout.strip()
    ng = 0
    with tempfile.TemporaryDirectory() as tmp:
        clean = os.path.join(tmp, "clean.xlsx")
        build(clean, None)
        book, _ = validator.validate(clean, xsd_dir)
        if book.errors:
            ng += 1
            print("NG 壊していないブックに誤りがある: %s" % book.errors)
        else:
            print("ok 壊していないブックは誤りが 0 件")
        for i, (name, mutate, part, word) in enumerate(CASES):
            path = os.path.join(tmp, "%d.xlsx" % i)
            build(path, mutate)
            book, _ = validator.validate(path, xsd_dir)
            hit = [e for e in book.errors if e["part"] == part and word in e["message"]]
            if hit:
                print("ok %s" % name)
            else:
                ng += 1
                print("NG %s: 期待した誤り（%s の「%s」）が無い。出た誤り: %s" % (name, part, word, book.errors))
    return 1 if ng else 0


if __name__ == "__main__":
    sys.exit(main())
