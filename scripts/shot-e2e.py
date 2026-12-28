#!/usr/bin/env python3
"""xcel shot を、本物の xcel-serve と CLI を偽の Chrome でつないで、端から端まで確かめる。

    python3 -I scripts/shot-e2e.py

偽の Chrome（XCEL_CHROME に置く Python）は、渡された URL の #t= の印の id で、撮影のページと同じ口を叩く。
本物の Chrome で画面と同じに描けるかは、.claude/skills/verify/SKILL.md の「xcel shot を確かめる」で手で見る。

0. 前の xcel shot が残した置き場（shot-<PID>）: PID が生きていないフォルダを消し、生きているものと形でない名前は残す。
   消せないものがあっても撮る
1. 撮れる: 終了コード 0、標準出力の 6 欄、--out のバイト列が偽の Chrome が送った PNG、Chrome の引数にトークンが無く
   印の id がある、使い捨てのプロファイルが消えている。Chrome の本体が止まった後も Helper が profile に書くときは、
   止まるまで待って消す。書き続けて消せないときも、撮れていれば成功で返し、消せなかった profile を標準エラーに出す
2. 印の口: 印で書く口、SSE、/api/book、別のシートの形、印の作成、結果の口は 401。結果を返した後は撮るシートの形も 401。
   トークンで /api/shot/spec は 401
3. 撮影のページが {error} を返す: すぐに 1 で終わり、その理由が文に入る。profile を消せないときは、理由の後ろに添える
4. Chrome が撮る前に終わる: すぐに 1 で終わり、終了コードと標準エラーの末尾が文に入る。プロファイルが消えている
5. 断り: サーバーが無い、XCEL_CHROME が無いパス、大きすぎる範囲（Chrome を起動しない）

始めに moon build --target native --release を打つ（moon が PATH に要る。済んでいれば数秒で戻る）。HOME を一時のフォルダにするので、手元のトークンに触らない。
失敗すれば、どの段で何が違ったかを出して終了コード 1。
"""

import base64
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, "_build", "native", "release", "build", "cmd")
SERVE = os.path.join(BIN, "xcel-serve", "xcel-serve.exe")
CLI = os.path.join(BIN, "xcel", "xcel.exe")
TIMEOUT = 10.0
# 1×1 の PNG
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
)

# 偽の Chrome。最後の引数の URL から port と印の id を読み、FAKE_MODE で振る舞いを変える。
# 調べたことは FAKE_OUT の JSON に書く。撮った後は、本物と同じく止められるまで動き続ける
FAKE_CHROME = r'''
import json, os, sys, time, urllib.request, urllib.error, base64
url = sys.argv[-1]
base, frag = url.split("#", 1)
origin = base[: base.index("/shot")]
shot_id = frag.split("=", 1)[1]
out = {"argv": sys.argv[1:], "codes": {}}
def call(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(origin + path, data=data, method=method)
    req.add_header("x-xcel-token", shot_id)
    if data is not None:
        req.add_header("content-type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()
def save():
    with open(os.environ["FAKE_OUT"], "w") as f:
        json.dump(out, f)
HELPER = """
import os, sys, time
d = os.path.join(sys.argv[1], "Default")
os.makedirs(d, exist_ok=True)
end = time.time() + float(sys.argv[2])
i = 0
while time.time() < end:
    try:
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "f%d" % (i % 50)), "w") as f:
            f.write("x")
    except OSError:
        pass
    i += 1
"""
mode = os.environ["FAKE_MODE"]
if mode == "exit":
    sys.stderr.write("前の行\n偽の Chrome が落ちた\n")
    save()
    sys.exit(3)
status, body = call("GET", "/api/shot/spec")
out["codes"]["spec"] = status
spec = json.loads(body)
out["spec"] = spec
name = urllib.parse.quote(spec["sheet"])
out["codes"]["sheet"] = call("GET", "/api/sheet?name=" + name)[0]
out["codes"]["cells"] = call("GET", "/api/cells?name=" + name + "&r=0&c=0")[0]
out["codes"]["other_sheet"] = call("GET", "/api/sheet?name=nope")[0]
out["codes"]["no_name_sheet"] = call("GET", "/api/sheet")[0]
out["codes"]["book"] = call("GET", "/api/book")[0]
out["codes"]["set"] = call("POST", "/api/set", {"sheet": spec["sheet"], "cells": [{"at": "A1", "value": 1}]})[0]
out["codes"]["events"] = call("GET", "/api/events")[0]
out["codes"]["start"] = call("POST", "/api/shot", {"scale": 1})[0]
out["codes"]["result"] = call("GET", "/api/shot/result?id=" + shot_id)[0]
profile = [a for a in sys.argv[1:] if a.startswith("--user-data-dir=")][0].split("=", 1)[1]
if os.environ.get("FAKE_LOCK"):
    # 結果を返す前に profile/Default を書けなくして、何度試しても消せなくする
    # （書き続ける子では、試し直しのどこかで消せてしまうことがある）
    locked = os.path.join(profile, "Default")
    os.makedirs(locked, exist_ok=True)
    with open(os.path.join(locked, "f"), "w") as f:
        f.write("x")
    os.chmod(locked, 0o500)
if mode == "error":
    out["codes"]["done"] = call("POST", "/api/shot/done", {"error": "偽のページの失敗"})[0]
else:
    out["codes"]["done"] = call("POST", "/api/shot/done", {"png": os.environ["FAKE_PNG"]})[0]
out["codes"]["sheet_after_done"] = call("GET", "/api/sheet?name=" + name)[0]
out["codes"]["done_again"] = call("POST", "/api/shot/done", {"error": "2 回目"})[0]
if "FAKE_LINGER" in os.environ:
    # 本物の Chrome の Helper のように、本体が止められた後も profile/Default に書き続ける子。
    # 別の session にして、本体への SIGTERM で一緒に止まらないようにする
    import subprocess
    helper = subprocess.Popen([sys.executable, "-I", "-c", HELPER, profile, os.environ["FAKE_LINGER"]],
                              start_new_session=True)
    out["helper"] = helper.pid
save()
while True:
    time.sleep(1)
'''


class Failed(Exception):
    pass


def check(cond, what):
    if not cond:
        raise Failed(what)


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def run(work):
    home = os.path.join(work, "home")
    root = os.path.join(work, "project")
    os.makedirs(home)
    os.makedirs(root)
    book = os.path.join(root, "book.xlsx")
    subprocess.run([sys.executable, "-I", os.path.join(ROOT, "scripts", "make-check-book.py"), book], check=True)
    book = os.path.realpath(book)
    fake = os.path.join(work, "fake-chrome")
    with open(fake, "w") as f:
        f.write("#!%s -I\nimport urllib.parse\n%s" % (sys.executable, FAKE_CHROME))
    os.chmod(fake, 0o755)
    fake_out = os.path.join(work, "fake.json")
    port = free_port()
    env = dict(os.environ, HOME=home, XCEL_PORT=str(port), XCEL_CHROME=fake, FAKE_OUT=fake_out,
               FAKE_PNG=base64.b64encode(PNG).decode())
    cache = os.path.join(home, ".cache", "xcel")
    serve = subprocess.Popen([SERVE, book], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env)
    try:
        first = serve.stdout.readline().decode()
        m = re.search(r"#k=(\S+)", first)
        check(m, "xcel-serve の 1 行目に URL が無い: %r" % first)
        token = m.group(1)

        def shot(args, mode="ok", extra=None):
            if os.path.exists(fake_out):
                os.remove(fake_out)
            e = dict(env, FAKE_MODE=mode, **(extra or {}))
            t0 = time.time()
            p = subprocess.run([CLI, "shot", book] + args, cwd=root, env=e, capture_output=True, text=True,
                               timeout=60)
            return p.returncode, p.stdout, p.stderr, time.time() - t0

        def fake_report():
            check(os.path.exists(fake_out), "偽の Chrome が調べたことを書いていない")
            with open(fake_out) as f:
                return json.load(f)

        def profiles():
            return [n for n in os.listdir(cache) if n.startswith("shot-")]

        # 0. 前の xcel shot が残した置き場: PID が生きていないものだけを消す。消せないものがあっても撮る
        dead = subprocess.Popen([sys.executable, "-I", "-c", "pass"])
        dead.wait()
        os.makedirs(cache, exist_ok=True)
        left_dead = os.path.join(cache, "shot-%d" % dead.pid)
        left_alive = os.path.join(cache, "shot-%d" % os.getpid())
        stuck_pid = subprocess.Popen([sys.executable, "-I", "-c", "pass"])
        stuck_pid.wait()
        stuck = os.path.join(cache, "shot-%d" % stuck_pid.pid)
        for d in (left_dead, left_alive, stuck):
            os.makedirs(os.path.join(d, "Default"), exist_ok=True)
            with open(os.path.join(d, "Default", "f"), "w") as f:
                f.write("x")
        # 形でない名前のフォルダと、死んだ PID の名前のファイルは xcel shot のものでないので残す
        odd = os.path.join(cache, "shot-abc")
        os.makedirs(odd, exist_ok=True)
        file_pid = subprocess.Popen([sys.executable, "-I", "-c", "pass"])
        file_pid.wait()
        left_file = os.path.join(cache, "shot-%d" % file_pid.pid)
        with open(left_file, "w") as f:
            f.write("x")
        # 中のフォルダを書けなくして、stuck を消せなくする
        os.chmod(os.path.join(stuck, "Default"), 0o500)
        try:
            code, _, err, _ = shot(["--range", "A1:B2", "--scale", "1", "--out", os.path.join(work, "sweep.png")])
            check(code == 0, "残った置き場があると撮れない（%d）: %s" % (code, err))
            check(not os.path.exists(left_dead), "PID の生きていない置き場が残った: %s" % left_dead)
            check(os.path.exists(left_alive), "PID の生きている置き場を消した: %s" % left_alive)
            check(os.path.exists(stuck), "消せないはずの置き場が消えた（確かめになっていない）")
            check(os.path.isdir(odd) and os.path.isfile(left_file), "xcel shot のものでない名前を消した")
            check(err == "", "残った置き場の片付けで標準エラーに出した: %s" % err)
        finally:
            shutil.rmtree(odd, ignore_errors=True)
            if os.path.exists(left_file):
                os.remove(left_file)
            os.chmod(os.path.join(stuck, "Default"), 0o700)
            shutil.rmtree(left_alive, ignore_errors=True)
            shutil.rmtree(stuck, ignore_errors=True)

        # 1. 撮れる
        out_png = os.path.join(work, "out.png")
        code, out, err, _ = shot(["--range", "A1:B2", "--scale", "1", "--out", out_png])
        check(code == 0, "撮れない（%d）: %s" % (code, err))
        j = json.loads(out)
        check(sorted(j) == ["height", "out", "range", "scale", "sheet", "width"], "標準出力の欄: %s" % j)
        check(j["range"] == "A1:B2" and j["scale"] == 1, "範囲か倍率が違う: %s" % j)
        with open(out_png, "rb") as f:
            check(f.read() == PNG, "--out のバイト列が送った PNG と違う")
        r = fake_report()
        check(r["spec"]["width"] == j["width"] and r["spec"]["height"] == j["height"], "spec と出力の大きさが違う")
        check(not any(token in a for a in r["argv"]), "Chrome の引数にトークンがある")
        check(r["argv"][-1].endswith("/shot#t=" + r["spec"]["id"]), "Chrome の URL に印の id が無い: %s" % r["argv"][-1])
        check(profiles() == [], "使い捨てのプロファイルが残った: %s" % profiles())

        # 1b. Chrome の本体が止まった後も Helper が profile に書く。止まるまで待って消し、成功で返す
        code, out, err, _ = shot(["--range", "A1:B2", "--scale", "1", "--out", out_png], extra={"FAKE_LINGER": "0.7"})
        check(code == 0, "Helper が profile に書いた後に撮れない（%d）: %s" % (code, err))
        with open(out_png, "rb") as f:
            check(f.read() == PNG, "Helper が書いた後の --out のバイト列が送った PNG と違う")
        check(err == "", "消せた profile について標準エラーに出した: %s" % err)
        check(profiles() == [], "Helper が止まった後にプロファイルが残った: %s" % profiles())

        def unlock_profiles():
            for n in profiles():
                d = os.path.join(cache, n, "Default")
                if os.path.isdir(d):
                    os.chmod(d, 0o700)
                shutil.rmtree(os.path.join(cache, n), ignore_errors=True)

        # 1c. profile を消せない。撮れていれば成功で返し、消せなかった profile を標準エラーに出す
        os.remove(out_png)
        code, out, err, _ = shot(["--range", "A1:B2", "--scale", "1", "--out", out_png], extra={"FAKE_LOCK": "1"})
        try:
            check(code == 0, "profile を消せないだけで失敗した（%d）: %s" % (code, err))
            check(sorted(json.loads(out)) == ["height", "out", "range", "scale", "sheet", "width"],
                  "消せないときの標準出力: %s" % out)
            with open(out_png, "rb") as f:
                check(f.read() == PNG, "消せないときの --out のバイト列が送った PNG と違う")
            left = profiles()
            check(len(left) == 1 and left[0] in err, "消せなかった profile が標準エラーに無い: %s / %s" % (left, err))
        finally:
            unlock_profiles()

        # 2. 印の口
        want = {"spec": 200, "sheet": 200, "cells": 200, "other_sheet": 401, "no_name_sheet": 401, "book": 401,
                "set": 401, "events": 401, "start": 401, "result": 401, "done": 200, "sheet_after_done": 401,
                "done_again": 401}
        check(r["codes"] == want, "印の口の状態の番号: %s" % r["codes"])
        import urllib.request
        import urllib.error
        req = urllib.request.Request("http://127.0.0.1:%d/api/shot/spec" % port)
        req.add_header("x-xcel-token", token)
        try:
            urllib.request.urlopen(req, timeout=TIMEOUT)
            check(False, "トークンで /api/shot/spec が通った")
        except urllib.error.HTTPError as e:
            check(e.code == 401, "トークンの /api/shot/spec が %d" % e.code)

        # 3. 撮影のページが {error} を返す
        code, _, err, took = shot(["--out", out_png], mode="error")
        check(code == 1 and "偽のページの失敗" in err, "ページの失敗の理由が出ない（%d）: %s" % (code, err))
        check(took < TIMEOUT, "ページの失敗で %.1f 秒待った" % took)
        # 消せない profile が重なっても、元の理由を前に残し、消せなかった profile を添える
        code, _, err, _ = shot(["--out", out_png], mode="error", extra={"FAKE_LOCK": "1"})
        try:
            left = profiles()
            check(code == 1 and "偽のページの失敗" in err and len(left) == 1 and left[0] in err,
                  "ページの失敗に消せない profile が重なったときの文（%d）: %s / %s" % (code, err, left))
            check(err.index("偽のページの失敗") < err.index(left[0]), "元の理由が前に無い: %s" % err)
        finally:
            unlock_profiles()

        # 4. Chrome が撮る前に終わる
        code, _, err, took = shot(["--out", out_png], mode="exit")
        check(code == 1 and "終了コード 3" in err and "偽の Chrome が落ちた" in err,
              "Chrome の終了の理由が出ない（%d）: %s" % (code, err))
        check(took < TIMEOUT, "Chrome の終了で %.1f 秒待った" % took)
        check(profiles() == [], "Chrome が終わった後にプロファイルが残った: %s" % profiles())

        # 5. 断り
        code, _, err, _ = shot(["--out", out_png], extra={"XCEL_PORT": str(free_port())})
        check(code == 1 and "起動してから打つ" in err, "サーバーが無いのに断らない（%d）: %s" % (code, err))
        code, _, err, _ = shot(["--out", out_png], extra={"XCEL_CHROME": os.path.join(work, "nope")})
        check(code == 1 and "XCEL_CHROME" in err, "XCEL_CHROME が無いパスで断らない（%d）: %s" % (code, err))
        code, _, err, _ = shot(["--range", "A1:XFD1", "--out", out_png])
        check(code == 1 and "大きすぎる" in err, "大きすぎる範囲を断らない（%d）: %s" % (code, err))
        check(not os.path.exists(fake_out), "大きすぎる範囲で Chrome を起動した")
    finally:
        serve.terminate()
        serve.wait(timeout=TIMEOUT)


def build():
    """CLI とサーバーを release でビルドする。済んでいれば数秒で戻る。手で打ったときに、前のビルドのバイナリで
    通らないようにする。バイナリの時刻では比べない（テストのファイルだけを変えると、moon はバイナリを作り直さない）。"""
    p = subprocess.run(["moon", "build", "--target", "native", "--release"], cwd=ROOT,
                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    if p.returncode != 0:
        print("moon build --target native --release が失敗した:\n%s" % p.stderr, file=sys.stderr)
        return False
    return True


def main():
    if not build():
        return 1
    work = tempfile.mkdtemp(prefix="xcel-shot-e2e-")
    try:
        run(work)
    except Failed as e:
        print("shot-e2e: " + str(e), file=sys.stderr)
        return 1
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("shot-e2e: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
