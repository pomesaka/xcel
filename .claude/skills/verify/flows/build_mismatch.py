# covers: cmd/local/build.mbt, cmd/local/process.c, cmd/xcel/remote.mbt, cmd/xcel/shot.mbt, cmd/xcel-serve/main.mbt, cmd/xcel-serve/state.mbt, cmd/xcel-serve/edit.mbt, src/view/book_reply.mbt
# CLI（xcel）と、つないだ xcel-serve のビルドの印（GET /api/book の build）を比べる検査を、入口から確かめる。
#   1. 印を名乗らない前の版のサーバー（<前の木>）: 書き込みを送らずに断り、行もコメントも版も残る。
#      save、comments、changes、read、sheets は通り、標準エラーに {"warning"} が 1 行
#   2. 印の違う組: 新しい xcel を写したフォルダの隣に、中身の違う xcel-serve を置く。組の xcel-serve が無い、
#      フォルダ（読めない）のときも断る。起動の後に組の xcel-serve を入れ替えたときも断る
#   3. 同じビルドの組: 未解決のコメントの断り（今までの検査）が効き、warning は出ない。symlink の xcel も同じ
#   4. XCEL_PORT で指しても 1 と 2 が同じに効く
#   5. 断りと warning の文に、トークンも #k= も入らない
# 使い方: python3 -I build_mismatch.py <新しい木> <前の木> <作業フォルダ> <ポート>
#   どちらの木も release でビルドしたもの（_build/ を持つ）。<ポート> から 2 つを使う。<作業フォルダ> は消して作り直す。
#   HOME を <作業フォルダ>/home に分けるので、ほかのセッションのサーバーに聞かない。起動したものは全部止める。
#   画面の js は <新しい木> のものを使う。出力: PASS/FAIL の行と、最後に ALL PASS か <n> FAILED
import json, os, shutil, signal, subprocess, sys, time, urllib.request

new_tree, old_tree, work, base = sys.argv[1], sys.argv[2], os.path.abspath(sys.argv[3]), int(sys.argv[4])
REL = "_build/native/release/build"
NEW_SERVE = os.path.join(new_tree, REL, "cmd/xcel-serve/xcel-serve.exe")
NEW_CLI = os.path.join(new_tree, REL, "cmd/xcel/xcel.exe")
OLD_SERVE = os.path.join(old_tree, REL, "cmd/xcel-serve/xcel-serve.exe")
WEB = os.path.join(new_tree, "_build/js/release/build/web/web.js")
failed = 0
procs = []

shutil.rmtree(work, ignore_errors=True)
HOME = os.path.join(work, "home")
os.makedirs(HOME)
ENV = dict(os.environ, HOME=HOME, XCEL_WEB_JS=WEB)
ENV.pop("XCEL_PORT", None)


def check(name, ok, got=None):
    global failed
    if ok:
        print("PASS", name)
    else:
        failed += 1
        print("FAIL", name, "got=" + json.dumps(got, ensure_ascii=False)[:900])


def fnv64(path):
    h = 0xcbf29ce484222325
    with open(path, "rb") as f:
        for b in f.read():
            h = ((h ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return "%016x" % h


def token():
    return open(os.path.join(HOME, ".cache/xcel/token")).read().strip()


def http(port, method, path, body=None):
    req = urllib.request.Request("http://127.0.0.1:%d%s" % (port, path), method=method,
                                 data=None if body is None else json.dumps(body).encode(),
                                 headers={"x-xcel-token": token(), "content-type": "application/json"})
    try:
        r = urllib.request.urlopen(req, timeout=5)
        return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"null")


def serve(exe, port, path):
    p = subprocess.Popen([exe, path], cwd=os.path.dirname(path), env=dict(ENV, XCEL_PORT=str(port)),
                         stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    procs.append(p)
    end = time.time() + 10
    while time.time() < end:
        try:
            if http(port, "GET", "/api/book")[0] == 200:
                return p
        except Exception:
            pass
        time.sleep(0.2)
    raise SystemExit("xcel-serve が起動しない: " + (p.stderr.read() if p.poll() is not None else "timeout"))


class Run:
    def __init__(self, cli, args, port=None):
        env = dict(ENV) if port is None else dict(ENV, XCEL_PORT=str(port))
        t = time.time()
        r = subprocess.run([cli, *args], env=env, capture_output=True, text=True, timeout=60)
        self.ms = int((time.time() - t) * 1000)
        self.rc, self.out, self.err = r.returncode, r.stdout, r.stderr
        lines = [l for l in r.stderr.splitlines() if l.strip()]
        self.err_json = []
        for l in lines:
            try:
                self.err_json.append(json.loads(l))
            except Exception:
                self.err_json.append({"raw": l})
        try:
            self.json = json.loads(r.stdout) if r.stdout.strip() else None
        except Exception:
            self.json = None

    def show(self):
        return {"rc": self.rc, "out": self.out[:300], "err": self.err[:600]}

    def refused(self):
        # 送らずに断った: 1、標準出力は空、標準エラーは {"error"} の 1 行だけ
        return self.rc == 1 and self.out == "" and len(self.err_json) == 1 and "error" in self.err_json[0]

    def warned(self):
        return self.rc == 0 and self.json is not None and len(self.err_json) == 1 and set(self.err_json[0]) == {"warning"}

    def quiet(self):
        return self.rc == 0 and self.err.strip() == ""


all_text = []


def keep(r):
    all_text.append(r.err)
    return r


def book(name):
    path = os.path.join(work, name + ".xlsx")
    r = Run(NEW_CLI, ["new", path, "--sheet", "S"])
    assert r.rc == 0, r.show()
    return path


def fill(port, path):
    st, j = http(port, "POST", "/api/set", {"sheet": "S", "cells": [{"at": "A%d" % i, "value": "r%d" % i} for i in range(1, 7)]})
    assert st == 200, (st, j)
    st, j = http(port, "POST", "/api/comments", {"sheet": "S", "range": "A3", "text": "t"})
    assert st == 200, (st, j)
    return j["comment"]["id"]


def snapshot(port):
    _, b = http(port, "GET", "/api/book")
    _, c = http(port, "GET", "/api/comments")
    _, a3 = http(port, "GET", "/api/cell?name=S&at=A3")
    return {"version": b.get("version"), "comments": len(c.get("comments", [])), "A3": a3.get("input")}


def refuse_and_keep(label, cli, path, port, via_port):
    before = snapshot(port)
    p = port if via_port else None
    r = keep(Run(cli, ["delete-rows", path, "--sheet", "S", "3", "1"], p))
    check(label + ": delete-rows を送らずに断る", r.refused(), r.show())
    r2 = keep(Run(cli, ["delete-rows", path, "--sheet", "S", "--drop-comments", "3", "1"], p))
    check(label + ": delete-rows --drop-comments も断る", r2.refused(), r2.show())
    r3 = keep(Run(cli, ["set", path, "--sheet", "S", "B1", "x"], p))
    check(label + ": set も断る", r3.refused(), r3.show())
    r4 = keep(Run(cli, ["changes", path, "--clear"], p))
    check(label + ": changes --clear も断る", r4.refused(), r4.show())
    after = snapshot(port)
    check(label + ": 版、コメント、A3 が変わらない", before == after and after["A3"] == "r3" and after["comments"] == 1,
          {"before": before, "after": after})
    check(label + ": 断りの文が起動し直すブックのパスを持つ", path in r.err_json[0].get("error", ""), r.show())
    return r


def allowed(label, cli, path, port, via_port):
    p = port if via_port else None
    for args, key in [(["read", path, "--sheet", "S", "--range", "A1:A6"], "read"), (["sheets", path], "sheets"),
                      (["comments", path], "comments"), (["changes", path], "changes"), (["save", path], "save")]:
        r = keep(Run(cli, args, p))
        check("%s: %s は送り、warning を 1 行" % (label, key), r.warned(), r.show())
        if key == "read":
            check("%s: read はサーバーの値（source server、A3 が r3）" % label,
                  r.json and r.json.get("source") == "server" and "r3" in r.out, r.show())


try:
    tok = None
    # --- 1. 印を名乗らない前の版のサーバー ---
    b1 = book("b1")
    s1 = serve(OLD_SERVE, base, b1)
    tok = token()
    fill(base, b1)
    _, bk = http(base, "GET", "/api/book")
    check("前の版の /api/book に build が無い", "build" not in bk, bk)
    for via in (False, True):
        lab = "前の版（%s）" % ("XCEL_PORT" if via else "記録から")
        refuse_and_keep(lab, NEW_CLI, b1, base, via)
        allowed(lab, NEW_CLI, b1, base, via)

    # --- 2. 印の違う組 ---
    b2 = book("b2")
    s2 = serve(NEW_SERVE, base + 1, b2)
    fill(base + 1, b2)
    _, bk = http(base + 1, "GET", "/api/book")
    check("新しい版の /api/book の build が実行ファイルの中身の FNV-1a 64", bk.get("build") == fnv64(NEW_SERVE),
          {"build": bk.get("build"), "file": fnv64(NEW_SERVE)})
    odd = os.path.join(work, "odd")
    os.makedirs(odd)
    shutil.copy2(NEW_CLI, os.path.join(odd, "xcel"))
    shutil.copy2(OLD_SERVE, os.path.join(odd, "xcel-serve"))
    ODD = os.path.join(odd, "xcel")
    for via in (False, True):
        lab = "違う組（%s）" % ("XCEL_PORT" if via else "記録から")
        r = refuse_and_keep(lab, ODD, b2, base + 1, via)
        e = r.err_json[0].get("error", "")
        check(lab + ": 断りの文に両方の印", fnv64(NEW_SERVE) in e and fnv64(OLD_SERVE) in e, r.show())
        allowed(lab, ODD, b2, base + 1, via)

    lone = os.path.join(work, "lone")
    os.makedirs(lone)
    shutil.copy2(NEW_CLI, os.path.join(lone, "xcel"))
    r = keep(Run(os.path.join(lone, "xcel"), ["delete-rows", b2, "--sheet", "S", "3", "1"]))
    check("組の xcel-serve が無い: delete-rows を断る", r.refused() and os.path.join(lone, "xcel-serve") in r.err, r.show())
    r = keep(Run(os.path.join(lone, "xcel"), ["read", b2, "--sheet", "S", "--range", "A1:A3"]))
    check("組の xcel-serve が無い: read は warning", r.warned(), r.show())
    dirc = os.path.join(work, "dirpair")
    os.makedirs(os.path.join(dirc, "xcel-serve"))
    shutil.copy2(NEW_CLI, os.path.join(dirc, "xcel"))
    r = keep(Run(os.path.join(dirc, "xcel"), ["set", b2, "--sheet", "S", "B1", "x"]))
    check("組の xcel-serve がフォルダ: set を断る", r.refused(), r.show())

    swap = os.path.join(work, "swap")
    os.makedirs(swap)
    shutil.copy2(NEW_CLI, os.path.join(swap, "xcel"))
    shutil.copy2(NEW_SERVE, os.path.join(swap, "xcel-serve"))
    r = keep(Run(os.path.join(swap, "xcel"), ["set", b2, "--sheet", "S", "B2", "ok"]))
    check("写した組（中身が同じ）: set が通り warning なし", r.quiet() and r.json and r.json.get("written"), r.show())
    shutil.copy2(OLD_SERVE, os.path.join(swap, "xcel-serve"))
    r = keep(Run(os.path.join(swap, "xcel"), ["set", b2, "--sheet", "S", "B2", "ng"]))
    check("起動の後に組の xcel-serve を入れ替えた: set を断る", r.refused(), r.show())

    # --- 3. 同じビルドの組 ---
    for via in (False, True):
        lab = "同じビルド（%s）" % ("XCEL_PORT" if via else "記録から")
        p = (base + 1) if via else None
        before = snapshot(base + 1)
        r = keep(Run(NEW_CLI, ["delete-rows", b2, "--sheet", "S", "3", "1"], p))
        after = snapshot(base + 1)
        check(lab + ": コメントの行の delete-rows は今までの検査で断る（サーバーまで届いた断り）",
              r.rc == 1 and r.out == "" and len(r.err_json) == 1 and "error" in r.err_json[0]
              and fnv64(NEW_SERVE) not in r.err and before == after, {"run": r.show(), "before": before, "after": after})
        r = keep(Run(NEW_CLI, ["read", b2, "--sheet", "S", "--range", "A1:A6"], p))
        check(lab + ": read は warning なし", r.quiet() and r.json and r.json.get("source") == "server", r.show())
        r = keep(Run(NEW_CLI, ["save", b2], p))
        check(lab + ": save は warning なし", r.quiet() and r.json and "saved" in r.json, r.show())
    r = keep(Run(NEW_CLI, ["delete-rows", b2, "--sheet", "S", "6", "1"]))
    check("同じビルド: コメントの無い行の delete-rows は通る", r.quiet() and r.json is not None, r.show())
    lk = os.path.join(work, "link")
    os.makedirs(lk)
    os.symlink(NEW_CLI, os.path.join(lk, "xcel"))
    r = keep(Run(os.path.join(lk, "xcel"), ["set", b2, "--sheet", "S", "B3", "via-link"]))
    check("symlink の xcel は realpath の組で比べ、set が通る", r.quiet() and r.json and r.json.get("written"), r.show())
    r = keep(Run(NEW_CLI, ["delete-rows", b2, "--sheet", "S", "--drop-comments", "3", "1"]))
    snap = snapshot(base + 1)
    check("同じビルド: --drop-comments なら消せる（コメント 0 件、A3 が r4）", r.quiet() and snap["comments"] == 0 and snap["A3"] == "r4",
          {"run": r.show(), "snap": snap})

    # --- 5. トークン ---
    blob = "\n".join(all_text)
    check("断りと warning の文にトークンも #k= も無い（%d 件の標準エラー）" % len(all_text),
          tok and tok not in blob and "#k=" not in blob and "k=" + tok[:6] not in blob, None)
    sample = [t for t in all_text if t.strip()][:1]
    print("INFO 文の例: " + (sample[0].strip().replace(work, "<work>") if sample else ""))
    print("INFO read の時間（組の中身を数える）: %d ms" % Run(NEW_CLI, ["read", b2, "--sheet", "S", "--range", "A1"]).ms)
finally:
    for p in procs:
        if p.poll() is None:
            p.send_signal(signal.SIGTERM)
            try:
                p.wait(5)
            except Exception:
                p.kill()
print("ALL PASS" if failed == 0 else "%d FAILED" % failed)
sys.exit(1 if failed else 0)
