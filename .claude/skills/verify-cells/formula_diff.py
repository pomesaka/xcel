# covers: cmd/xcel-serve/**, src/core/**, src/formula/**
# 1 つの操作で書き換わった式を、前後で並べて出す（式の綴りだけ。値は出さない）。最後に undo で戻す。
# 使い方: python3 -I formula_diff.py <シートの位置> <範囲> <shift> [件数]
import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xc import *
UNDO = {"down": "/api/rows/delete", "up": "/api/rows/insert", "right": "/api/cols/delete", "left": "/api/cols/insert"}
si, area, shift = int(sys.argv[1]), sys.argv[2], sys.argv[3]
lim = int(sys.argv[4]) if len(sys.argv) > 4 else 12
name = sheets()[si]
b = snapshot()[name]["cells"]
op = "insert" if shift in ("down", "right") else "delete"
st, j = http(f"/api/cells/{op}", {"sheet": name, "range": area, "shift": shift})
a = snapshot()[name]["cells"]
exp = expected_move({k: k for k in b}, rng(area), shift)  # 新しい番地 -> 元の番地
shown = 0
for new, old in sorted(exp.items(), key=lambda x: parse(x[0])[::-1]):
    fb, fa = b[old][2], (a.get(new) or (None, None, None))[2]
    if fb and fb != fa and shown < lim:
        print(f"{old}->{new}: {fb}  =>  {fa}"); shown += 1
print("status", st, "undo", http(UNDO[shift], j["undo"])[0])
