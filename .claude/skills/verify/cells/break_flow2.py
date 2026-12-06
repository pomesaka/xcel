# covers: cmd/xcel-serve/**, cmd/xcel/**, src/core/**
# 端の外への押し出しと、古い base を確かめる。
import json, os, sys
D = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, D)
from xc import *
s0 = sheets()[0]
def ver(): return http("/api/book")[1]["version"]
rc, _ = cli("set", "--sheet", s0, "XFD10", "1"); print("set XFD10", rc)
rc, _ = cli("set", "--sheet", s0, "J1048576", "1"); print("set J1048576", rc)
for label, path, body in [
    ("XFD に値のある行を右へ", "/api/cells/insert", {"sheet": s0, "range": "XA10", "shift": "right"}),
    ("最後の行に値のある列を下へ", "/api/cells/insert", {"sheet": s0, "range": "J600", "shift": "down"}),
]:
    v, b = ver(), snapshot(); st, j = http(path, body)
    print(label, st, "unchanged", same_snapshot(b, snapshot()) == [], "version_same", ver() == v)
cli("set", "--sheet", s0, "XFD10", ""); cli("set", "--sheet", s0, "J1048576", "")
v = ver()
st, j = http("/api/cells/insert", {"sheet": s0, "range": "K20", "shift": "down"}); print("ずらす", st)
b = snapshot()
st2, j2 = http("/api/cells/delete", {"sheet": s0, "range": "K30", "shift": "up", "base": v}); print("ずれる前の base で削除", st2, "unchanged", same_snapshot(b, snapshot()) == [])
print("undo", http("/api/rows/delete", j["undo"])[0])
st4, _ = http("/api/cells/delete", {"sheet": s0, "range": "K30", "shift": "up", "base": v}); print("戻した後の同じ base", st4)
