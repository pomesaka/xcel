# 使い方: python3 -I merge_parts.py <orig.xlsx> <saved.xlsx>  件数と真偽だけを出す（取引先の資料にも使える）
# シートごとに、<mergeCells> を除いた文字が元と同じか、<mergeCells> の位置が CT_Worksheet の順に合うかを見る
import sys, zipfile, re
ORDER = ["sheetPr","dimension","sheetViews","sheetFormatPr","cols","sheetData","sheetCalcPr","sheetProtection","protectedRanges","scenarios","autoFilter","sortState","dataConsolidate","customSheetViews","mergeCells","phoneticPr","conditionalFormatting","dataValidations","hyperlinks","printOptions","pageMargins","pageSetup","headerFooter","rowBreaks","colBreaks","customProperties","cellWatches","ignoredErrors","smartTags","drawing","legacyDrawing","legacyDrawingHF","drawingHF","picture","oleObjects","controls","webPublishItems","tableParts","extLst"]
zo, zs = zipfile.ZipFile(sys.argv[1]), zipfile.ZipFile(sys.argv[2])
no, ns = set(zo.namelist()), set(zs.namelist())
print('entries_same_set', no == ns, len(no))
sheets = sorted(n for n in no if n.startswith('xl/worksheets/') and n.endswith('.xml'))
other = [n for n in (no & ns) if n not in sheets and zo.read(n) != zs.read(n)]
print('non_sheet_parts_differ', len(other))
MC = re.compile(r'<(\w+:)?mergeCells\b[^>]*?(/>|>.*?</(\w+:)?mergeCells>)', re.S)
def top_children(x):
    body = re.search(r'<(\w+:)?worksheet\b[^>]*>(.*)</(\w+:)?worksheet>', x, re.S).group(2)
    names, depth = [], 0
    for m in re.finditer(r'<(/?)(?:\w+:)?(\w+)\b[^>]*?(/?)>', body):
        close, name, selfc = m.group(1), m.group(2), m.group(3)
        if close: depth -= 1; continue
        if depth == 0: names.append(name)
        if not selfc: depth += 1
    return names
for n in sheets:
    a, b = zo.read(n).decode(), zs.read(n).decode()
    if a == b:
        print(n.split('/')[-1], 'same_bytes True'); continue
    ka, kb = MC.sub('', a), MC.sub('', b)
    ch = top_children(b)
    idx = [ORDER.index(c) for c in ch if c in ORDER]
    ma, mb = MC.search(a), MC.search(b)
    cnt = lambda m: len(re.findall(r'<(?:\w+:)?mergeCell\b', m.group(0))) if m else 0
    attr = lambda m: re.search(r'count="(\d+)"', m.group(0)).group(1) if m and 'count=' in m.group(0) else None
    print(n.split('/')[-1], 'same_bytes False', 'same_except_mergeCells', ka == kb,
          'order_ok', idx == sorted(idx), 'unknown_children', len([c for c in ch if c not in ORDER]),
          'merges_orig', cnt(ma), 'merges_saved', cnt(mb), 'count_attr_matches', attr(mb) == str(cnt(mb)) if mb else None)
