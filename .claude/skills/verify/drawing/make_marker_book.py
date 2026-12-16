# covers: none
# marker の確かめ用のブック marker.xlsx を作る。値は作り物。make_graph_book.py の部品の関数を借りる。
# 使い方: python3 -I make_marker_book.py <make_graph_book.py> <出力のフォルダ>
import os, runpy, sys, tempfile, zipfile

src, out = sys.argv[1], sys.argv[2]
tmp = tempfile.mkdtemp()
sys.argv = [src, tmp]
g = runpy.run_path(src)
two, sp, pic, cxn = g['two'], g['sp'], g['pic'], g['cxn']

anchors = []
# 見出し: 画像 3 (200,200)-(250,250) のまわり
anchors += [
    two((200, 200, 50, 50), pic(3, '図 3', 'rIdImg1', (200, 200, 50, 50))),
    two((215, 215, 20, 20), sp(4, 's4', (215, 215, 20, 20), '①')),      # 中、0、marker
    two((255, 210, 15, 15), sp(5, 's5', (255, 210, 15, 15), '(2)')),    # 右 5、marker
    two((195, 252, 60, 8), sp(6, 's6', (195, 252, 60, 8), 'Web')),      # 下 2
    two((180, 215, 15, 15), sp(8, 's8', (180, 215, 15, 15), '3.')),     # 左 5、marker
    two((195, 262, 60, 8), sp(7, 's7', (195, 262, 60, 8), 'API')),      # 下 12
    two((195, 180, 60, 10), sp(9, 's9', (195, 180, 60, 10), 'Svc')),    # 上 10
    two((195, 270, 60, 8), sp(10, 's10', (195, 270, 60, 8), 'Far')),    # 下 20（4 つめの印の無い候補。切られる）
]
# 端の候補: 点 (600,200) のまわり
anchors += [
    two((590, 190, 20, 20), pic(40, '図 40', 'rIdImg1', (590, 190, 20, 20))),  # 中 0
    two((595, 195, 10, 10), sp(41, 's41', (595, 195, 10, 10), '❶')),          # 中 0、marker
    two((612, 195, 10, 10), sp(42, 's42', (612, 195, 10, 10), '(4)')),         # 12、marker
    two((600, 215, 20, 5), sp(43, 's43', (600, 215, 20, 5), 'N1')),            # 15
    two((600, 178, 10, 4), sp(44, 's44', (600, 178, 10, 4), 'N2')),            # 18
    two((577, 200, 2, 5), sp(46, 's46', (577, 200, 2, 5), 'N4')),              # 21
    two((600, 222, 10, 5), sp(45, 's45', (600, 222, 10, 5), 'N3')),            # 22
    two((600, 200, 100, 100), cxn(50, (600, 200, 100, 100))),                   # 結ばない
    two((600, 200, 100, 200), cxn(51, (600, 200, 100, 200), st=(41, 0))),       # marker に結ぶ
    two((600, 200, 100, 300), cxn(52, (600, 200, 100, 300), st=(43, 0))),       # N1 に結ぶ
]
# 形の表: 画像の中に文字の図形を 1 つずつ置く。画像は 80 pt 間隔（隣とは 30 pt 離れる）
FORMS = ['1', '12', '123', '１', '１２', '(3)', '（３）', '3)', '10.', '１０．', '(10).', '(1).', '①', '⑳', '㉑',
         '㊿', '❶', '❿', '➀', '➓', '①②', '(①)', '1①', 'A', 'DB', '1.2', '(3', '3(', '.3', ' 7 ', '0', '00',
         '-1', '1a', '⑴', '1).', ')1', '12.', '(12)', '(12).', '⓪', '⓫', '(3）', '１.', 'Ⅰ', '١']
for k, t in enumerate(FORMS):
    x, y = 50 + (k % 12) * 80, 700 + (k // 12) * 80
    anchors += [two((x, y, 50, 50), pic(100 + 2 * k, f'図 {100 + 2 * k}', 'rIdImg1', (x, y, 50, 50))),
                two((x + 10, y + 10, 20, 20), sp(101 + 2 * k, f's{101 + 2 * k}', (x + 10, y + 10, 20, 20), t))]

with zipfile.ZipFile(os.path.join(tmp, 'graph.xlsx')) as zin, \
        zipfile.ZipFile(os.path.join(out, 'marker.xlsx'), 'w', zipfile.ZIP_DEFLATED) as z:
    for info in zin.infolist():
        data = zin.read(info.filename)
        if info.filename == 'xl/drawings/drawing1.xml':
            data = (g['HEAD'] + g['WSDR'] + ''.join(anchors) + '</xdr:wsDr>').encode()
        z.writestr(info, data)
print('wrote', os.path.join(out, 'marker.xlsx'), len(FORMS), 'forms')
