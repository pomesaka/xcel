# covers: none
# 補助: xcel の CLI と HTTP を叩き、ブック全部のセルを読んで比べる。値は出さず、件数と番地だけを出す。
import json, os, re, subprocess, sys, urllib.request

W = os.environ.get("XCEL_VERIFY_DIR") or os.path.expanduser("~/.claude/tmp/xcel-cells-verify")
X = os.environ.get("XCEL_BIN", W + "/snap/_build/native/release/build/cmd/xcel/xcel.exe")
BOOK = os.environ.get("XCEL_BOOK", W + "/book.xlsx")
PORT = os.environ.get("XCEL_PORT") or open(W + "/port").read().strip()

def cli(*args, check=False):
    env = dict(os.environ, XCEL_PORT=PORT)
    p = subprocess.run([X, args[0], BOOK, *args[1:]], capture_output=True, text=True, env=env)
    out = p.stdout if p.stdout.strip() else p.stderr
    try:
        j = json.loads(out)
    except Exception:
        j = {"raw": out[:300]}
    return p.returncode, j

def http(path, body=None):
    tok = open(os.path.expanduser("~/.cache/xcel/token")).read().strip()
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(f"http://127.0.0.1:{PORT}{path}", data=data,
        headers={"x-xcel-token": tok, "host": f"127.0.0.1:{PORT}", "content-type": "application/json"},
        method="GET" if body is None else "POST")
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {"raw": raw[:300].decode(errors="replace")}

def sheets():
    return [s["name"] for s in http("/api/book")[1]["sheets"]]

def snapshot():
    """シートの名前 -> {番地: (type, value, formula)}、merged"""
    snap = {}
    for name in sheets():
        rc, j = cli("read", "--sheet", name)
        assert rc == 0, j
        snap[name] = {"cells": {c["ref"]: (c.get("type"), c.get("value"), c.get("formula")) for c in j["cells"]},
                      "merged": sorted(j.get("merged", [])), "source": j.get("source")}
    return snap

def col2n(s):
    n = 0
    for ch in s: n = n * 26 + ord(ch) - 64
    return n
def n2col(n):
    s = ""
    while n: n, r = divmod(n - 1, 26); s = chr(65 + r) + s
    return s
def parse(ref):
    m = re.fullmatch(r"([A-Z]+)(\d+)", ref); return col2n(m[1]), int(m[2])
def rng(r):
    a, b = (r.split(":") + [r])[:2]; (c1, r1), (c2, r2) = parse(a), parse(b); return c1, r1, c2, r2

def expected_move(cells, area, shift):
    """area の帯に shift を当てた後の番地 -> 値。消えたセルは落とす。式は比べない（値と型だけ）"""
    c1, r1, c2, r2 = area
    out = {}
    for ref, v in cells.items():
        c, r = parse(ref)
        if shift in ("down", "up") and c1 <= c <= c2:
            n = r2 - r1 + 1
            if shift == "down" and r >= r1: r += n
            elif shift == "up":
                if r1 <= r <= r2: continue
                if r > r2: r -= n
        elif shift in ("right", "left") and r1 <= r <= r2:
            n = c2 - c1 + 1
            if shift == "right" and c >= c1: c += n
            elif shift == "left":
                if c1 <= c <= c2: continue
                if c > c2: c -= n
        out[f"{n2col(c)}{r}"] = v
    return out

def in_band(ref, area, shift):
    c1, r1, c2, r2 = area; c, r = parse(ref)
    return (c1 <= c <= c2) if shift in ("down", "up") else (r1 <= r <= r2)

def compare(before_sheet, after_sheet, area, shift):
    """値の食い違いを帯の中と外に分けて数える。式の綴りの変わりは別に数える"""
    exp = expected_move(before_sheet, area, shift)
    res = {"band_ok": 0, "band_bad": [], "out_ok": 0, "out_bad": [], "formula_text_changed": 0}
    keys = set(exp) | set(after_sheet)
    for k in sorted(keys):
        e, a = exp.get(k), after_sheet.get(k)
        same = (e is not None and a is not None and e[0] == a[0] and e[1] == a[1])
        band = in_band(k, area, shift)
        if same:
            res["band_ok" if band else "out_ok"] += 1
            if e[2] != a[2]: res["formula_text_changed"] += 1
        else:
            why = "missing" if a is None else ("extra" if e is None else ("formula" if (e[2] or a[2]) else "value"))
            res["band_bad" if band else "out_bad"].append((k, why))
    return res

def same_snapshot(a, b):
    diffs = []
    for name in a:
        if a[name]["merged"] != b[name]["merged"]: diffs.append((name and "sheet", "merged"))
        for k in set(a[name]["cells"]) | set(b[name]["cells"]):
            if a[name]["cells"].get(k) != b[name]["cells"].get(k): diffs.append((sheets().index(name), k))
    return diffs
