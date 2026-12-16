# covers: none
# PNG の上下左右の端の 1 画素の列と行に、暗い画素（R,G,B がどれも 100 未満）がいくつあるかを出す。
# 使い方: python3 -I png_edge.py <png> [<png> …]
import sys, zlib, struct
def load(p):
    d = open(p, 'rb').read(); assert d[:8] == b'\x89PNG\r\n\x1a\n'
    i = 8; idat = b''; w = h = 0
    while i < len(d):
        n, t = struct.unpack('>I4s', d[i:i+8]); c = d[i+8:i+8+n]; i += 12 + n
        if t == b'IHDR': w, h, bd, ct = struct.unpack('>IIBB', c[:10]); assert bd == 8 and ct == 6
        elif t == b'IDAT': idat += c
    raw = zlib.decompress(idat); bpp = 4; stride = w * bpp; rows = []; prev = bytearray(stride); o = 0
    for y in range(h):
        f = raw[o]; o += 1; cur = bytearray(raw[o:o+stride]); o += stride
        for x in range(stride):
            a = cur[x-bpp] if x >= bpp else 0; b = prev[x]; c = prev[x-bpp] if x >= bpp else 0
            if f == 1: cur[x] = (cur[x] + a) & 255
            elif f == 2: cur[x] = (cur[x] + b) & 255
            elif f == 3: cur[x] = (cur[x] + (a + b) // 2) & 255
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                cur[x] = (cur[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(cur); prev = cur
    return w, h, rows
dark = lambda px: px[0] < 100 and px[1] < 100 and px[2] < 100 and px[3] > 0
for p in sys.argv[1:]:
    w, h, rows = load(p)
    px = lambda x, y: rows[y][x*4:x*4+4]
    top = sum(dark(px(x, 0)) for x in range(w)); bot = sum(dark(px(x, h-1)) for x in range(w))
    left = sum(dark(px(0, y)) for y in range(h)); right = sum(dark(px(w-1, y)) for y in range(h))
    bot2 = sum(dark(px(x, h-2)) for x in range(w)); right2 = sum(dark(px(w-2, y)) for y in range(h))
    print(p.split('/')[-1], 'w', w, 'h', h, 'dark top', top, 'bottom', bot, 'bottom-1', bot2, 'left', left, 'right', right, 'right-1', right2)
