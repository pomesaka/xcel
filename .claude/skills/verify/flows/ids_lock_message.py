# covers: src/comment/**, cmd/local/**, cmd/xcel-serve/**, cmd/xcel/remote.mbt, cmd/xcel/command.mbt, cmd/xcel/main.mbt
# 次を、HOME を <作業フォルダ>/home-<n> に分けて確かめる（ほかのセッションのサーバーに聞かない）。
#   1. コメントの id を使い回さない（--drop-comments の後、保存して起動し直した後、next_number の無い前の版の .xcel.json）
#   2. 同じブックの xcel-serve を 2 つ同時に起動すると 1 台だけ立ち、kill -9 の後にもう一度起動できる
#   3. 空の HOME で違うブックの xcel-serve を 2 つ同時に起動しても、どちらも 401 にならない
#   4. サーバーが見つからないときの断りの文に、ほかのフォルダのブックのパスが出ず、同じフォルダのブックはファイル名で出る
#   5. xcel replace <book> <範囲> -- --x y で --x を探す語として読む
# 使い方: python3 -I ids_lock_message.py <木> <作業フォルダ> <ポート>（<ポート> から 4 つを使う）
#   ブックは make_tbl_book.py で作る。起動したものは全部止める。出力: PASS/FAIL の行と、最後に ALL PASS か <n> FAILED
import json, os, shutil, signal, subprocess, sys, time, urllib.request

tree, work, base = sys.argv[1], os.path.abspath(sys.argv[2]), int(sys.argv[3])
here = os.path.dirname(os.path.abspath(__file__))
SERVE = os.path.join(tree, "_build/native/release/build/cmd/xcel-serve/xcel-serve.exe")
CLI = os.path.join(tree, "_build/native/release/build/cmd/xcel/xcel.exe")
WEB = os.path.join(tree, "_build/js/release/build/web/web.js")
failed = 0
procs = []


def check(name, ok, got=None):
    global failed
    if ok:
        print("PASS", name)
    else:
        failed += 1
        print("FAIL", name, "got=" + json.dumps(got, ensure_ascii=False)[:700])


def fresh_home(n):
    h = os.path.join(work, "home-%d" % n)
    shutil.rmtree(h, ignore_errors=True)
    os.makedirs(h)
    e = dict(os.environ, HOME=h, XCEL_WEB_JS=WEB)
    e.pop("XCEL_PORT", None)
    return h, e


def book(d, name):
    os.makedirs(d, exist_ok=True)
    subprocess.run([sys.executable, "-I", os.path.join(here, "make_tbl_book.py"), d, name], check=True, capture_output=True)
    return os.path.join(d, name + ".xlsx")


def serve(env, port, path, cwd=None):
    p = subprocess.Popen([SERVE, path], cwd=cwd or os.path.dirname(path), env=dict(env, XCEL_PORT=str(port)),
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    procs.append(p)
    return p


def up(env, port, sec=8):
    end = time.time() + sec
    while time.time() < end:
        try:
            tok = open(os.path.join(env["HOME"], ".cache/xcel/token")).read().strip()
            req = urllib.request.Request("http://127.0.0.1:%d/api/book" % port, headers={"x-xcel-token": tok})
            return urllib.request.urlopen(req, timeout=2).status
        except urllib.error.HTTPError as e:
            return e.code
        except Exception:
            time.sleep(0.2)
    return None


def cli(env, *args, cwd=None):
    r = subprocess.run([CLI, *args], env=env, cwd=cwd, capture_output=True, text=True, timeout=30)
    try:
        j = json.loads(r.stdout or r.stderr)
    except Exception:
        j = None
    return r.returncode, j, r.stdout + r.stderr


def stop(p, sig=signal.SIGTERM):
    if p.poll() is None:
        p.send_signal(sig)
        p.wait(5)


def add_comment(env, port, sheet, rng):
    tok = open(os.path.join(env["HOME"], ".cache/xcel/token")).read().strip()
    req = urllib.request.Request("http://127.0.0.1:%d/api/comments" % port, method="POST",
                                 data=json.dumps({"sheet": sheet, "range": rng, "text": "t"}).encode(),
                                 headers={"x-xcel-token": tok, "content-type": "application/json"})
    return json.loads(urllib.request.urlopen(req, timeout=5).read())["comment"]["id"]


try:
    # --- 1. コメントの id ---
    h, env = fresh_home(1)
    d1 = os.path.join(work, "ids")
    shutil.rmtree(d1, ignore_errors=True)
    b = book(d1, "ids")
    p = serve(env, base, b)
    up(env, base)
    ids = [add_comment(env, base, "Two", "A2")]
    rc, j, out = cli(env, "delete-rows", b, "--sheet", "Two", "--drop-comments", "2")
    check("--drop-comments で c1 を消す（前提）", rc == 0 and j.get("comments_removed") == ["c1"], out)
    ids.append(add_comment(env, base, "Two", "A3"))
    check("c1 を消した後に足したコメントが c1 でない（c2）", ids[1] == "c2", ids)
    rc, j, out = cli(env, "reply", b, "c1", "x")
    check("消えた c1 への reply は断る", rc == 1, out)
    cli(env, "save", b)
    stop(p)
    p = serve(env, base, b)
    up(env, base)
    ids.append(add_comment(env, base, "Two", "A4"))
    check("保存して起動し直した後に足すと c3（番号が続く）", ids[2] == "c3", ids)
    js = json.load(open(b + ".xcel.json"))
    check(".xcel.json に next_number が 4", js.get("next_number") == 4, {k: v for k, v in js.items() if k != "comments"})
    # 保存していない削除で消えたコメントは、起動し直すと同じ id で戻り、番号は重ならない。
    # 戻るのはディスクの番地を持つ（保存の後にある）コメントだけなので、c3 を足した後に 1 回保存してから消す
    cli(env, "save", b)
    rc, j, out = cli(env, "delete-rows", b, "--sheet", "Two", "--drop-comments", "4")
    check("保存せずに c3 を消す（前提）", rc == 0 and j.get("comments_removed") == ["c3"], out)
    stop(p)
    p = serve(env, base, b)
    up(env, base)
    rc, j, out = cli(env, "comments", b)
    have = sorted(c["id"] for c in j["comments"]) if j else None
    ids.append(add_comment(env, base, "Two", "A5"))
    check("保存していない削除の c3 は起動し直すと戻り、次は c4", have == ["c2", "c3"] and ids[3] == "c4", {"have": have, "ids": ids})
    # 保存の前に足して消したコメント（c4）は戻らないが、番号は使い回さない
    rc, j, out = cli(env, "delete-rows", b, "--sheet", "Two", "--drop-comments", "5")
    stop(p)
    p = serve(env, base, b)
    up(env, base)
    rc, j, out = cli(env, "comments", b)
    have = sorted(c["id"] for c in j["comments"]) if j else None
    ids.append(add_comment(env, base, "Two", "A6"))
    check("保存の前に足して消した c4 は戻らず、次は c5", "c4" not in (have or []) and ids[4] == "c5", {"have": have, "ids": ids})
    stop(p)
    # next_number の無い前の版のファイル: 残っている c2、c7（と形の違う id）から、c8 を振る
    b2 = book(d1, "old")
    json.dump({"version": 1, "comments": [
        {"id": i, "sheet": "Two", "range": r, "thread": [{"by": "human", "at": "2026-12-05T21:00:00+09:00", "text": "old"}], "resolved": False, "unsent": False}
        for i, r in (("c2", "A1"), ("c7", "B2"), ("note", "C3"))]}, open(b2 + ".xcel.json", "w"))
    p = serve(env, base, b2)
    st = up(env, base)
    check("next_number の無い .xcel.json で起動する", st == 200, p.poll() and p.stderr.read())
    if st == 200:
        nid = add_comment(env, base, "Two", "A4")
        check("前の版のファイルでは、残っている最大（c7）の次の c8 を振る", nid == "c8", nid)
    stop(p)

    # --- 2. 同じブックの同時の起動 ---
    h, env = fresh_home(2)
    b = book(os.path.join(work, "lock"), "lk")
    a = serve(env, base, b)
    c = serve(env, base + 1, b)
    time.sleep(2.5)
    alive = [x for x in (a, c) if x.poll() is None]
    dead = [x for x in (a, c) if x.poll() is not None]
    check("同時に 2 つ起動して、立つのは 1 台だけ", len(alive) == 1, [x.poll() for x in (a, c)])
    if dead:
        check("立たなかった方は終了コード 1", dead[0].returncode == 1, dead[0].stderr.read()[-300:])
    if len(alive) == 1:
        alive[0].send_signal(signal.SIGKILL)
        alive[0].wait()
        again = serve(env, base + 2, b)
        st = up(env, base + 2)
        check("kill -9 の後に、同じブックでもう一度起動できる", st == 200 and again.poll() is None, again.poll())
        stop(again)
    for x in (a, c):
        if x.poll() is None:
            stop(x)

    # --- 3. 空の HOME で違うブックを同時に起動 ---
    for t in range(3):
        h, env = fresh_home(3)
        d3 = os.path.join(work, "tok")
        x1, x2 = book(d3, "t1"), book(d3, "t2")
        s1, s2 = serve(env, base, x1), serve(env, base + 1, x2)
        st = [up(env, base), up(env, base + 1)]
        check("空の HOME で違うブックを同時に起動して、どちらも 200（%d 回目）" % (t + 1), st == [200, 200], st)
        stop(s1); stop(s2)

    # --- 4. 断りの文 ---
    h, env = fresh_home(4)
    near_dir, far_dir = os.path.join(work, "msg", "near"), os.path.join(work, "msg", "far-folder-xyz")
    n1, f1 = book(near_dir, "near1"), book(far_dir, "far1")
    m = book(near_dir, "missing")
    s1, s2 = serve(env, base, n1), serve(env, base + 1, f1)
    up(env, base); up(env, base + 1)
    rc, j, out = cli(env, "set", m, "--sheet", "S", "A1", "x")
    msg = (j or {}).get("error", out)
    check("見つからないときは終了コード 1", rc == 1, out)
    check("同じフォルダのブックはファイル名とポートで出る", "near1.xlsx（ポート %d）" % base in msg and near_dir + "/near1" not in msg, msg)
    check("ほかのフォルダのブックのパスと名前が出ない", "far-folder-xyz" not in msg and "far1" not in msg, msg)
    check("ほかのフォルダは数だけ（ほかに 1 つ）", "ほかに 1 つ" in msg, msg)
    rc, j, out = cli(dict(env, XCEL_PORT=str(base + 1)), "set", m, "--sheet", "S", "A1", "x")
    msg2 = (j or {}).get("error", out)
    check("XCEL_PORT が別のフォルダのブックのときも、そのパスが出ない", rc == 1 and "far" not in msg2, msg2)
    # 違うフォルダからだけ開いているとき
    stop(s1)
    rc, j, out = cli(env, "set", m, "--sheet", "S", "A1", "x")
    msg3 = (j or {}).get("error", out)
    check("ほかのフォルダだけなら数だけ出る", rc == 1 and "far" not in msg3 and "1 つ" in msg3, msg3)
    print("INFO 文: " + msg.replace(work, "<work>"))
    print("INFO 文: " + msg3.replace(work, "<work>"))

    # --- 5. replace の -- ---
    rc, j, out = cli(env, "set", f1, "--sheet", "S", "H2", "a --x b")
    rc, j, out = cli(env, "replace", f1, "--sheet", "S", "H1:H4", "--", "--x", "y")
    check("replace -- --x y で --x を探す語として読む", rc == 0 and j and j.get("replaced") == [{"at": "H2", "before": "a --x b", "after": "a y b", "count": 1}], out)
    rc, j, out = cli(env, "replace", f1, "--sheet", "S", "H1:H4", "--x", "y")
    check("-- が無ければ --x はフラグとして断る", rc == 1, out)
    rc, j, out = cli(env, "replace", f1, "--sheet", "S", "H3", "apple", "z")
    check("式だけに当たる replace は終了コード 1（文書のとおり）", rc == 1 and j and j["skipped"][0]["why"] == "formula", out)
    rc, j, out = cli(env, "replace", f1, "--sheet", "S", "H1:H4", "pie", "tart")
    check("置き換えたセルがあり式が skipped に混ざると 0（文書のとおり）", rc == 0 and j and [s["why"] for s in j["skipped"]] == ["formula"], out)
    stop(s2)
finally:
    for p in procs:
        if p.poll() is None:
            p.terminate()
            try:
                p.wait(5)
            except Exception:
                p.kill()
print("ALL PASS" if failed == 0 else "%d FAILED" % failed)
sys.exit(1 if failed else 0)
