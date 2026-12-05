# 補助: 元と保存後の xlsx の styles.xml を比べる。値は出さず、件数と真偽だけを出す。
# 使い方: python3 -I styles_check.py <元.xlsx> <保存後.xlsx>
# 確かめること
# - numFmts、fonts、fills、borders、cellStyleXfs、cellXfs、cellStyles、dxfs の各要素で、元の子要素の並びが保存後の先頭にそのまま残る
# - count 属性が子要素の数と合う
# - それらの要素の外（タグの間の部分）が元と同じ
# - styles.xml 以外の部品の一覧と、差分のある部品の名前の件数
import re, sys, zipfile

a_path, b_path = sys.argv[1], sys.argv[2]
za, zb = zipfile.ZipFile(a_path), zipfile.ZipFile(b_path)
a = za.read('xl/styles.xml').decode('utf-8')
b = zb.read('xl/styles.xml').decode('utf-8')

NAMES = ['numFmts', 'fonts', 'fills', 'borders', 'cellStyleXfs', 'cellXfs', 'cellStyles', 'dxfs']
CHILD = {'numFmts': 'numFmt', 'fonts': 'font', 'fills': 'fill', 'borders': 'border',
         'cellStyleXfs': 'xf', 'cellXfs': 'xf', 'cellStyles': 'cellStyle', 'dxfs': 'dxf'}


def block(s, name):
    m = re.search(r'<(?:\w+:)?%s\b([^>]*)>(.*?)</(?:\w+:)?%s>' % (name, name), s, re.S)
    if not m:
        m2 = re.search(r'<(?:\w+:)?%s\b[^>]*/>' % name, s)
        return (m2.span() if m2 else None), '', ''
    return m.span(), m.group(1), m.group(2)


def children(body, child):
    # 子要素を順に切り出す（入れ子の同名要素は無い前提）
    out = []
    pat = re.compile(r'<(?:\w+:)?%s\b[^>]*?(?:/>|>.*?</(?:\w+:)?%s>)' % (child, child), re.S)
    for m in pat.finditer(body):
        out.append(m.group(0))
    return out


ok_all = True
rest_a, rest_b = a, b
for n in NAMES:
    sa, attra, ba = block(a, n)
    sb, attrb, bb = block(b, n)
    if sa is None and sb is None:
        continue
    ca = children(ba, CHILD[n]) if sa else []
    cb = children(bb, CHILD[n]) if sb else []
    prefix = cb[:len(ca)] == ca
    m = re.search(r'count="(\d+)"', attrb)
    count_ok = (m is None) or int(m.group(1)) == len(cb)
    ok = prefix and count_ok
    ok_all &= ok
    print(f'{n}: orig={len(ca)} saved={len(cb)} added={len(cb) - len(ca)} orig_prefix_same={prefix} count_ok={count_ok}')
    if sa:
        rest_a = rest_a.replace(a[sa[0]:sa[1]], f'<{n}/>', 1)
    if sb:
        rest_b = rest_b.replace(b[sb[0]:sb[1]], f'<{n}/>', 1)

# numFmts が元に無く足されたときは、外の部分の比べに入れない
rest_a2 = rest_a.replace('<numFmts/>', '')
rest_b2 = rest_b.replace('<numFmts/>', '')
outside_same = rest_a2 == rest_b2
ok_all &= outside_same
print(f'outside_blocks_same={outside_same}')

na, nb = za.namelist(), zb.namelist()
print(f'entries_same_list={na == nb} entries={len(na)}')
diff = [n for n in na if n in nb and za.read(n) != zb.read(n)]
print(f'entries_differ={len(diff)} styles_differs={"xl/styles.xml" in diff} sheet_parts_differ={sum(1 for n in diff if n.startswith("xl/worksheets/"))}')
print('STYLES_OK' if ok_all else 'STYLES_NG')
