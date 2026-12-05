# 使い方: python3 -I size_check.py <orig.xlsx> <saved.xlsx> <行,行>  件数と真偽だけを出す（取引先の資料に使う）
import sys, zipfile, re
o, s, rows = sys.argv[1], sys.argv[2], [int(x) for x in sys.argv[3].split(',')]
zo, zs = zipfile.ZipFile(o), zipfile.ZipFile(s)
wb = zo.read('xl/workbook.xml').decode()
rels = zo.read('xl/_rels/workbook.xml.rels').decode()
rid = re.search(r'<sheet\b[^>]*?r:id="([^"]+)"', wb).group(1)
tgt = re.search(r'<Relationship\b[^>]*Id="%s"[^>]*>' % rid, rels).group(0)
tgt = re.search(r'Target="([^"]+)"', tgt).group(1).lstrip('/')
first = tgt if tgt.startswith('xl/') else 'xl/' + tgt
no, ns = set(zo.namelist()), set(zs.namelist())
print('entries_same_set', no == ns, len(no))
diff_other = [n for n in no & ns if n != first and zo.read(n) != zs.read(n)]
print('other_parts_differ', len(diff_other))
a, b = zo.read(first).decode(), zs.read(first).decode()
print('first_sheet_changed', a != b)
def strip(x):
    x = re.sub(r'<cols>.*?</cols>|<cols/>', '<COLS/>', x, flags=re.S)
    for r in rows:
        x = re.sub(r'<row r="%d"[^>]*?(/?)>' % r, r'<ROW%d\1>' % r, x)
    return x
print('first_sheet_same_except_cols_and_rows', strip(a) == strip(b))
ca, cb = re.search(r'<cols>.*?</cols>', a, re.S), re.search(r'<cols>.*?</cols>', b, re.S)
print('cols_orig_count', len(re.findall('<col ', ca.group(0))) if ca else 0, 'cols_saved_count', len(re.findall('<col ', cb.group(0))) if cb else 0)
for r in rows:
    ta = re.search(r'<row r="%d"[^>]*>' % r, a); tb = re.search(r'<row r="%d"[^>]*>' % r, b)
    attrs = lambda t: dict(re.findall(r'(\w[\w:]*)="([^"]*)"', t.group(0))) if t else {}
    da, db = attrs(ta), attrs(tb)
    print('row', r, 'exists_orig', bool(ta), 'changed_attrs', sorted(k for k in set(da) | set(db) if da.get(k) != db.get(k)), 'kept_others', all(db.get(k) == v for k, v in da.items() if k not in ('ht', 'customHeight')))
