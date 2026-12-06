# covers: cmd/xcel-serve/**, cmd/xcel/**, src/core/**, src/calc/**
# セルの挿入と削除を、間違えやすい形で叩く。値は出さず、状態コードと理由の有無だけを出す。
import json, os, sys, threading, urllib.request, concurrent.futures
D = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, D)
from xc import *
names = sheets(); s0 = names[0]
def ver(): return http("/api/book")[1]["version"]
def layout():
    j = http("/api/sheet?" + urllib.parse.urlencode({"name": s0}))[1]
    return {k: j.get(k) for k in ("row_heights", "col_widths", "hidden_rows", "hidden_cols", "freeze", "merges")}
import urllib.parse
def show(label, st, j=None):
    print(json.dumps({"case": label, "status": st, "has_error": bool(isinstance(j, dict) and j.get("error"))}, ensure_ascii=False))

# SSE を裏で読む
events = []
def sse():
    tok = open(os.path.expanduser("~/.cache/xcel/token")).read().strip()
    req = urllib.request.Request(f"http://127.0.0.1:{PORT}/api/events?k={tok}", headers={"x-xcel-token": tok, "host": f"127.0.0.1:{PORT}"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            ev = None
            for line in r:
                line = line.decode().rstrip("\n")
                if line.startswith("event:"): ev = line[6:].strip()
                elif line.startswith("data:") and ev == "rows":
                    events.append(json.loads(line[5:]).get("edit"))
    except Exception as e:
        events.append({"sse_error": str(e)[:80]})
threading.Thread(target=sse, daemon=True).start()
import time; time.sleep(0.5)

v = ver(); before = snapshot(); lay = layout()
for label, path, body in [
    ("insert の口に up", "/api/cells/insert", {"sheet": s0, "range": "J100", "shift": "up"}),
    ("delete の口に down", "/api/cells/delete", {"sheet": s0, "range": "J100", "shift": "down"}),
    ("range が空", "/api/cells/insert", {"sheet": s0, "range": "", "shift": "down"}),
    ("range が読めない", "/api/cells/insert", {"sheet": s0, "range": "J0:K", "shift": "down"}),
    ("shift が無い", "/api/cells/insert", {"sheet": s0, "range": "J100"}),
    ("無いシート", "/api/cells/insert", {"sheet": "no-such-sheet", "range": "J100", "shift": "down"}),
    ("列全体を下へ（端の外へ押し出す）", "/api/cells/insert", {"sheet": s0, "range": "J1:J1048576", "shift": "down"}),
    ("列全体の綴り J:J", "/api/cells/insert", {"sheet": s0, "range": "J:J", "shift": "down"}),
    ("今の版より新しい base", "/api/cells/insert", {"sheet": s0, "range": "J100", "shift": "down", "base": 10**6}),
]:
    st, j = http(path, body); show(label, st, j)
print("unchanged_after_bad_requests", same_snapshot(before, snapshot()) == [], "version_same", ver() == v)

rc, j = cli("insert-cells", "--sheet", s0, "J100", "--shift", "up"); show("CLI insert-cells --shift up", rc, j)
rc, j = cli("delete-cells", "--sheet", s0, "J100"); show("CLI delete-cells に --shift 無し", rc, j)
rc, j = cli("insert-cells", "--sheet", s0, "J100", "--shift", "down", "extra"); show("CLI 余った引数", rc, j)

# 端の外への押し出しは break_flow2.py

# 行の高さ、列の幅、固定、隠れは動かない
v2 = ver(); b2 = snapshot(); lay2 = layout()
st, j = http("/api/cells/insert", {"sheet": s0, "range": "B10:L12", "shift": "down"}); show("B10:L12 down（固定の列を含む帯）", st, j)
print("layout_same", layout() == lay2)
# 書き込みだけを挟んでから undo は通る
http("/api/set", {"sheet": s0, "at": "XA1", "input": "5"})
st2, _ = http("/api/rows/delete", j["undo"]); print("set を挟んだ undo", st2)
http("/api/set", {"sheet": s0, "at": "XA1", "input": ""})
print("restored_after_set_between", same_snapshot(b2, snapshot()) == [])
# 番地のずれる編集を挟んだ undo は 409
st, j = http("/api/cells/delete", {"sheet": s0, "range": "K150:L150", "shift": "up"})
st3, j3 = http("/api/cells/insert", {"sheet": s0, "range": "M160", "shift": "down"})
st4, _ = http("/api/rows/insert", j["undo"]); print("ずれる編集を挟んだ undo", st, st3, st4)
st5, _ = http("/api/rows/delete", j3["undo"]); st6, _ = http("/api/rows/insert", j["undo"]); print("新しい順に戻すと通る", st5, st6)
print("restored_after_two_undos", same_snapshot(b2, snapshot()) == [])

# 同時に 2 つ
b3 = snapshot()
with concurrent.futures.ThreadPoolExecutor(2) as ex:
    fs = [ex.submit(http, "/api/cells/insert", {"sheet": s0, "range": r, "shift": "down"}) for r in ("J120:J121", "K130")]
    rs = [f.result() for f in fs]
print("同時", [r[0] for r in rs], "versions", sorted(r[1].get("version") for r in rs))
# 新しい版のほうから戻す
for st, j in sorted(rs, key=lambda r: -r[1]["version"]):
    print("undo", http("/api/rows/delete", j["undo"])[0])
print("restored_after_concurrent", same_snapshot(b3, snapshot()) == [])
time.sleep(0.5)
print("sse_rows_events", len(events), [e.get("across") if isinstance(e, dict) and "across" in e else e for e in events][:3])
