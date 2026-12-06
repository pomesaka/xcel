# covers: cmd/xcel-serve/**, cmd/xcel/**, src/core/**, src/calc/**, src/xlsx/**, src/view/**
# 当てた状態を xcel save し、サーバーを起動し直して読んだ内容が保存前と同じかを見る。
# 前提: start.sh で元の複製を開いた直後。保存したブックを $XCEL_VERIFY_DIR/saved.xlsx に写す。
import json, os, sys, subprocess, shutil, time
D = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, D)
from xc import *

names = sheets()
OPS = [("http", 0, "J100:K101", "down"), ("http", 0, "K150:L152", "up"), ("cli", 0, "O300:P300", "right"),
       ("cli", 0, "H400:I401", "left"), ("http", 0, "V20:X22", "down"), ("cli", 3, "B5:C6", "down"),
       ("http", 0, "B200:F200", "down"), ("cli", 0, "C250:D250", "up")]
for kind, si, area, shift in OPS:
    op = "insert" if shift in ("down", "right") else "delete"
    if kind == "http":
        st, j = http(f"/api/cells/{op}", {"sheet": names[si], "range": area, "shift": shift})
    else:
        rc, j = cli(f"{op}-cells", "--sheet", names[si], area, "--shift", shift); st = 200 if rc == 0 else rc
    print(kind, si, area, shift, st, "circular", len(j.get("circular", [])))
    assert st == 200, j.get("error")

def rules():
    out = {}
    for n in names:
        _, v = cli("validations", "--sheet", n); _, c = cli("cf", "--rules", "--sheet", n)
        _, e = cli("cf", "--sheet", n, "--today", "2026-12-01")
        out[n] = {"v": v.get("rules"), "c": c.get("rules"), "eval": {k: e.get(k) for k in ("bands", "bars", "failures")}}
    return out

s1, r1 = snapshot(), rules()
rc, j = cli("save"); print("save", rc, {k: j.get(k) for k in ("version", "saved_version")})
shutil.copy(BOOK, os.path.join(W, "saved.xlsx"))
pid = int(open(os.path.join(W, "pid")).read()); os.kill(pid, 15); time.sleep(1)
print("restart", subprocess.run([os.path.join(D, "start.sh")], capture_output=True, text=True).stdout.strip())
s2, r2 = snapshot(), rules()
print("source after restart", {s2[n]["source"] for n in names})
d = same_snapshot(s1, s2)
print("cells_and_merged_same", d == [], d[:10], "cells", sum(len(s1[n]["cells"]) for n in names))
for n in names:
    print("sheet", names.index(n), "validations_same", r1[n]["v"] == r2[n]["v"], "cf_rules_same", r1[n]["c"] == r2[n]["c"], "cf_eval_same", r1[n]["eval"] == r2[n]["eval"])
