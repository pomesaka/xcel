# covers: cmd/xcel-serve/**, cmd/xcel/**, src/core/**, src/calc/**, src/formula/**, src/view/**
# セルの挿入と削除を HTTP と CLI から当て、帯の中と外を前後で比べ、undo で元に戻るかを見る。
# 使い方: python3 -I cells_flow.py   （start.sh で起動しておく。作業のフォルダは XCEL_VERIFY_DIR）
import json, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xc import *

UNDO = {"down": "/api/rows/delete", "up": "/api/rows/insert", "right": "/api/cols/delete", "left": "/api/cols/insert"}
names = sheets()

# (入口, シートの位置, 範囲, shift)
CASES = [
    ("http", 0, "J100:K101", "down"),   # 値の列
    ("http", 0, "B200:F200", "down"),   # 式の列（階層の番号）
    ("http", 0, "K150:L152", "up"),
    ("http", 0, "O300:P300", "right"),  # 右に式(Q)と値(U, CE)
    ("http", 0, "H400:I401", "left"),
    ("cli", 0, "M120:N121", "down"),
    ("cli", 0, "C250:D250", "up"),      # 式の列から消す
    ("cli", 0, "J310:J311", "right"),
    ("cli", 0, "K450:M450", "left"),
    ("cli", 3, "B5:C6", "down"),
    ("cli", 3, "C3:D3", "left"),
    # 断るはずのもの
    ("http", 0, "C3:C3", "down"),       # 結合 B3:E4 の一部が帯に入る
    ("cli", 0, "C10:C10", "up"),        # 帯 C 列が結合 B3:E4 を一部だけ含むが、ずれる所(10行目から下)には掛からない -> 通るはず
    ("http", 1, "B5:B5", "up"),         # オートフィルター A3:N15
    ("cli", 2, "C10:D10", "down"),      # オートフィルター B2:J53
    ("http", 2, "K60:K60", "right"),    # オートフィルターの外（右）は通るはず
]

def run(kind, si, area, shift):
    name = names[si]
    op = "insert" if shift in ("down", "right") else "delete"
    if kind == "http":
        st, j = http(f"/api/cells/{op}", {"sheet": name, "range": area, "shift": shift})
    else:
        rc, j = cli(f"{op}-cells", "--sheet", name, area, "--shift", shift)
        st = 200 if rc == 0 else f"exit{rc}"
    return st, j

results = []
for kind, si, area, shift in CASES:
    name = names[si]
    before = snapshot()
    v0 = http("/api/book")[1]["version"]
    st, j = run(kind, si, area, shift)
    r = {"case": f"{kind} sheet{si} {area} {shift}", "status": st}
    if st != 200:
        r["error"] = (j.get("error") if isinstance(j, dict) else None)
        after = snapshot()
        r["unchanged"] = same_snapshot(before, after) == []
        r["version_same"] = http("/api/book")[1]["version"] == v0
        results.append(r); print(json.dumps(r, ensure_ascii=False)); continue
    r["edit"] = j.get("edit"); r["changed"] = j.get("changed"); r["circular"] = len(j.get("circular", []))
    after = snapshot()
    cmp = compare(before[name]["cells"], after[name]["cells"], rng(area), shift)
    r.update(band_ok=cmp["band_ok"], band_bad=cmp["band_bad"][:10], n_band_bad=len(cmp["band_bad"]),
             out_ok=cmp["out_ok"], out_bad=cmp["out_bad"][:10], n_out_bad=len(cmp["out_bad"]),
             formula_text_changed=cmp["formula_text_changed"])
    other = [(n, k) for n in names if n != name
             for k in set(before[n]["cells"]) | set(after[n]["cells"])
             if (before[n]["cells"].get(k) or (None, None))[:2] != (after[n]["cells"].get(k) or (None, None))[:2]]
    r["other_sheets_value_diffs"] = len(other)
    r["merged_after"] = after[name]["merged"] if after[name]["merged"] != before[name]["merged"] else "same"
    u = j.get("undo")
    if u is None:
        r["undo"] = "null:" + str(j.get("undo_blocked"))
    else:
        ust, uj = http(UNDO[shift], u)
        r["undo_status"] = ust
        back = snapshot()
        d = same_snapshot(before, back)
        r["undo_restored"] = d == []; r["undo_diffs"] = d[:10]
        ust2, _ = http(UNDO[shift], u)
        r["undo_again_status"] = ust2
    results.append(r); print(json.dumps(r, ensure_ascii=False))
json.dump(results, open(os.path.join(W, "cells_flow.out.json"), "w"), ensure_ascii=False, indent=1)
