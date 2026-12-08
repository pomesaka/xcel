# covers: cmd/xcel-serve/*.mbt, src/xlsx/*.mbt, src/calc/*.mbt
# 使い方: XCEL_COMPARE_DIR=<置き場> XCEL_CAPABILITY_XLSX=<実際のブック> python3 -I cap.py <版> <ポート> <keep|undo>
# 実際のブックを <置き場>/cap-<版>/book-<mode>.xlsx に写して開き、set、行の挿入、移動を当てる。undo なら逆の順に
# 元に戻してから比べる。保存して、件数と状態コードだけを出す（セルの文字、シート名は出さない。取引先の資料のため）。
import json, os, subprocess, sys, time, urllib.request, shutil
D = os.environ.get("XCEL_COMPARE_DIR") or sys.exit("XCEL_COMPARE_DIR に置き場を渡す")
src = os.environ.get("XCEL_CAPABILITY_XLSX") or sys.exit("XCEL_CAPABILITY_XLSX に実際のブックのパスを渡す")
here = os.path.dirname(os.path.abspath(__file__))
v, port, mode = sys.argv[1], sys.argv[2], sys.argv[3]
W = f"{D}/cap-{v}"; book = f"{W}/book-{mode}.xlsx"
os.makedirs(W, exist_ok=True)
shutil.copy(src, book)
exe = f"{D}/{v}/_build/native/release/build/cmd/xcel/xcel.exe"
env = dict(os.environ, HOME=f"{D}/home-{v}", XCEL_PORT=port)
out = {"version": v, "mode": mode}
def cli(*a, server=True):
    e = env if server else {k: x for k, x in env.items() if k != "XCEL_PORT"}
    r = subprocess.run([exe, *a], env=e, capture_output=True, text=True)
    try: j = json.loads(r.stdout) if r.stdout.strip() else None
    except Exception: j = None
    return r.returncode, j, r.stderr
pid = subprocess.run([f"{here}/serve.sh", v, port, W, os.path.basename(book)], capture_output=True, text=True).stdout.strip()
assert pid.isdigit(), "start failed"
tok = open(f"{D}/home-{v}/.cache/xcel/token").read().strip()
def api(method, path, body=None):
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"x-xcel-token": tok, "content-type": "application/json", "x-xcel-client": "verify"})
    try:
        with urllib.request.urlopen(req) as r: return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, None
def snapshot(server):
    code, j, _ = cli("sheets", book, server=server)
    names = [s if isinstance(s, str) else s["name"] for s in (j["sheets"] if isinstance(j, dict) else j)]
    snap = {}
    for i, n in enumerate(names):
        c, r, _ = cli("read", book, "--sheet", n, server=server)
        snap[i] = {"cells": {x["ref"]: (x.get("value"), x.get("formula")) for x in r["cells"]}, "merged": sorted(r.get("merged", []))} if r else None
    return names, snap
try:
    log = open(f"{W}/serve-{port}.log").read().splitlines()
    out["open_line"] = [l for l in log if "open_ms" in l][:1]
    names, before = snapshot(True)
    s0 = names[0]
    out["sheets"] = len(names); out["cells_sheet0"] = len(before[0]["cells"]); out["formulas_total"] = sum(sum(1 for c in s["cells"].values() if c[1]) for s in before.values() if s)
    # set: 1 枚目のシートの、最初の数の定数のセル。無ければ書く先が無いので止める
    target = next((r for r, (val, f) in before[0]["cells"].items() if f is None and isinstance(val, (int, float))), None)
    if target is None:
        sys.exit("1 枚目のシートに数の定数のセルが無い")
    out["set_target"] = target
    c, sj, err = cli("set", book, "--sheet", s0, target, "123456")
    out["set"] = [c, len(sj.get("cells", [])) if sj else None, len(sj.get("written", [])) if sj else None]
    # 行の挿入: 1 枚目の 2 行目の上に 1 行
    c, ij, err = cli("insert-rows", book, "--sheet", s0, "2")
    out["insert"] = [c, (ij or {}).get("changed"), bool((ij or {}).get("undo"))] if c == 0 else [c, "refused", len(err)]
    # 移動: set したセル（挿入でずれた先）を、遠い ZZ5000 へ動かす（ZZ5000 に値が無いかは確かめていない）
    moved_from = None
    if c == 0:
        col = "".join(ch for ch in target if ch.isalpha()); row = int("".join(ch for ch in target if ch.isdigit()))
        moved_from = f"{col}{row + 1}"
    else:
        moved_from = target
    c2, mj, err = cli("move", book, "--sheet", s0, moved_from, "ZZ5000")
    out["move"] = [c2, (mj or {}).get("changed"), bool((mj or {}).get("undo"))] if c2 == 0 else [c2, "refused"]
    out["version_after_edits"] = api("GET", "/api/book")[1]["version"]
    if mode == "undo":
        res = []
        if c2 == 0: res.append(["move", api("POST", "/api/move", mj["undo"])[0]])
        if c == 0: res.append(["insert", api("POST", "/api/rows/delete", ij["undo"])[0]])
        w = sj["written"][0]; before_v = {k: w["before"][k] for k in ("value", "formula", "error") if k in w["before"]}
        cell = {"at": w["at"], **before_v, "expect": w["after"]}
        if "style_before" in w and "style_after" in w: cell.update(style=w["style_before"], style_expect=w["style_after"])
        if "before_kind" in w: cell["kind"] = w["before_kind"]
        res.append(["set", api("POST", "/api/set", {"sheet": sj["sheet"], "cells": [cell], "undoes": sj["version"]})[0]])
        out["undo_status"] = res
        _, undone = snapshot(True)
        diff = 0
        for i in before:
            a, b = before[i], undone[i]
            if a is None or b is None: diff += 1; continue
            keys = set(a["cells"]) | set(b["cells"])
            diff += sum(1 for k in keys if a["cells"].get(k) != b["cells"].get(k)) + (a["merged"] != b["merged"])
        out["undo_diff_cells"] = diff
    c, svj, _ = cli("save", book)
    out["save"] = [c, (svj or {}).get("full_calc_on_load")]
finally:
    subprocess.run(["kill", pid])
    for _ in range(50):
        if subprocess.run(["lsof", "-t", "-nP", f"-iTCP:{port}", "-sTCP:LISTEN"], capture_output=True).returncode: break
        time.sleep(0.1)
    subprocess.run([f"{here}/mask_log.sh", f"{W}/serve-{port}.log"])
# 開き直して読み、保存の前と比べる（keep は編集の後、undo は元）
if mode == "undo":
    _, reread = snapshot(False)
    diff = sum(sum(1 for k in set(before[i]["cells"]) | set(reread[i]["cells"]) if before[i]["cells"].get(k) != reread[i]["cells"].get(k)) for i in before if before[i] and reread[i])
    out["saved_vs_orig_diff_cells"] = diff
print(json.dumps(out, ensure_ascii=False))
