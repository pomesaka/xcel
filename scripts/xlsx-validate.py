#!/usr/bin/env python3
"""xlsx を、Excel が開けない形になっていないかを機械で確かめる。

    python3 -I scripts/xlsx-validate.py [--baseline 元.xlsx] [--no-xsd] <book.xlsx>...

確かめること:
- パッケージ: [Content_Types].xml が全部の部品に型を与えるか、Override の指す部品があるか、.rels の Id が重ならず、
  内側の Target の部品があるか、ルートの関係が officeDocument を持つか
- workbook: シートの r:id が関係にあるか、シートの名前（重なり、長さ、使えない文字）と sheetId の重なり、
  定義された名前の localSheetId がシートの数の中か
- styles.xml: count の付いた並び（numFmts、fonts、fills、borders、cellStyleXfs、cellXfs、cellStyles、dxfs）の count と
  要素の数、numFmtId の重なり、xf の fontId、fillId、borderId、numFmtId、xfId が範囲の中か
- シート: セルの s が cellXfs の数の中か、t="s" の v が共有文字列の数の中か、cm と vm が metadata の数の中か、
  行とセルの番地の順と重なり、セルの番地が行と合うか、mergeCells の count と重なり、条件付き書式の dxfId、
  r:id が関係にあるか
- sharedStrings: uniqueCount と si の数、count と t="s" のセルの数
- metadata: cellMetadata と valueMetadata の count と bk の数
- XSD: ECMA-376 第 5 版の Transitional の XML Schema（scripts/fetch-ecma-xsd.sh が取得）で、型の分かる部品を
  xmllint で検証する。mc:Ignorable の名前空間と mc:AlternateContent は、Markup Compatibility の決まりで外してから通す

--baseline を渡すと、元のブックに同じ部品の同じ誤りがあれば数えない（取引先のブックが元から持つ誤りを、xcel の
保存のせいにしない）。

出力は、ブックごとに 1 行の JSON（{"file", "errors": [...], "warnings": [...], "xsd_skipped": [部品]}）。
誤りがあれば終了コード 1。誤りの文に、セルの値と文字は入れない（xmllint の文の引用は伏せる）。
"""

import json
import os
import posixpath
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile

NS_MAIN = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
NS_R = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
NS_PKG_REL = "http://schemas.openxmlformats.org/package/2006/relationships"
NS_CT = "http://schemas.openxmlformats.org/package/2006/content-types"
NS_MC = "http://schemas.openxmlformats.org/markup-compatibility/2006"
REL_OFFICE_DOC = NS_R + "/officeDocument"

T_SHEET = "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"
# 型から、検証に使う XSD（scripts/fetch-ecma-xsd.sh の置き場からの相対）
XSD_OF_TYPE = {
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml": "transitional/sml.xsd",
    "application/vnd.ms-excel.sheet.macroEnabled.main+xml": "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.template.main+xml": "transitional/sml.xsd",
    T_SHEET: "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.chartsheet+xml": "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml": "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml": "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheetMetadata+xml": "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.calcChain+xml": "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.table+xml": "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.comments+xml": "transitional/sml.xsd",
    "application/vnd.openxmlformats-officedocument.drawing+xml": "transitional/dml-spreadsheetDrawing.xsd",
    "application/vnd.openxmlformats-officedocument.drawingml.chart+xml": "transitional/dml-chart.xsd",
    "application/vnd.openxmlformats-officedocument.theme+xml": "transitional/dml-main.xsd",
    "application/vnd.openxmlformats-package.relationships+xml": "opc/opc-relationships.xsd",
    "application/vnd.openxmlformats-package.core-properties+xml": "opc/opc-coreProperties.xsd",
    "application/vnd.openxmlformats-officedocument.extended-properties+xml": "transitional/shared-documentPropertiesExtended.xsd",
}
CT_XSD = "opc/opc-contentTypes.xsd"
# count を持つ styles.xml の並び（並びの要素の名前、子の名前）
STYLE_LISTS = [
    ("numFmts", "numFmt"),
    ("fonts", "font"),
    ("fills", "fill"),
    ("borders", "border"),
    ("cellStyleXfs", "xf"),
    ("cellXfs", "xf"),
    ("cellStyles", "cellStyle"),
    ("dxfs", "dxf"),
]
# 組み込みの表示の形式の番号の上限。164 から上はブックが numFmts で定める
BUILTIN_NUMFMT_MAX = 163
SHEET_NAME_BAD = re.compile(r"[\\/?*\[\]:]")
CELL_REF = re.compile(r"^([A-Z]{1,3})([0-9]+)$")


def q(ns, local):
    return "{%s}%s" % (ns, local)


def col_number(letters):
    n = 0
    for ch in letters:
        n = n * 26 + (ord(ch) - 64)
    return n


def parse_ref(ref):
    m = CELL_REF.match(ref or "")
    if not m:
        return None
    return int(m.group(2)), col_number(m.group(1))


def parse_range(text):
    parts = text.split(":")
    a = parse_ref(parts[0])
    b = parse_ref(parts[-1])
    if a is None or b is None:
        return None
    return (min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1]))


def int_attr(e, name):
    v = e.get(name)
    if v is None:
        return None
    try:
        return int(v)
    except ValueError:
        return None


class Book:
    def __init__(self, path):
        self.path = path
        self.zip = zipfile.ZipFile(path)
        self.names = [n for n in self.zip.namelist() if not n.endswith("/")]
        self.parts = set(self.names)
        self.errors = []
        self.warnings = []
        self.types = {}
        self.xml_cache = {}

    def err(self, part, msg):
        self.errors.append({"part": part, "message": msg})

    def warn(self, part, msg):
        self.warnings.append({"part": part, "message": msg})

    def xml(self, part):
        """部品を読んだ根の要素。部品が無いか XML として読めなければ None（無いことは check_package が誤りにする）。"""
        if part not in self.parts:
            return None
        if part not in self.xml_cache:
            try:
                self.xml_cache[part] = ET.fromstring(self.zip.read(part))
            except ET.ParseError as e:
                self.err(part, "XML として読めない: %s" % e.code)
                self.xml_cache[part] = None
        return self.xml_cache[part]


def rels_part_of(part):
    d, f = posixpath.split(part)
    return posixpath.join(d, "_rels", f + ".rels")


def source_of_rels(rels):
    d, f = posixpath.split(rels)
    return posixpath.join(posixpath.dirname(d), f[: -len(".rels")])


def resolve(source, target):
    if target.startswith("/"):
        return posixpath.normpath(target[1:])
    return posixpath.normpath(posixpath.join(posixpath.dirname(source), target))


def rels_of(book, part):
    """part の関係（Id から (Type, 解決した Target か None)）。関係の部品が無ければ空。"""
    rp = rels_part_of(part)
    out = {}
    if rp not in book.parts:
        return out
    root = book.xml(rp)
    if root is None:
        return out
    for r in root.findall(q(NS_PKG_REL, "Relationship")):
        target = None
        if r.get("TargetMode") != "External":
            target = resolve(part, r.get("Target", ""))
        out[r.get("Id")] = (r.get("Type"), target)
    return out


def check_package(book):
    ct = "[Content_Types].xml"
    if ct not in book.parts:
        book.err(ct, "無い")
        return
    root = book.xml(ct)
    if root is None:
        return
    defaults = {}
    overrides = {}
    for d in root.findall(q(NS_CT, "Default")):
        defaults[d.get("Extension", "").lower()] = d.get("ContentType")
    for o in root.findall(q(NS_CT, "Override")):
        name = o.get("PartName", "")
        key = name.lstrip("/").lower()
        if key in overrides:
            book.err(ct, "Override の PartName が重なる: %s" % name)
        overrides[key] = o.get("ContentType")
    lower_parts = {}
    for p in book.names:
        k = p.lower()
        if k in lower_parts:
            book.err(p, "大文字と小文字だけが違う部品がある: %s" % lower_parts[k])
        lower_parts[k] = p
    for key in overrides:
        if key not in lower_parts:
            book.err(ct, "Override の指す部品が無い: /%s" % key)
    for p in book.names:
        if p == ct:
            continue
        t = overrides.get(p.lower())
        if t is None:
            # splitext は「.rels」のようにドットで始まる名前を拡張子なしとみなすので、最後のドットの後ろを取る
            base = posixpath.basename(p)
            ext = base.rsplit(".", 1)[1].lower() if "." in base else ""
            t = defaults.get(ext)
        if t is None:
            book.err(p, "[Content_Types].xml に型が無い")
        else:
            book.types[p] = t
    # 関係
    for p in book.names:
        if not p.endswith(".rels"):
            continue
        root = book.xml(p)
        if root is None:
            continue
        src = source_of_rels(p) if p != "_rels/.rels" else ""
        if src and src not in book.parts:
            book.err(p, "関係の元の部品が無い: %s" % src)
        ids = set()
        for r in root.findall(q(NS_PKG_REL, "Relationship")):
            rid = r.get("Id")
            if rid in ids:
                book.err(p, "Id が重なる: %s" % rid)
            ids.add(rid)
            if r.get("TargetMode") == "External":
                continue
            target = resolve(src if src else "x", r.get("Target", "")) if src else posixpath.normpath(r.get("Target", "").lstrip("/"))
            if target not in book.parts:
                book.err(p, "%s の Target の部品が無い: %s" % (rid, target))
    root_rels = rels_of_root(book)
    if not any(t == REL_OFFICE_DOC for t, _ in root_rels.values()):
        book.err("_rels/.rels", "officeDocument の関係が無い")


def rels_of_root(book):
    out = {}
    if "_rels/.rels" not in book.parts:
        return out
    root = book.xml("_rels/.rels")
    if root is None:
        return out
    for r in root.findall(q(NS_PKG_REL, "Relationship")):
        out[r.get("Id")] = (r.get("Type"), posixpath.normpath(r.get("Target", "").lstrip("/")))
    return out


def workbook_part(book):
    for t, target in rels_of_root(book).values():
        if t == REL_OFFICE_DOC:
            return target
    return None


def typed(book, wb, rel_type):
    """workbook の関係のうち、型の名前が rel_type で終わる部品（先頭のもの）。"""
    for t, target in rels_of(book, wb).values():
        if t and t.endswith("/" + rel_type) and target:
            return target
    return None


def check_workbook(book):
    wb = workbook_part(book)
    if wb is None or wb not in book.parts:
        return None
    root = book.xml(wb)
    if root is None:
        return None
    rels = rels_of(book, wb)
    names = set()
    ids = set()
    sheets = []
    for s in root.iter(q(NS_MAIN, "sheet")):
        name = s.get("name", "")
        rid = s.get(q(NS_R, "id"))
        if rid not in rels:
            book.err(wb, "シートの r:id が関係に無い: %s" % rid)
        if name.lower() in names:
            book.err(wb, "シートの名前が重なる（大文字と小文字を区別しない）")
        names.add(name.lower())
        if not 1 <= len(name) <= 31:
            book.err(wb, "シートの名前の長さが 1 から 31 の外: %d" % len(name))
        if SHEET_NAME_BAD.search(name) or name.startswith("'") or name.endswith("'"):
            book.err(wb, "シートの名前に使えない文字がある")
        sid = s.get("sheetId")
        if sid in ids:
            book.err(wb, "sheetId が重なる: %s" % sid)
        ids.add(sid)
        sheets.append((rid, rels.get(rid, (None, None))[1]))
    for d in root.iter(q(NS_MAIN, "definedName")):
        k = int_attr(d, "localSheetId")
        if k is not None and not 0 <= k < len(sheets):
            book.err(wb, "定義された名前の localSheetId がシートの数の外: %d" % k)
    return {"part": wb, "sheets": sheets}


def check_counted(book, part, parent, child):
    """count の付いた並び parent の、count と子の数。子の数を返す（並びが無ければ None）。"""
    if parent is None:
        return None
    n = len(parent.findall(q(NS_MAIN, child)))
    c = int_attr(parent, "count")
    if c is not None and c != n:
        book.err(part, "<%s> の count（%d）と <%s> の数（%d）が違う" % (local(parent.tag), c, child, n))
    return n


def local(tag):
    return tag.split("}", 1)[-1]


def check_styles(book, wb):
    part = typed(book, wb, "styles")
    info = {"xfs": None, "dxfs": 0}
    if part is None:
        return info
    root = book.xml(part)
    if root is None:
        return info
    counts = {}
    for parent, child in STYLE_LISTS:
        counts[parent] = check_counted(book, part, root.find(q(NS_MAIN, parent)), child)
    fmt_ids = set()
    nf = root.find(q(NS_MAIN, "numFmts"))
    if nf is not None:
        for f in nf.findall(q(NS_MAIN, "numFmt")):
            i = int_attr(f, "numFmtId")
            if i in fmt_ids:
                book.err(part, "numFmtId が重なる: %s" % i)
            fmt_ids.add(i)
    for parent in ("cellStyleXfs", "cellXfs"):
        lst = root.find(q(NS_MAIN, parent))
        if lst is None:
            continue
        for k, xf in enumerate(lst.findall(q(NS_MAIN, "xf"))):
            for attr, of in (("fontId", "fonts"), ("fillId", "fills"), ("borderId", "borders")):
                v = int_attr(xf, attr)
                if v is not None and (counts[of] is None or not 0 <= v < counts[of]):
                    book.err(part, "<%s> の %d 番の xf の %s（%d）が %s の数の外" % (parent, k, attr, v, of))
            v = int_attr(xf, "numFmtId")
            if v is not None and v > BUILTIN_NUMFMT_MAX and v not in fmt_ids:
                book.err(part, "<%s> の %d 番の xf の numFmtId（%d）が numFmts に無い" % (parent, k, v))
            if parent == "cellXfs":
                v = int_attr(xf, "xfId")
                if v is not None and (counts["cellStyleXfs"] is None or not 0 <= v < counts["cellStyleXfs"]):
                    book.err(part, "cellXfs の %d 番の xf の xfId（%d）が cellStyleXfs の数の外" % (k, v))
    info["xfs"] = counts["cellXfs"]
    info["dxfs"] = counts["dxfs"] or 0
    return info


def check_metadata(book, wb):
    part = typed(book, wb, "sheetMetadata")
    out = {"cell": 0, "value": 0}
    if part is None:
        return out
    root = book.xml(part)
    if root is None:
        return out
    for name, key in (("cellMetadata", "cell"), ("valueMetadata", "value")):
        out[key] = check_counted(book, part, root.find(q(NS_MAIN, name)), "bk") or 0
    return out


def check_sheet(book, part, styles, sst_count, meta):
    root = book.xml(part)
    if root is None:
        return 0
    rels = rels_of(book, part)
    for e in root.iter():
        rid = e.get(q(NS_R, "id"))
        if rid is not None and rid not in rels:
            book.err(part, "<%s> の r:id が関係に無い: %s" % (local(e.tag), rid))
    s_cells = 0
    data = root.find(q(NS_MAIN, "sheetData"))
    prev_row = 0
    if data is not None:
        for row in data.findall(q(NS_MAIN, "row")):
            r = int_attr(row, "r")
            if r is None:
                r = prev_row + 1
            if r <= prev_row:
                book.err(part, "行の番号が増えない: %d の後に %d" % (prev_row, r))
            prev_row = r
            prev_col = 0
            for c in row.findall(q(NS_MAIN, "c")):
                ref = c.get("r")
                if ref is not None:
                    p = parse_ref(ref)
                    if p is None:
                        book.err(part, "セルの番地が読めない（%d 行目）" % r)
                        continue
                    if p[0] != r:
                        book.err(part, "セル %s が %d 行目の <row> にある" % (ref, r))
                    col = p[1]
                else:
                    col = prev_col + 1
                    ref = "%d 行目の %d 列目" % (r, col)
                if col <= prev_col:
                    book.err(part, "セルの列が増えない: %s" % ref)
                prev_col = col
                s = int_attr(c, "s")
                if s is not None and s != 0 and (styles["xfs"] is None or not 0 <= s < styles["xfs"]):
                    book.err(part, "セル %s の s（%d）が cellXfs の数の外" % (ref, s))
                if c.get("t") == "s":
                    s_cells += 1
                    v = c.find(q(NS_MAIN, "v"))
                    k = None
                    if v is not None and v.text is not None:
                        try:
                            k = int(v.text)
                        except ValueError:
                            k = None
                    if k is None or not 0 <= k < sst_count:
                        book.err(part, "セル %s の共有文字列の番号が共有文字列の数の外" % ref)
                for attr, key in (("cm", "cell"), ("vm", "value")):
                    m = int_attr(c, attr)
                    if m is not None and not 1 <= m <= meta[key]:
                        book.err(part, "セル %s の %s（%d）が metadata の数の外" % (ref, attr, m))
    merges = root.find(q(NS_MAIN, "mergeCells"))
    if merges is not None:
        check_counted(book, part, merges, "mergeCell")
        seen = []
        for m in merges.findall(q(NS_MAIN, "mergeCell")):
            rg = parse_range(m.get("ref", ""))
            if rg is None:
                book.err(part, "結合の範囲が読めない")
                continue
            for o in seen:
                if rg[0] <= o[2] and o[0] <= rg[2] and rg[1] <= o[3] and o[1] <= rg[3]:
                    book.err(part, "結合の範囲が重なる: %s" % m.get("ref"))
                    break
            seen.append(rg)
    for cf in root.iter(q(NS_MAIN, "cfRule")):
        d = int_attr(cf, "dxfId")
        if d is not None and not 0 <= d < styles["dxfs"]:
            book.err(part, "条件付き書式の dxfId（%d）が dxfs の数の外" % d)
    return s_cells


def check_cells(book, wbinfo):
    wb = wbinfo["part"]
    styles = check_styles(book, wb)
    meta = check_metadata(book, wb)
    sst_part = typed(book, wb, "sharedStrings")
    sst_count = 0
    sst_root = book.xml(sst_part) if sst_part else None
    if sst_root is not None:
        sst_count = len(sst_root.findall(q(NS_MAIN, "si")))
        u = int_attr(sst_root, "uniqueCount")
        if u is not None and u != sst_count:
            book.err(sst_part, "uniqueCount（%d）と <si> の数（%d）が違う" % (u, sst_count))
    total = 0
    for _, part in wbinfo["sheets"]:
        if part and part in book.parts and book.types.get(part) == T_SHEET:
            total += check_sheet(book, part, styles, sst_count, meta)
    if sst_root is not None:
        c = int_attr(sst_root, "count")
        if c is not None and c != total:
            # Excel は読むときに count を使わないと考えられる（未確認）ので、警告にとどめる
            book.warn(sst_part, "count（%d）と t=\"s\" のセルの数（%d）が違う" % (c, total))


def strip_mc(root):
    """Markup Compatibility（ECMA-376 Part 3）の決まりで、無視してよい名前空間の要素と属性と、AlternateContent を外す。"""
    ignorable = set()
    for e in root.iter():
        v = e.get(q(NS_MC, "Ignorable"))
        if v:
            # 接頭辞から名前空間へは ElementTree が解かないので、文書の宣言から引く（呼び手が渡す）
            ignorable.update(v.split())
    return ignorable


def preprocess(data):
    """XSD に通す前の文字。mc:Ignorable の接頭辞の名前空間の要素と属性、mc:AlternateContent を外す。"""
    prefixes = {}
    for event, (prefix, uri) in ET.iterparse(__import__("io").BytesIO(data), events=("start-ns",)):
        prefixes.setdefault(prefix, uri)
    root = ET.fromstring(data)
    ignored_prefixes = strip_mc(root)
    ignored = {prefixes[p] for p in ignored_prefixes if p in prefixes}
    if not ignored and not any(
        e.tag == q(NS_MC, "AlternateContent") or (e.tag == T_TEXT and XML_SPACE in e.attrib) for e in root.iter()
    ):
        return data

    def ns_of(tag):
        return tag[1:].split("}", 1)[0] if tag.startswith("{") else ""

    def clean(e):
        for a in list(e.attrib):
            if ns_of(a) in ignored or a == q(NS_MC, "Ignorable"):
                del e.attrib[a]
        # ECMA の XSD は <t> を属性の無い単純型にしているが、Excel は <t xml:space="preserve"> を読み書きする
        # （MS-OI29500 2.1.678）。XSD の欠けなので、部品の誤りにしない
        if e.tag == T_TEXT:
            e.attrib.pop(XML_SPACE, None)
        kept = []
        for ch in list(e):
            if ch.tag == q(NS_MC, "AlternateContent"):
                fb = ch.find(q(NS_MC, "Fallback"))
                if fb is not None:
                    for x in fb:
                        clean(x)
                        kept.append(x)
            elif ns_of(ch.tag) in ignored:
                pass
            else:
                clean(ch)
                kept.append(ch)
        for ch in list(e):
            e.remove(ch)
        for ch in kept:
            e.append(ch)

    clean(root)
    return ET.tostring(root, encoding="utf-8", xml_declaration=True)


T_TEXT = q(NS_MAIN, "t")
XML_SPACE = "{http://www.w3.org/XML/1998/namespace}space"
QUOTED = re.compile(r"'([^']*)'")


def redact(msg):
    """xmllint の文の引用のうち、要素の名前（{名前空間}名前）と属性の名前でないもの（値）を伏せる。"""

    def one(m):
        s = m.group(1)
        if s.startswith("{") or re.fullmatch(r"[A-Za-z_][\w.:-]*", s) and m.start() > 0 and msg[: m.start()].endswith("attribute "):
            return m.group(0)
        return "'…'"

    return QUOTED.sub(one, msg)


def check_xsd(book, xsd_dir):
    skipped = []
    by_schema = {}
    tmp = tempfile.mkdtemp(prefix="xlsx-validate-")
    names = {}
    for i, p in enumerate(book.names):
        t = book.types.get(p)
        if p == "[Content_Types].xml":
            schema = CT_XSD
        else:
            schema = XSD_OF_TYPE.get(t)
        if schema is None:
            skipped.append(p)
            continue
        try:
            data = preprocess(book.zip.read(p))
        except ET.ParseError:
            continue
        f = os.path.join(tmp, "%d.xml" % i)
        with open(f, "wb") as fh:
            fh.write(data)
        names[f] = p
        by_schema.setdefault(schema, []).append(f)
    for schema, files in by_schema.items():
        # XSD がネットから読む Dublin Core と xml.xsd は、fetch-ecma-xsd.sh の catalog.xml で手元の写しに振り替える
        env = dict(os.environ, XML_CATALOG_FILES=os.path.join(xsd_dir, "catalog.xml"))
        res = subprocess.run(
            ["xmllint", "--nonet", "--noout", "--schema", os.path.join(xsd_dir, schema)] + files,
            capture_output=True,
            text=True,
            env=env,
        )
        for line in res.stderr.splitlines():
            if line.endswith(" validates"):
                continue
            m = re.match(r"^(\S+?):(\d+): (.*)$", line)
            if m and m.group(1) in names:
                book.err(names[m.group(1)], "XSD: " + redact(m.group(3)))
            elif line.endswith("fails to validate"):
                continue
            elif "Schemas parser warning" in line and "Skipping import" in line:
                # 同じ名前空間を 2 つの読み先から読んだという XSD の側の知らせで、部品の誤りではない
                continue
            elif line.strip():
                book.err("(xmllint)", redact(line))
    for f in names:
        os.remove(f)
    os.rmdir(tmp)
    return skipped


def validate(path, xsd_dir):
    book = Book(path)
    check_package(book)
    wbinfo = check_workbook(book)
    if wbinfo is None:
        book.err("_rels/.rels", "ブックの本体の部品が無い")
    else:
        check_cells(book, wbinfo)
    skipped = check_xsd(book, xsd_dir) if xsd_dir else []
    return book, skipped


def key_of(e):
    # 行の番号は、元と保存した後で変わるので、比べるときは外す
    return (e["part"], re.sub(r"^XSD: Element", "Element", e["message"]))


def main(argv):
    baseline = None
    xsd = True
    files = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--baseline":
            baseline = argv[i + 1]
            i += 2
            continue
        if a == "--no-xsd":
            xsd = False
        else:
            files.append(a)
        i += 1
    if not files:
        print(__doc__, file=sys.stderr)
        return 2
    xsd_dir = None
    if xsd:
        here = os.path.dirname(os.path.abspath(__file__))
        xsd_dir = subprocess.run(
            [os.path.join(here, "fetch-ecma-xsd.sh")], capture_output=True, text=True, check=True
        ).stdout.strip()
    known = set()
    if baseline:
        b, _ = validate(baseline, xsd_dir)
        known = {key_of(e) for e in b.errors}
    failed = False
    for f in files:
        book, skipped = validate(f, xsd_dir)
        errors = [e for e in book.errors if key_of(e) not in known]
        failed = failed or bool(errors)
        print(
            json.dumps(
                {
                    "file": f,
                    "errors": errors,
                    "known_errors": len(book.errors) - len(errors),
                    "warnings": book.warnings,
                    "xsd_skipped": skipped,
                },
                ensure_ascii=False,
            )
        )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
