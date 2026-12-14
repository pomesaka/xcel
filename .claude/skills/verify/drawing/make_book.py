# covers: none
# `xcel drawing` と `xcel sheets` の drawing を確かめるブック drawing.xlsx と、図の部品を壊した broken.xlsx を作る。値は作り物。
# 使い方: python3 -I make_book.py <出力のフォルダ>（prepare.sh が呼ぶ）
# シート Draw: 図形、つなぎ線、グループの入れ子、回したグループ、mc:AlternateContent、画像、画像の塗り、グラフ。
# シート Empty: 図の部品なし。シート Pics: 画像 1 つ（Draw と同じ image1.png）。シート Blank: 図の無い空の部品。
# 使わない画像 xl/media/image3.png。noalt.xlsx は mc:AlternateContent を抜いた同じブック（行と列の編集を当てられる）。期待値は expected.json に書く（座標は手で計算した値）。
import json, os, sys, zipfile

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
SML = 'application/vnd.openxmlformats-officedocument.spreadsheetml'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
PR = 'http://schemas.openxmlformats.org/package/2006/relationships'
DML = 'application/vnd.openxmlformats-officedocument.drawing+xml'
XDR = 'http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing'
A = 'http://schemas.openxmlformats.org/drawingml/2006/main'
C = 'http://schemas.openxmlformats.org/drawingml/2006/chart'
MC = 'http://schemas.openxmlformats.org/markup-compatibility/2006'
A14 = 'http://schemas.microsoft.com/office/drawing/2010/main'
HEAD = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
# 1x1 の PNG（中身は確かめない。書き出したバイト列を元と cmp する）
PNG = bytes.fromhex('89504e470d0a1a0a0000000d4948445200000001000000010806000000'
                    '1f15c4890000000d49444154789c6360000002000154a24f5d0000000049454e44ae426082')
PNG2 = PNG + b'2'
PNG3 = PNG + b'3'

CT = (HEAD + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>'
      f'<Override PartName="/xl/workbook.xml" ContentType="{SML}.sheet.main+xml"/>'
      + ''.join(f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="{SML}.worksheet+xml"/>' for i in range(1, 5))
      + ''.join(f'<Override PartName="/xl/drawings/drawing{i}.xml" ContentType="{DML}"/>' for i in range(1, 4))
      + '<Override PartName="/xl/charts/chart1.xml" ContentType="application/vnd.openxmlformats-officedocument.drawingml.chart+xml"/>'
      '<Override PartName="/xl/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>'
      '</Types>')
RELS = HEAD + f'<Relationships xmlns="{PR}"><Relationship Id="rId1" Type="{R}/officeDocument" Target="xl/workbook.xml"/></Relationships>'
NAMES = ['Draw', 'Empty', 'Pics', 'Blank']
WB = (HEAD + f'<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="{R}"><sheets>'
      + ''.join(f'<sheet name="{n}" sheetId="{i + 1}" r:id="rId{i + 1}"/>' for i, n in enumerate(NAMES))
      + '</sheets><calcPr calcId="191029"/></workbook>')
WBRELS = (HEAD + f'<Relationships xmlns="{PR}">'
          + ''.join(f'<Relationship Id="rId{i}" Type="{R}/worksheet" Target="worksheets/sheet{i}.xml"/>' for i in range(1, 5))
          + f'<Relationship Id="rId9" Type="{R}/theme" Target="theme/theme1.xml"/></Relationships>')
SCHEME = [('dk1', '000000'), ('lt1', 'FFFFFF'), ('dk2', '44546A'), ('lt2', 'E7E6E6'), ('accent1', '112233'),
          ('accent2', 'ED7D31'), ('accent3', 'A5A5A5'), ('accent4', 'FFC000'), ('accent5', '5B9BD5'),
          ('accent6', '70AD47'), ('hlink', '0563C1'), ('folHlink', '954F72')]
THEME = (HEAD + f'<a:theme xmlns:a="{A}" name="T"><a:themeElements><a:clrScheme name="T">'
         + ''.join(f'<a:{n}><a:srgbClr val="{v}"/></a:{n}>' for n, v in SCHEME)
         + '</a:clrScheme><a:fontScheme name="T"><a:majorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>'
         '<a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme>'
         '<a:fmtScheme name="T"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst>'
         '<a:lnStyleLst><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst>'
         '<a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>'
         '<a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme>'
         '</a:themeElements></a:theme>')


def sheet(drawing):
    rows = '<row r="1"><c r="A1"><v>1</v></c></row><row r="10"><c r="A10"><v>10</v></c></row>'
    tail = '<drawing r:id="rId1"/>' if drawing else ''
    return (HEAD + f'<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="{R}">'
            f'<sheetData>{rows}</sheetData><pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>{tail}</worksheet>')


def sheet_rels(n):
    return HEAD + f'<Relationships xmlns="{PR}"><Relationship Id="rId1" Type="{R}/drawing" Target="../drawings/drawing{n}.xml"/></Relationships>'


def mark(tag, col, row):
    return f'<xdr:{tag}><xdr:col>{col}</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>{row}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:{tag}>'


def two(f, t, body, edit=''):
    e = f' editAs="{edit}"' if edit else ''
    return f'<xdr:twoCellAnchor{e}>' + mark('from', *f) + mark('to', *t) + body + '<xdr:clientData/></xdr:twoCellAnchor>'


def xfrm(x, y, w, h, extra='', tag='a'):
    return f'<{tag}:xfrm{extra}><a:off x="{x}" y="{y}"/><a:ext cx="{w}" cy="{h}"/></{tag}:xfrm>'


def sp(i, name, geom, x, y, w, h, fill='', style='', text='', descr=''):
    d = f' descr="{descr}"' if descr else ''
    tx = f'<xdr:txBody><a:bodyPr/><a:lstStyle/>{text}</xdr:txBody>' if text else ''
    return (f'<xdr:sp macro="" textlink=""><xdr:nvSpPr><xdr:cNvPr id="{i}" name="{name}"{d}/><xdr:cNvSpPr/></xdr:nvSpPr>'
            f'<xdr:spPr>{xfrm(x, y, w, h)}<a:prstGeom prst="{geom}"><a:avLst/></a:prstGeom>{fill}</xdr:spPr>{style}{tx}</xdr:sp>')


def cxn(i, name, x, y, w, h, st=None, en=None, extra='', ln='', geom='straightConnector1'):
    glue = (f'<a:stCxn id="{st[0]}" idx="{st[1]}"/>' if st else '') + (f'<a:endCxn id="{en[0]}" idx="{en[1]}"/>' if en else '')
    return (f'<xdr:cxnSp macro=""><xdr:nvCxnSpPr><xdr:cNvPr id="{i}" name="{name}"/><xdr:cNvCxnSpPr>{glue}</xdr:cNvCxnSpPr></xdr:nvCxnSpPr>'
            f'<xdr:spPr>{xfrm(x, y, w, h, extra)}<a:prstGeom prst="{geom}"><a:avLst/></a:prstGeom>{ln}</xdr:spPr></xdr:cxnSp>')


def grp(i, name, x, y, w, h, cx, cy, cw, ch, kids, extra=''):
    return (f'<xdr:grpSp><xdr:nvGrpSpPr><xdr:cNvPr id="{i}" name="{name}"/><xdr:cNvGrpSpPr/></xdr:nvGrpSpPr>'
            f'<xdr:grpSpPr><a:xfrm{extra}><a:off x="{x}" y="{y}"/><a:ext cx="{w}" cy="{h}"/>'
            f'<a:chOff x="{cx}" y="{cy}"/><a:chExt cx="{cw}" cy="{ch}"/></a:xfrm></xdr:grpSpPr>{kids}</xdr:grpSp>')


def pic(i, name, rid, x, y, w, h, descr=''):
    return (f'<xdr:pic><xdr:nvPicPr><xdr:cNvPr id="{i}" name="{name}" descr="{descr}"/><xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr></xdr:nvPicPr>'
            f'<xdr:blipFill><a:blip r:embed="{rid}"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
            f'<xdr:spPr>{xfrm(x, y, w, h)}<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic>')


STYLE1 = ('<xdr:style><a:lnRef idx="2"><a:schemeClr val="accent1"><a:shade val="50000"/></a:schemeClr></a:lnRef>'
          '<a:fillRef idx="1"><a:schemeClr val="accent1"/></a:fillRef><a:effectRef idx="0"><a:schemeClr val="accent1"/></a:effectRef>'
          '<a:fontRef idx="minor"><a:schemeClr val="lt1"/></a:fontRef></xdr:style>')
STYLE3 = ('<xdr:style><a:lnRef idx="0"><a:schemeClr val="accent1"/></a:lnRef><a:fillRef idx="3"><a:schemeClr val="accent2"/></a:fillRef>'
          '<a:effectRef idx="0"><a:schemeClr val="accent1"/></a:effectRef><a:fontRef idx="minor"><a:schemeClr val="lt1"/></a:fontRef></xdr:style>')
TEXT = '<a:p><a:r><a:t>Hel</a:t></a:r><a:r><a:t>lo</a:t></a:r><a:br/><a:r><a:t>X</a:t></a:r></a:p><a:p><a:r><a:t>World</a:t></a:r></a:p>'
WSDR = f'<xdr:wsDr xmlns:xdr="{XDR}" xmlns:a="{A}" xmlns:r="{R}" xmlns:c="{C}" xmlns:mc="{MC}" xmlns:a14="{A14}">'

anchors = [
    # 1. 四角と文字、テーマの塗り（fillRef 1 accent1 = 112233）、線は明るさを変えたテーマの色
    two((1, 1), (3, 5), sp(2, 'Box A', 'rect', 100000, 200000, 300000, 150000, style=STYLE1, text=TEXT, descr='alt A')),
    # 2. 1 つのセルのアンカー、spPr の単色と線なし
    '<xdr:oneCellAnchor>' + mark('from', 5, 1) + '<xdr:ext cx="200000" cy="200000"/>'
    + sp(3, 'Box B', 'roundRect', 1000000, 200000, 200000, 200000,
         fill='<a:solidFill><a:srgbClr val="FF0000"/></a:solidFill><a:ln><a:noFill/></a:ln>')
    + '<xdr:clientData/></xdr:oneCellAnchor>',
    # 3. 2 と 3 を結んだ矢印のつなぎ線
    two((3, 2), (5, 2), cxn(4, 'Conn 1', 400000, 275000, 600000, 25000, st=(2, 3), en=(3, 1),
                            ln='<a:ln w="9525"><a:solidFill><a:srgbClr val="00FF00"/></a:solidFill><a:tailEnd type="triangle"/></a:ln>')),
    # 4. 結んでいない、上下に反転した線（両端に矢じり）。absoluteAnchor
    '<xdr:absoluteAnchor><xdr:pos x="100000" y="500000"/><xdr:ext cx="200000" cy="100000"/>'
    + cxn(5, 'Line free', 100000, 500000, 200000, 100000, extra=' flipV="1"', geom='line',
          ln='<a:ln><a:headEnd type="arrow"/><a:tailEnd type="oval"/></a:ln>')
    + '<xdr:clientData/></xdr:absoluteAnchor>',
    # 5. 90 度回したつなぎ線、editAs="oneCell"、headEnd が none
    two((7, 7), (8, 9), cxn(6, 'Rot line', 1000000, 1000000, 400000, 0, extra=' rot="5400000"',
                            ln='<a:ln><a:headEnd type="none"/></a:ln>'), edit='oneCell'),
    # 6. グループの入れ子（外 0.5 倍、内 10000 倍）と、グループの中のつなぎ線
    two((10, 3), (14, 8), grp(7, 'Group outer', 2000000, 1000000, 1000000, 500000, 0, 0, 2000000, 1000000,
                              sp(8, 'Inner shape', 'rect', 200000, 400000, 400000, 200000)
                              + grp(9, 'Group inner', 1000000, 0, 1000000, 1000000, 100, 100, 100, 100,
                                    sp(10, 'Deep shape', 'ellipse', 150, 150, 10, 20))
                              + cxn(11, 'Group conn', 600000, 500000, 400000, 0, st=(8, 0)))),
    # 7. 回したグループ（子の位置は決めない）
    two((15, 3), (17, 8), grp(12, 'Rotated group', 4000000, 1000000, 500000, 500000, 0, 0, 500000, 500000,
                              sp(13, 'Rot child', 'rect', 0, 0, 100000, 100000)
                              + cxn(14, 'Rot child conn', 0, 0, 100000, 100000), extra=' rot="5400000"')),
    # 8. mc:AlternateContent。Choice だけを読む
    f'<mc:AlternateContent><mc:Choice Requires="a14">'
    + two((0, 20), (2, 22), sp(15, 'Choice shape', 'ellipse', 0, 4000000, 100000, 100000))
    + '</mc:Choice><mc:Fallback>'
    + two((0, 20), (2, 22), sp(16, 'Fallback shape', 'rect', 0, 4000000, 100000, 100000))
    + '</mc:Fallback></mc:AlternateContent>',
    # 9. 画像
    two((18, 0), (20, 4), pic(17, 'Picture 1', 'rIdImg1', 3000000, 0, 500000, 500000, descr='logo')),
    # 10. 画像で塗った図形
    two((18, 5), (20, 8), sp(18, 'Pic fill', 'rect', 3000000, 600000, 500000, 500000,
                             fill='<a:blipFill><a:blip r:embed="rIdImg2"/><a:stretch><a:fillRect/></a:stretch></a:blipFill>')),
    # 11. グラフ
    two((0, 12), (6, 18), '<xdr:graphicFrame macro=""><xdr:nvGraphicFramePr><xdr:cNvPr id="19" name="Chart 1"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr>'
        + xfrm(0, 2000000, 1000000, 1000000, tag='xdr')
        + f'<a:graphic><a:graphicData uri="{C}"><c:chart r:id="rIdChart"/></a:graphicData></a:graphic></xdr:graphicFrame>'),
    # 12. テーマの塗りの型 3 番
    two((0, 24), (2, 26), sp(20, 'Fancy', 'rect', 0, 5000000, 100000, 100000, style=STYLE3)),
]
DRAWING1 = HEAD + WSDR + ''.join(anchors) + '</xdr:wsDr>'
DRAWING1_RELS = (HEAD + f'<Relationships xmlns="{PR}">'
                 f'<Relationship Id="rIdImg1" Type="{R}/image" Target="../media/image1.png"/>'
                 f'<Relationship Id="rIdImg2" Type="{R}/image" Target="../media/image2.png"/>'
                 f'<Relationship Id="rIdChart" Type="{R}/chart" Target="../charts/chart1.xml"/></Relationships>')
DRAWING2 = HEAD + WSDR + two((2, 2), (4, 6), pic(2, 'Pic again', 'rIdImg1', 500000, 500000, 300000, 300000)) + '</xdr:wsDr>'
DRAWING2_RELS = HEAD + f'<Relationships xmlns="{PR}"><Relationship Id="rIdImg1" Type="{R}/image" Target="../media/image1.png"/></Relationships>'
DRAWING3 = HEAD + WSDR + '</xdr:wsDr>'
CHART = (HEAD + f'<c:chartSpace xmlns:c="{C}" xmlns:a="{A}" xmlns:r="{R}"><c:chart><c:title><c:tx><c:rich><a:bodyPr/><a:lstStyle/>'
         '<a:p><a:r><a:t>Sales by Month</a:t></a:r></a:p></c:rich></c:tx><c:overlay val="0"/></c:title>'
         '<c:plotArea><c:layout/><c:barChart><c:barDir val="col"/><c:grouping val="clustered"/><c:axId val="1"/><c:axId val="2"/></c:barChart>'
         '<c:catAx><c:axId val="1"/><c:scaling><c:orientation val="minMax"/></c:scaling><c:delete val="0"/><c:axPos val="b"/><c:crossAx val="2"/></c:catAx>'
         '<c:valAx><c:axId val="2"/><c:scaling><c:orientation val="minMax"/></c:scaling><c:delete val="0"/><c:axPos val="l"/><c:crossAx val="1"/></c:valAx>'
         '</c:plotArea><c:plotVisOnly val="1"/></c:chart></c:chartSpace>')


def write(path, drawing1):
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', CT)
        z.writestr('_rels/.rels', RELS)
        z.writestr('xl/workbook.xml', WB)
        z.writestr('xl/_rels/workbook.xml.rels', WBRELS)
        z.writestr('xl/theme/theme1.xml', THEME)
        for i, d in enumerate([True, False, True, True], 1):
            z.writestr(f'xl/worksheets/sheet{i}.xml', sheet(d))
        z.writestr('xl/worksheets/_rels/sheet1.xml.rels', sheet_rels(1))
        z.writestr('xl/worksheets/_rels/sheet3.xml.rels', sheet_rels(2))
        z.writestr('xl/worksheets/_rels/sheet4.xml.rels', sheet_rels(3))
        z.writestr('xl/drawings/drawing1.xml', drawing1)
        z.writestr('xl/drawings/_rels/drawing1.xml.rels', DRAWING1_RELS)
        z.writestr('xl/drawings/drawing2.xml', DRAWING2)
        z.writestr('xl/drawings/_rels/drawing2.xml.rels', DRAWING2_RELS)
        z.writestr('xl/drawings/drawing3.xml', DRAWING3)
        z.writestr('xl/charts/chart1.xml', CHART)
        z.writestr('xl/media/image1.png', PNG)
        z.writestr('xl/media/image2.png', PNG2)
        z.writestr('xl/media/image3.png', PNG3)


write(os.path.join(out, 'drawing.xlsx'), DRAWING1)
# 行と列の編集は mc:AlternateContent の中の図を動かせないと断るので、それを抜いたブック（Draw の 8 番め、id 15 が無い）
write(os.path.join(out, 'noalt.xlsx'), HEAD + WSDR + ''.join(a for i, a in enumerate(anchors) if i != 7) + '</xdr:wsDr>')
# 図の部品の XML を途中で切る（閉じない要素）
write(os.path.join(out, 'broken.xlsx'), DRAWING1[: len(DRAWING1) // 2])
for n, b in [('image1.png', PNG), ('image2.png', PNG2), ('image3.png', PNG3)]:
    with open(os.path.join(out, 'orig-' + n), 'wb') as f:
        f.write(b)
print('wrote', out)
