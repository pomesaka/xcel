# covers: none
# `xcel drawing --as graph` を確かめる構成図らしいブック graph.xlsx を作る。値は作り物。
# 使い方: python3 -I make_graph_book.py <出力のフォルダ>（prepare.sh が呼ぶ）
# シート Net: 枠の四角「VPC」の中に、アイコンの画像（name は「図 43」の形、descr は空）とすぐ下の文字の図形（Web、DB。DB は
#   画像と同じグループの中）。結んでいない 3 本の線分の折れ線（継ぎ目の 1 つを 0.5 pt ずらし、最後の線分の tailEnd だけに矢じり）、
#   枠の辺の上で終わる線（headEnd の矢じり）、T 字の分かれ、結んだ（stCxn）線、文字の無い四角。
# シート Plain: 文字のある四角 1 つ。シート Empty: 図の部品なし。
# 座標は pt で書き、12700 倍して EMU にする。期待値は graph_flow.ts に手で計算して書いてある。
import os, sys, zipfile

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
P = 12700
SML = 'application/vnd.openxmlformats-officedocument.spreadsheetml'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
PR = 'http://schemas.openxmlformats.org/package/2006/relationships'
DML = 'application/vnd.openxmlformats-officedocument.drawing+xml'
XDR = 'http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing'
A = 'http://schemas.openxmlformats.org/drawingml/2006/main'
HEAD = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
PNG = bytes.fromhex('89504e470d0a1a0a0000000d4948445200000001000000010806000000'
                    '1f15c4890000000d49444154789c6360000002000154a24f5d0000000049454e44ae426082')
PNG2 = PNG + b'2'
NAMES = ['Net', 'Plain', 'Empty']

CT = (HEAD + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>'
      f'<Override PartName="/xl/workbook.xml" ContentType="{SML}.sheet.main+xml"/>'
      + ''.join(f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="{SML}.worksheet+xml"/>' for i in range(1, 4))
      + ''.join(f'<Override PartName="/xl/drawings/drawing{i}.xml" ContentType="{DML}"/>' for i in range(1, 3))
      + '</Types>')
RELS = HEAD + f'<Relationships xmlns="{PR}"><Relationship Id="rId1" Type="{R}/officeDocument" Target="xl/workbook.xml"/></Relationships>'
WB = (HEAD + f'<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="{R}"><sheets>'
      + ''.join(f'<sheet name="{n}" sheetId="{i + 1}" r:id="rId{i + 1}"/>' for i, n in enumerate(NAMES))
      + '</sheets><calcPr calcId="191029"/></workbook>')
WBRELS = (HEAD + f'<Relationships xmlns="{PR}">'
          + ''.join(f'<Relationship Id="rId{i}" Type="{R}/worksheet" Target="worksheets/sheet{i}.xml"/>' for i in range(1, 4))
          + '</Relationships>')


def sheet(drawing):
    rows = '<row r="1"><c r="A1"><v>1</v></c></row><row r="40"><c r="A40"><v>40</v></c></row>'
    tail = '<drawing r:id="rId1"/>' if drawing else ''
    return (HEAD + f'<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="{R}">'
            f'<sheetData>{rows}</sheetData><pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>{tail}</worksheet>')


def sheet_rels(n):
    return HEAD + f'<Relationships xmlns="{PR}"><Relationship Id="rId1" Type="{R}/drawing" Target="../drawings/drawing{n}.xml"/></Relationships>'


def e(v):
    return int(round(v * P))


def mark(tag, col, row):
    return f'<xdr:{tag}><xdr:col>{col}</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>{row}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:{tag}>'


def cells(x, y, w, h):
    # 列 48 pt、行 15 pt と見たおおよその番地。大きさ 0 にならないよう、to は from より 1 つ以上先
    c0, r0 = int(x // 48), int(y // 15)
    return (c0, r0), (max(int((x + w) // 48), c0 + 1), max(int((y + h) // 15), r0 + 1))


def two(box, body):
    f, t = cells(*box)
    return '<xdr:twoCellAnchor>' + mark('from', *f) + mark('to', *t) + body + '<xdr:clientData/></xdr:twoCellAnchor>'


def xfrm(x, y, w, h, extra='', tag='a'):
    return f'<{tag}:xfrm{extra}><a:off x="{e(x)}" y="{e(y)}"/><a:ext cx="{e(w)}" cy="{e(h)}"/></{tag}:xfrm>'


def sp(i, name, box, text=''):
    tx = f'<xdr:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>{text}</a:t></a:r></a:p></xdr:txBody>' if text else ''
    return (f'<xdr:sp macro="" textlink=""><xdr:nvSpPr><xdr:cNvPr id="{i}" name="{name}"/><xdr:cNvSpPr/></xdr:nvSpPr>'
            f'<xdr:spPr>{xfrm(*box)}<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr>{tx}</xdr:sp>')


def pic(i, name, rid, box):
    return (f'<xdr:pic><xdr:nvPicPr><xdr:cNvPr id="{i}" name="{name}" descr=""/><xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr></xdr:nvPicPr>'
            f'<xdr:blipFill><a:blip r:embed="{rid}"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
            f'<xdr:spPr>{xfrm(*box)}<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic>')


def cxn(i, box, flip='', st=None, head=False, tail=False):
    glue = f'<a:stCxn id="{st[0]}" idx="{st[1]}"/>' if st else ''
    ends = ('<a:headEnd type="triangle"/>' if head else '') + ('<a:tailEnd type="triangle"/>' if tail else '')
    return (f'<xdr:cxnSp macro=""><xdr:nvCxnSpPr><xdr:cNvPr id="{i}" name="直線矢印コネクタ {i}"/><xdr:cNvCxnSpPr>{glue}</xdr:cNvCxnSpPr></xdr:nvCxnSpPr>'
            f'<xdr:spPr>{xfrm(*box, extra=flip)}<a:prstGeom prst="straightConnector1"><a:avLst/></a:prstGeom>'
            f'<a:ln w="9525">{ends}</a:ln></xdr:spPr></xdr:cxnSp>')


def grp(i, name, box, kids):
    x, y, w, h = box
    return (f'<xdr:grpSp><xdr:nvGrpSpPr><xdr:cNvPr id="{i}" name="{name}"/><xdr:cNvGrpSpPr/></xdr:nvGrpSpPr>'
            f'<xdr:grpSpPr><a:xfrm><a:off x="{e(x)}" y="{e(y)}"/><a:ext cx="{e(w)}" cy="{e(h)}"/>'
            f'<a:chOff x="{e(x)}" y="{e(y)}"/><a:chExt cx="{e(w)}" cy="{e(h)}"/></a:xfrm></xdr:grpSpPr>{kids}</xdr:grpSp>')


WSDR = f'<xdr:wsDr xmlns:xdr="{XDR}" xmlns:a="{A}" xmlns:r="{R}">'
FRAME = (100, 100, 600, 300)
GROUP = (495, 200, 60, 75)
anchors = [
    two(FRAME, sp(2, '正方形/長方形 2', FRAME, 'VPC')),
    two((200, 200, 50, 50), pic(3, '図 43', 'rIdImg1', (200, 200, 50, 50))),
    two((195, 255, 60, 20), sp(4, 'テキスト ボックス 4', (195, 255, 60, 20), 'Web')),
    # 子の座標が親と同じになる、倍率 1 のグループ
    two(GROUP, grp(20, 'グループ化 20', GROUP,
                   pic(5, '図 44', 'rIdImg2', (500, 200, 50, 50)) + sp(6, 'テキスト ボックス 6', (495, 255, 60, 20), 'DB'))),
    two((500, 340, 40, 40), pic(7, '図 45', 'rIdImg1', (500, 340, 40, 40))),
    two((300, 320, 40, 40), pic(8, '図 46', 'rIdImg2', (300, 320, 40, 40))),
    two((560, 250, 30, 20), sp(9, '正方形/長方形 9', (560, 250, 30, 20))),
    # 折れ線 A→B: (250,225)→(300,225) / (300,225.5)→(300,180) / (300,180)→(525,200)（tailEnd の矢じり）
    two((250, 225, 50, 0), cxn(10, (250, 225, 50, 0))),
    two((300, 180, 0, 45.5), cxn(11, (300, 180, 0, 45.5), flip=' flipV="1"')),
    two((300, 180, 225, 20), cxn(12, (300, 180, 225, 20), tail=True)),
    # 枠の辺の上で終わる線: (520,380)（headEnd の矢じり、図 45 の下の辺）→(520,400)（枠の下の辺）
    two((520, 380, 0, 20), cxn(13, (520, 380, 0, 20), head=True)),
    # T 字: (340,340)→(420,340) が、(420,340)→(500,360) と (420,340)→(500,250) に分かれる
    two((340, 340, 80, 0), cxn(14, (340, 340, 80, 0))),
    two((420, 340, 80, 20), cxn(15, (420, 340, 80, 20))),
    two((420, 250, 80, 90), cxn(16, (420, 250, 80, 90), flip=' flipV="1"')),
    # 図 43 に結んだ線: (225,198)→(225,150)。始点は図 43 の上の辺から 2 pt 離れている
    two((225, 150, 0, 48), cxn(17, (225, 150, 0, 48), flip=' flipV="1"', st=(3, 0))),
]
DRAWING1 = HEAD + WSDR + ''.join(anchors) + '</xdr:wsDr>'
DRAWING1_RELS = (HEAD + f'<Relationships xmlns="{PR}">'
                 f'<Relationship Id="rIdImg1" Type="{R}/image" Target="../media/image1.png"/>'
                 f'<Relationship Id="rIdImg2" Type="{R}/image" Target="../media/image2.png"/></Relationships>')
DRAWING2 = HEAD + WSDR + two((50, 50, 100, 40), sp(2, 'Plain box', (50, 50, 100, 40), 'x')) + '</xdr:wsDr>'

with zipfile.ZipFile(os.path.join(out, 'graph.xlsx'), 'w', zipfile.ZIP_DEFLATED) as z:
    z.writestr('[Content_Types].xml', CT)
    z.writestr('_rels/.rels', RELS)
    z.writestr('xl/workbook.xml', WB)
    z.writestr('xl/_rels/workbook.xml.rels', WBRELS)
    for i, d in enumerate([True, True, False], 1):
        z.writestr(f'xl/worksheets/sheet{i}.xml', sheet(d))
    z.writestr('xl/worksheets/_rels/sheet1.xml.rels', sheet_rels(1))
    z.writestr('xl/worksheets/_rels/sheet2.xml.rels', sheet_rels(2))
    z.writestr('xl/drawings/drawing1.xml', DRAWING1)
    z.writestr('xl/drawings/_rels/drawing1.xml.rels', DRAWING1_RELS)
    z.writestr('xl/drawings/drawing2.xml', DRAWING2)
    z.writestr('xl/media/image1.png', PNG)
    z.writestr('xl/media/image2.png', PNG2)
print('wrote', out)
