# covers: cmd/xcel/**, cmd/xcel-serve/**, src/view/route.mbt
# xcel channels が、記録にある全部の xcel-serve に聞いて答えをまとめるかを見る。
# 本物の ~/.cache/xcel を避けるため、HOME を <作業フォルダ>/home にして、2 つのブックを 2 つのポートで開き、
# チャネルを 1 つ起こす。チャネルは両方のサーバーにつなぐので、channels の channels に同じ pid が 2 件（ポートの順）出る。
# 続けて、片方のサーバーを kill -9 して記録だけを残し（PID が死んでいる記録は読まない）、
# もう片方を SIGSTOP で答えなくして、servers の error と終了コード 0 を見る。
# 使い方: python3 -I channels_all_servers.py <木> <作業フォルダ> <ポート1> <ポート2>
#   <木> は release でビルドした木。ブックは make_tbl_book.py で <作業フォルダ> に作る。起動したものは全部止める。
# 出力: PASS/FAIL の行と、最後に ALL PASS か <n> FAILED
import json, os, signal, subprocess, sys, time

tree, work, p1, p2 = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
here = os.path.dirname(os.path.abspath(__file__))
SERVE = os.path.join(tree, "_build/native/release/build/cmd/xcel-serve/xcel-serve.exe")
CLI = os.path.join(tree, "_build/native/release/build/cmd/xcel/xcel.exe")
WEB = os.path.join(tree, "_build/js/release/build/web/web.js")
home = os.path.join(work, "home")
os.makedirs(home, exist_ok=True)
env = dict(os.environ, HOME=home, XCEL_WEB_JS=WEB)
env.pop("XCEL_PORT", None)
failed = 0
procs = []


def check(name, ok, got):
    global failed
    if ok:
        print("PASS", name)
    else:
        failed += 1
        print("FAIL", name, "got=" + json.dumps(got, ensure_ascii=False)[:600])


def channels(timeout=20):
    t0 = time.time()
    r = subprocess.run([CLI, "channels"], env=env, capture_output=True, text=True, timeout=timeout)
    return r.returncode, (json.loads(r.stdout) if r.stdout.strip() else None), r.stderr, time.time() - t0


def wait_until(f, sec=10):
    end = time.time() + sec
    while time.time() < end:
        v = f()
        if v:
            return v
        time.sleep(0.3)
    return None


try:
    for name in ("ch1", "ch2"):
        subprocess.run([sys.executable, "-I", os.path.join(here, "make_tbl_book.py"), work, name], check=True, capture_output=True)
    # 続けて起動する。空の HOME で 2 台を同時に起こすと、両方がトークンを作り、片方のトークンが上書きされて 401 になる
    s1 = subprocess.Popen([SERVE, "ch1.xlsx"], cwd=work, env=dict(env, XCEL_PORT=p1), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    wait_until(lambda: os.path.exists(os.path.join(home, ".cache/xcel/servers", p1)))
    s2 = subprocess.Popen([SERVE, "ch2.xlsx"], cwd=work, env=dict(env, XCEL_PORT=p2), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    procs += [s1, s2]
    wait_until(lambda: all(os.path.exists(os.path.join(home, ".cache/xcel/servers", p)) for p in (p1, p2)))

    ch = subprocess.Popen([CLI, "channel", "--root", work], cwd=work, env=dict(env, XCEL_CHANNEL_FORCE="1"),
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    procs.append(ch)
    ch.stdin.write((json.dumps({"jsonrpc": "2.0", "id": 0, "method": "initialize", "params": {
        "protocolVersion": "2026-07-28", "capabilities": {"roots": {}}, "clientInfo": {"name": "claude-code", "version": "verify"}}}) + "\n").encode())
    ch.stdin.write((json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n").encode())
    ch.stdin.flush()

    def two():
        code, d, _, _ = channels()
        return d if d and len([c for c in d["channels"] if c.get("pid") == ch.pid]) == 2 else None
    d = wait_until(two, 15)
    code, d2, err, _ = channels()
    got = d or d2
    ports = [c.get("port") for c in (got or {}).get("channels", []) if c.get("pid") == ch.pid]
    check("1 つのチャネルが 2 台のサーバーの分だけ 2 件、ポートの順", ports == sorted([int(p1), int(p2)]), got)
    check("servers に 2 台が入り、error が無い", got and sorted(s["port"] for s in got["servers"]) == sorted([int(p1), int(p2)])
          and not any("error" in s for s in got["servers"]), got)
    check("listening が true（XCEL_CHANNEL_FORCE）", got and all(c.get("listening") for c in got["channels"]), got)

    # XCEL_PORT を付けても、全部に聞く（XCEL_PORT は見ない）
    r = subprocess.run([CLI, "channels"], env=dict(env, XCEL_PORT=p1), capture_output=True, text=True, timeout=20)
    dd = json.loads(r.stdout) if r.stdout.strip() else None
    check("XCEL_PORT を付けても 2 台に聞く", dd and len(dd["servers"]) == 2, dd)

    # 答えないサーバー: s2 を止める（SIGSTOP）。s2 には error、s1 の答えは返り、終了コード 0
    os.kill(s2.pid, signal.SIGSTOP)
    code, d, err, sec = channels(timeout=60)
    s2row = [s for s in (d or {}).get("servers", []) if s.get("port") == int(p2)]
    ch_ports = [c.get("port") for c in (d or {}).get("channels", [])]
    check("止めたサーバーに error が付き、終了コード 0", code == 0 and s2row and "error" in s2row[0], {"code": code, "d": d, "err": err})
    check("止めたサーバーのチャネルは channels に入らず、もう片方は入る", int(p2) not in ch_ports and int(p1) in ch_ports, d)
    print("INFO 答えないサーバーがあるときの channels の時間 %.1f 秒" % sec)
    os.kill(s2.pid, signal.SIGCONT)

    # kill -9 で記録だけ残ったサーバーは servers に出ない
    s2.kill(); s2.wait()
    check("kill -9 の後も記録が残る（前提）", os.path.exists(os.path.join(home, ".cache/xcel/servers", p2)), None)
    code, d, err, _ = channels()
    check("PID の死んだ記録は servers に出ない", code == 0 and d and [s["port"] for s in d["servers"]] == [int(p1)], d)

    # サーバーが 1 台も無いとき、両方とも []
    s1.terminate(); s1.wait()
    os.remove(os.path.join(home, ".cache/xcel/servers", p2))
    code, d, err, _ = channels()
    check("動いているサーバーが無ければ両方 []", code == 0 and d == {"channels": [], "servers": []} or (d and d["channels"] == [] and d["servers"] == []), d)
finally:
    for p in procs:
        if p.poll() is None:
            try:
                os.kill(p.pid, signal.SIGCONT)
            except Exception:
                pass
            p.terminate()
            try:
                p.wait(5)
            except Exception:
                p.kill()
print("ALL PASS" if failed == 0 else "%d FAILED" % failed)
sys.exit(1 if failed else 0)
