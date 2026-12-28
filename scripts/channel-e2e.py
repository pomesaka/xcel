#!/usr/bin/env python3
"""Claude Code のチャネル（xcel channel）を、Claude Code の代わりの偽のクライアントで端から端まで確かめる。

    python3 -I scripts/channel-e2e.py

xcel-serve で作り物のブックを開き、xcel channel を子プロセスで起動して、Claude Code が MCP の stdio で送るのと
同じ順（initialize、notifications/initialized、tools/list）の JSON-RPC を打つ。そのうえで次を 1 本で確かめる。
チャネルは xwb と同じく届けるだけで、道具を持たない。返事と解決は、Claude が CLI の xcel reply と xcel resolve で書く。

1. initialize の前に読めない 1 行（UTF-8 でない、JSON でない）を送ると、id を省いた parse error（-32700）が
   返り、ログが残り、チャネルは動き続ける。
   initialize の返事に、チャネルの宣言（experimental の claude/channel）と instructions があり、tools は無い。
   tools/list は method not found で返す。
   求めた版が 2026-07-28 でも、その版を返さない（返すと Claude Code はチャネルとして登録しない）
2. notifications/initialized の前はサーバーの届け先に数えず、後に数える。チャネルは XCEL_PORT を持たずに起動し
   （Claude Code はサーバーと違う環境で起動する）、サーバーが ~/.cache/xcel/servers に残した記録でつなぐ
3. 画面の「送る」（POST /api/comments）で、notifications/claude/channel が届く。meta の鍵は英数字と _ だけ
4. 届いた meta の book と comment で xcel reply を打つと、返事がコメントに付き、画面の SSE（/api/events）に
   event: comment が流れる
5. xcel resolve で解決になり、SSE に流れる
5b. 返事を待っているコメントを画面が解決にすると（by: human）、kind が resolved の知らせが届く
0. チャネルがつながる前に送ったコメント（unsent）は、つながったときに自動で送り直され、1 回だけ届く
6. 標準入力を閉じるとチャネルが終わり、届け先から外れる
7. サーバーの SSE の 1 件が UTF-8 で読めなくても、その件だけを捨てて、続く件を届ける（偽の SSE のサーバーで流す。
   本物のサーバーは文字から JSON を組んで送るので、読めない件を作れない）。偽のサーバーは、このスクリプトの PID で
   記録を残し、チャネルがつないだ後に起動して、本物のサーバーと並べて動かす
8. サーバーを SIGTERM で止めると、~/.cache/xcel/servers の記録を消して終わる
9. XCEL_PORT を持たない CLI は、記録のブックでサーバーを見つける（4 と 5 もこれで打ち、5 はシンボリックリンクの下の
   パスで渡す）。前の版の PID だけの記録は、/api/book でブックを聞いて見つける。kill -9 で残った記録と、PID の使い回しで残った記録は、無いものとして扱う（読むはファイル、書くは断る）。
   同じブックを開いたサーバーがあれば、2 台目の xcel-serve は起動せずに 1 で終わる
10. xcel rename-book で名前を変えると、xlsx とコメントのファイルが動き、SSE に event: renamed が流れ、/api/book と
   チャネルの知らせの book が新しいパスになり、新しいパスで CLI がつながる
11. xcel channels は XCEL_PORT に依らず記録の全部のサーバーに聞き、受けるだけで答えないサーバーには error を付けて、
   ほかのサーバーの答えを返す

Claude Code の実際の手順のうち、公式の文書（https://code.claude.com/docs/en/channels-reference.md と mcp.md、
2026-12-06 に確認）に書かれていないもの（initialize で送る protocolVersion と capabilities、要求の順）は、
MCP の仕様と MCP TypeScript SDK 1.x の Client の振る舞いに合わせた推定。実物の Claude Code での確かめ方は
docs/agent-guide.md の「実際の Claude Code で確かめる」にある。

始めに moon build --target native --release を打つ（moon が PATH に要る。済んでいれば数秒で戻る）。HOME を一時のフォルダにするので、手元のトークンに触らない。
環境変数: XCEL_E2E_PROTOCOL（initialize で求める版。既定 2026-07-28）。
失敗すれば、どの段で何が違ったかを出して終了コード 1。
"""

import json
import os
import queue
import re
import signal
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, "_build", "native", "release", "build", "cmd")
SERVE = os.path.join(BIN, "xcel-serve", "xcel-serve.exe")
CLI = os.path.join(BIN, "xcel", "xcel.exe")
# MCP TypeScript SDK 1.32.2 の SUPPORTED_PROTOCOL_VERSIONS（xwb のチャネルが答える版）。
# cmd/xcel/channel.mbt の protocol_versions と同じ並びにする
SDK_VERSIONS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05", "2024-10-07"]
TIMEOUT = 10.0


class Failed(Exception):
    pass


def check(cond, what):
    if not cond:
        raise Failed(what)


_given_ports = set()


def free_port():
    """空いているポート。この実行で前に返したポートは返さない（閉じたポートを OS がすぐ使い回し、
    続けて呼んだ 2 つが同じになることがある）。"""
    while True:
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        if port not in _given_ports:
            _given_ports.add(port)
            return port


class Server:
    def __init__(self, port, token):
        self.base = "http://127.0.0.1:%d" % port
        self.token = token

    def call(self, method, path, body=None):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(self.base + path, data=data, method=method)
        req.add_header("x-xcel-token", self.token)
        if data is not None:
            req.add_header("content-type", "application/json")
        with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
            return json.loads(r.read())

    def channel_pids(self):
        return [c.get("pid") for c in self.call("GET", "/api/channels")]


def read_sse(url, out):
    """画面と同じく /api/events を読み、(event, data) を out に入れ続ける。"""
    with urllib.request.urlopen(url, timeout=60) as r:
        event, data = "message", []
        for raw in r:
            line = raw.decode().rstrip("\r\n")
            if line == "":
                if data:
                    out.put((event, "\n".join(data)))
                event, data = "message", []
            elif line.startswith("event: "):
                event = line[7:]
            elif line.startswith("data: "):
                data.append(line[6:])


class Channel:
    """xcel channel の子プロセス。stdout の JSON-RPC を 1 行ずつ読む。"""

    def __init__(self, env, root):
        self.proc = subprocess.Popen(
            [CLI, "channel", "--root", root],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env,
        )
        self.lines = queue.Queue()
        self.held = []
        self.log = []
        threading.Thread(target=self._pump, daemon=True).start()
        threading.Thread(target=self._pump_log, daemon=True).start()

    def _pump(self):
        for raw in self.proc.stdout:
            self.lines.put(raw.decode())

    def _pump_log(self):
        for raw in self.proc.stderr:
            self.log.append(raw.decode(errors="replace"))

    def send_raw(self, data):
        self.proc.stdin.write(data)
        self.proc.stdin.flush()

    def send(self, msg):
        self.proc.stdin.write((json.dumps(msg) + "\n").encode())
        self.proc.stdin.flush()

    def next(self, what):
        # 要求の返事を待つ間に届いた知らせ（request が取り置いたもの）を先に返す
        if self.held:
            return self.held.pop(0)
        try:
            line = self.lines.get(timeout=TIMEOUT)
        except queue.Empty:
            raise Failed("%s が %d 秒届かない" % (what, TIMEOUT))
        try:
            return json.loads(line)
        except ValueError:
            raise Failed("%s: JSON でない行: %r" % (what, line[:200]))

    def request(self, id_, method, params):
        self.send({"jsonrpc": "2.0", "id": id_, "method": method, "params": params})
        # 返事より先に届いた知らせ（id の無いもの）は取り置き、next で順に返す
        while True:
            try:
                line = self.lines.get(timeout=TIMEOUT)
            except queue.Empty:
                raise Failed("%s の返事が %d 秒届かない" % (method, TIMEOUT))
            msg = json.loads(line)
            if "id" in msg:
                break
            self.held.append(msg)
        check(msg.get("id") == id_, "%s の返事の id が違う: %s" % (method, msg))
        return msg


class FakeChannelServer:
    """GET /api/channel に、決めたバイト列の SSE の件を順に流して、つないだままにする偽のサーバー。"""

    def __init__(self, home, blocks):
        self.sock = socket.socket()
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen()
        self.port = self.sock.getsockname()[1]
        # xcel-serve と同じく、動いているサーバーの記録を残す（チャネルはこれでつなぐ）
        self.record = os.path.join(home, ".cache", "xcel", "servers", str(self.port))
        with open(self.record, "w") as f:
            f.write("%d\n" % os.getpid())
        self.blocks = blocks
        self.conns = []
        threading.Thread(target=self._serve, daemon=True).start()

    def _serve(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return
            self.conns.append(conn)
            conn.recv(65536)
            conn.sendall(b"HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\n\r\n")
            for b in self.blocks:
                conn.sendall(b)

    def close(self):
        os.remove(self.record)
        self.sock.close()
        for c in self.conns:
            c.close()


def wait_until(cond, what):
    end = time.time() + TIMEOUT
    while time.time() < end:
        if cond():
            return
        time.sleep(0.05)
    raise Failed(what)


def next_event(events, name, what):
    """SSE の event: name の data を返す。ほかの event は読み捨てる。"""
    end = time.time() + TIMEOUT
    while time.time() < end:
        try:
            event, data = events.get(timeout=max(0.01, end - time.time()))
        except queue.Empty:
            break
        if event == name:
            return data
    raise Failed("SSE に %s の event: %s が流れない" % (what, name))


def next_comment_event(events, cond, what):
    end = time.time() + TIMEOUT
    while time.time() < end:
        try:
            event, data = events.get(timeout=max(0.01, end - time.time()))
        except queue.Empty:
            break
        if event == "comment":
            c = json.loads(data)["comment"]
            if cond(c):
                return c
    raise Failed("SSE に %s の event: comment が流れない" % what)


def run(work):
    home = os.path.join(work, "home")
    root = os.path.join(work, "project")
    os.makedirs(home)
    os.makedirs(root)
    book = os.path.join(root, "book.xlsx")
    subprocess.run([sys.executable, "-I", os.path.join(ROOT, "scripts", "make-check-book.py"), book], check=True)
    book = os.path.realpath(book)
    port = free_port()
    env = dict(os.environ, HOME=home, XCEL_PORT=str(port))
    procs = []
    try:
        serve = subprocess.Popen([SERVE, book], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env)
        procs.append(serve)
        # 1 行目は画面の URL（#k= の後ろがトークン）
        first = serve.stdout.readline().decode()
        m = re.search(r"#k=(\S+)", first)
        check(m, "xcel-serve の 1 行目に URL が無い: %r" % first)
        srv = Server(port, m.group(1))
        sheet = srv.call("GET", "/api/book")["sheets"][0]["name"]

        def cli(args, cli_env=None):
            # Claude が Bash で打つのと同じく、サーバーのポートとトークン（HOME の下）を使って xcel を打つ
            p = subprocess.run([CLI] + args, cwd=root, env=cli_env or env, capture_output=True, text=True, timeout=TIMEOUT)
            return p.returncode, p.stdout + p.stderr

        events = queue.Queue()
        threading.Thread(
            target=read_sse, args=("%s/api/events?k=%s" % (srv.base, srv.token), events), daemon=True,
        ).start()

        # 0. チャネルがつながる前に送る。届け先が無いので unsent が立つ
        early = srv.call("POST", "/api/comments", {"sheet": sheet, "range": "D4", "text": "先に送った"})
        check(early["comment"].get("unsent") is True and early.get("sessions") == 0,
              "届け先が無いのに unsent が立たない: %s" % early)

        # 親は Claude Code でないので、旗の判定（親の引数）の代わりに XCEL_CHANNEL_FORCE で聞いているものとする
        # Claude Code はサーバーの XCEL_PORT を知らずにチャネルを起動する
        ch_env = {k: v for k, v in env.items() if k != "XCEL_PORT"}
        ch = Channel(dict(ch_env, XCEL_CHANNEL_FORCE="1"), root)
        procs.append(ch.proc)

        # 1. 読めない 1 行（UTF-8 でない、JSON でない）には、id を省いた parse error（-32700）を返し、ログを残して
        #    読み続ける。その後の initialize にも答える
        for raw, what in ((b"{\"jsonrpc\": \"2.0\", \"id\": 9, \"method\": \"\xff\"}\n", "UTF-8 でない行"),
                          (b"{\"jsonrpc\": \"2.0\", \"id\": 9,\n", "JSON でない行")):
            ch.send_raw(raw)
            err = ch.next("%s への返事" % what)
            check("id" not in err and err.get("error", {}).get("code") == -32700,
                  "%s に parse error が返らない: %s" % (what, err))
        asked = os.environ.get("XCEL_E2E_PROTOCOL", "2026-07-28")
        init = ch.request(0, "initialize", {
            "protocolVersion": asked,
            "capabilities": {"roots": {}},
            "clientInfo": {"name": "claude-code", "version": "e2e"},
        })
        wait_until(lambda: any("UTF-8 で読めない" in line for line in ch.log)
                   and any("JSON として読めない" in line for line in ch.log),
                   "読めない 1 行のログが出ない")
        r = init.get("result", {})
        check(r.get("protocolVersion") in SDK_VERSIONS,
              "initialize が返した版 %r（求めた版 %r）" % (r.get("protocolVersion"), asked))
        caps = r.get("capabilities", {})
        check(caps.get("experimental", {}).get("claude/channel") == {}, "experimental の claude/channel が {} でない: %s" % caps)
        check("tools" not in caps, "道具を宣言している: %s" % caps)
        check("claude/channel/permission" not in caps.get("experimental", {}), "許可の中継を宣言している")
        check(isinstance(r.get("instructions"), str) and "xcel reply" in r["instructions"] and "xcel resolve" in r["instructions"]
              and "--changed" in r["instructions"],
              "instructions に xcel reply、xcel resolve、--changed の案内が無い")

        # 2. initialized の前は届け先に数えない。無いことの確かめなので、待つ条件が作れず、決めた時間だけ待つ
        time.sleep(0.5)
        check(ch.proc.pid not in srv.channel_pids(), "initialized の前にサーバーの届け先に加わった")
        ch.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        tools = ch.request(1, "tools/list", {})
        check(tools.get("error", {}).get("code") == -32601 and "result" not in tools, "tools/list が断られない: %s" % tools)
        wait_until(lambda: ch.proc.pid in srv.channel_pids(), "initialized の後もサーバーの届け先に加わらない")
        # initialized を 2 回受けても、届け先は 1 つ（知らせが 2 回届かない）
        ch.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        time.sleep(0.3)
        check(srv.channel_pids().count(ch.proc.pid) == 1, "initialized を 2 回受けて、届け先に 2 回加わった")
        # 0 の続き。つながったので、先に送ったコメントが送り直されて届き、unsent が外れる
        n = ch.next("つながったときの送り直しの知らせ")
        check(n["params"]["meta"].get("comment") == early["comment"]["id"] and n["params"]["meta"].get("kind") == "comment",
              "送り直しの知らせが違う: %s" % n)
        next_comment_event(events, lambda c: c["id"] == early["comment"]["id"] and not c["unsent"], "送り直した後の unsent の外れ")

        # 3. 画面の「送る」
        sent = srv.call("POST", "/api/comments", {"sheet": sheet, "range": "A1:B2", "text": "合計を見て"})
        comment_id = sent["comment"]["id"]
        n = ch.next("notifications/claude/channel")
        check(n.get("method") == "notifications/claude/channel" and "id" not in n, "知らせの形が違う: %s" % n)
        meta = n["params"]["meta"]
        check(all(isinstance(v, str) for v in meta.values()), "meta に文字でない値: %s" % meta)
        bad = [k for k in meta if not re.fullmatch(r"[A-Za-z0-9_]+", k)]
        check(not bad, "meta の鍵に英数字と _ でない文字（Claude Code が捨てる）: %s" % bad)
        check(meta.get("kind") == "comment" and meta.get("comment") == comment_id and meta.get("book") == book,
              "meta が違う: %s" % meta)
        content = json.loads(n["params"]["content"])
        check(content.get("text") == "合計を見て", "content の text が違う: %s" % content.get("text"))
        check(sent.get("sessions") == 1, "送った返事の sessions が 1 でない: %s" % sent.get("sessions"))

        # 4. xcel reply。book と comment は届いた meta をそのまま渡す（instructions のとおり）
        # 変えた範囲は、シートを省けばコメントのシートで付く（instructions の --changed）
        # 9 の一部。Claude Code の Bash は XCEL_PORT を持たないので、記録のブックでサーバーを見つける
        code, out = cli(["reply", meta["book"], meta["comment"], "合計は 6 です", "--changed", "B2"], ch_env)
        check(code == 0, "xcel reply が失敗: %s" % out)
        c = next_comment_event(events, lambda c: c["id"] == comment_id and c["thread"][-1]["by"] == "claude", "返事")
        check(c["thread"][-1]["text"] == "合計は 6 です", "返事の本文が違う: %s" % c["thread"][-1])
        check(c["thread"][-1].get("changed") == [{"sheet": c["sheet"], "range": "B2"}],
              "返事の変えた範囲が違う: %s" % c["thread"][-1])

        # 5. xcel resolve
        # 記録のブックは実のパスなので、シンボリックリンクの下のパスで渡しても同じサーバーを見つける
        link = os.path.join(work, "link")
        os.symlink(root, link)
        code, out = cli(["resolve", os.path.join(link, "book.xlsx"), comment_id], ch_env)
        check(code == 0, "xcel resolve が失敗: %s" % out)
        next_comment_event(events, lambda c: c["id"] == comment_id and c["resolved"], "解決")

        # 5b. 返事を待っているコメントを、画面が解決にする（by: human）。Claude に解決の知らせが届く
        asked = srv.call("POST", "/api/comments", {"sheet": sheet, "range": "C3", "text": "C3 を直して"})
        ch.next("2 つ目のコメントの知らせ")
        srv.call("POST", "/api/comment/resolve", {"id": asked["comment"]["id"], "reopen": False, "by": "human"})
        n = ch.next("解決の知らせ")
        meta = n["params"]["meta"]
        check(meta.get("kind") == "resolved" and meta.get("comment") == asked["comment"]["id"],
              "解決の知らせの meta が違う: %s" % meta)
        content = json.loads(n["params"]["content"])
        check(content.get("kind") == "resolved" and content.get("range") == "C3",
              "解決の知らせの content が違う: %s" % content)

        # 10. ブックの名前を変える（後の手順は新しい名前で続ける）
        renamed = os.path.join(os.path.dirname(book), "renamed.xlsx")
        code, out = cli(["rename-book", book, "renamed.xlsx"], ch_env)
        check(code == 0, "xcel rename-book が失敗: %s" % out)
        check(json.loads(out).get("path") == renamed, "rename-book の path が違う: %s" % out)
        data = next_event(events, "renamed", "名前の変更")
        check(json.loads(data) == {"path": renamed, "file": "renamed.xlsx"}, "event: renamed の data が違う: %s" % data)
        b = srv.call("GET", "/api/book")
        check((b["file"], b["path"]) == ("renamed.xlsx", renamed), "/api/book が新しい名前でない: %s" % b)
        check(not os.path.exists(book) and not os.path.exists(book + ".xcel.json"), "元の名前のファイルが残る")
        check(os.path.exists(renamed + ".xcel.json"), "コメントのファイルが一緒に動かない")
        book = renamed
        srv.call("POST", "/api/comments", {"sheet": sheet, "range": "E5", "text": "名前を変えた後"})
        n = ch.next("名前を変えた後の知らせ")
        check(n["params"]["meta"].get("book") == renamed, "名前を変えた後の知らせの book が古い: %s" % n["params"]["meta"])
        code, out = cli(["read", renamed, "--range", "A1"], ch_env)
        check(code == 0 and json.loads(out).get("source") == "server", "新しい名前でサーバーを見つけない: %s" % out)

        # 別のブックを指す xcel reply は、0 でない終了コードで断る
        code, out = cli(["reply", os.path.join(root, "other.xlsx"), comment_id, "x"])
        check(code != 0, "別のブックへの xcel reply が断られない: %s" % out)

        # 6. セッションが終わる
        ch.proc.stdin.close()
        check(ch.proc.wait(timeout=TIMEOUT) == 0, "標準入力を閉じてもチャネルが終わらないか、0 で終わらない")
        wait_until(lambda: ch.proc.pid not in srv.channel_pids(), "チャネルが終わっても届け先から外れない")

        # 7. 読めない SSE の 1 件の後の件も届く
        ch2 = Channel(dict(ch_env, XCEL_CHANNEL_FORCE="1"), root)
        procs.append(ch2.proc)
        ch2.request(0, "initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "e2e", "version": "0"}})
        ch2.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        # 偽のサーバーは、チャネルがつないだ後に起動する（後から起動したサーバーにも、2 秒ごとの見直しでつなぐ）
        wait_until(lambda: any("ポート %d のサーバーにつないだ" % port in line for line in ch2.log),
                   "チャネルが本物のサーバーにつながない")
        fake = FakeChannelServer(home, [
            b"event: feedback\ndata: {\"line\": \"\xff\"}\n\n",
            b"event: feedback\ndata: {\"line\": {\"kind\": \"comment\", \"text\": \"\xe5\x80\xa4\"}, \"book\": \"/b.xlsx\"}\n\n",
        ])
        n = ch2.next("読めない件の後の知らせ")
        check(json.loads(n["params"]["content"]) == {"kind": "comment", "text": "値"},
              "読めない件の後の知らせが違う: %s" % n)
        wait_until(lambda: any("サーバーの知らせの 1 件を UTF-8 で読めない" in line for line in ch2.log),
                   "SSE の読めない 1 件を捨てたログが出ない")
        ch2.proc.stdin.close()
        check(ch2.proc.wait(timeout=TIMEOUT) == 0, "標準入力を閉じても偽のサーバーにつないだチャネルが 0 で終わらない")
        fake.close()

        # 8. サーバーを SIGTERM で止めると、動いているサーバーの記録を消して終わる
        record = os.path.join(home, ".cache", "xcel", "servers", str(port))
        check(os.path.exists(record), "動いているサーバーの記録が無い")
        serve.terminate()
        serve.wait(timeout=TIMEOUT)
        check(not os.path.exists(record), "SIGTERM で止めたサーバーの記録が残る")

        stale_records(home, book, ch_env, cli, procs)
        channels_all(home, book, ch_env, cli, procs)
        started_together(work, book)
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
                p.wait()


def start_serve(args, env):
    """xcel-serve を起動し、1 行目（画面の URL）を読むまで待って、プロセスを返す。"""
    proc = subprocess.Popen([SERVE] + args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env)
    check("#k=" in proc.stdout.readline().decode(), "xcel-serve %s の 1 行目に URL が無い" % args)
    return proc


def stale_records(home, book, ch_env, cli, procs):
    """9. XCEL_PORT を持たない CLI が、残った記録を動いているサーバーと取り違えない。"""
    servers = os.path.join(home, ".cache", "xcel", "servers")

    def read_source():
        code, out = cli(["read", book, "--range", "A1"], ch_env)
        check(code == 0, "xcel read が失敗: %s" % out)
        return json.loads(out).get("source")

    def set_refused(what):
        code, out = cli(["set", book, "A1", "1"], ch_env)
        check(code == 1, "%s で xcel set が 1 で断られない: %s" % (what, out))
        check("error" in json.loads(out), "%s の xcel set の断りが {\"error\"} でない: %s" % (what, out))

    # 開いていれば、記録でつなぐ
    port = free_port()
    serve = start_serve([book], dict(ch_env, XCEL_PORT=str(port)))
    procs.append(serve)
    record = os.path.join(servers, str(port))
    with open(record) as f:
        check(json.load(f) == {"pid": serve.pid, "book": book}, "記録の中身が違う: %s" % record)
    check(read_source() == "server", "記録のブックでサーバーを見つけない")
    # 前の版のサーバーは PID だけを書く。ブックを /api/book で聞いて見つける（入れ直した後も前の版が動き続ける）
    with open(record, "w") as f:
        f.write("%d\n" % serve.pid)
    check(read_source() == "server", "PID だけの記録（前の版）のサーバーを見つけない")

    # kill -9 で止めると記録が残るが、PID が動いていないので読まない
    os.kill(serve.pid, signal.SIGKILL)
    serve.wait(timeout=TIMEOUT)
    check(os.path.exists(record), "kill -9 で止めたのに記録が消えた（確かめる場面が作れていない）")
    check(read_source() == "file", "kill -9 で残った記録のサーバーを読みにいく")
    set_refused("kill -9 で残った記録")

    # 別のブックを開いて動いているサーバーの PID で、このブックを開いたと書いた記録（PID の使い回し）。
    # つないで /api/book の path が違うので、無いものとして扱う
    other = os.path.join(os.path.dirname(book), "other.xlsx")
    shutil.copy(book, other)
    demo_port = free_port()
    demo = start_serve([other], dict(ch_env, XCEL_PORT=str(demo_port)))
    procs.append(demo)
    with open(record, "w") as f:
        json.dump({"pid": demo.pid, "book": book}, f)
    os.rename(record, os.path.join(servers, str(demo_port)))
    check(read_source() == "file", "PID を使い回した記録のサーバーを読みにいく")
    set_refused("PID を使い回した記録")
    # PID を使い回した記録が残っていても、そのブックの xcel-serve は起動できる（サーバーに聞いて、開いていないと分かる）
    reopened = start_serve([book], dict(ch_env, XCEL_PORT=str(free_port())))
    procs.append(reopened)
    check(read_source() == "server", "PID を使い回した記録が残っているときに起動したサーバーを見つけない")
    reopened.terminate()
    reopened.wait(timeout=TIMEOUT)
    demo.terminate()
    demo.wait(timeout=TIMEOUT)

    # 同じブックを開いたサーバーがあれば、2 台目は起動せずに 1 で終わり、記録を書かない。シンボリックリンクの下のパスでも同じ
    first_port = free_port()
    first = start_serve([book], dict(ch_env, XCEL_PORT=str(first_port)))
    procs.append(first)
    link = os.path.join(os.path.dirname(os.path.dirname(book)), "link2")
    os.symlink(os.path.dirname(book), link)
    second_port = free_port()
    second = subprocess.run([SERVE, os.path.join(link, os.path.basename(book))], env=dict(ch_env, XCEL_PORT=str(second_port)),
                            capture_output=True, text=True, timeout=TIMEOUT)
    check(second.returncode == 1, "同じブックの 2 台目が 1 で終わらない: %s" % second.returncode)
    check(str(first_port) in second.stderr, "2 台目の断りに 1 台目のポートが無い: %s" % second.stderr)
    check(not os.path.exists(os.path.join(servers, str(second_port))), "起動を断った 2 台目の記録が残る")
    check(read_source() == "server", "2 台目を断った後に 1 台目を読めない")
    first.terminate()
    first.wait(timeout=TIMEOUT)



def started_together(work, book):
    """12. 2 台を同時に起動する。同じブックなら 1 台だけが立つ（ブックのロック）。トークンの無い HOME で違うブックを
    開くと、両方が同じトークンで答える（置き換えない rename でトークンを置く）。隙は数ミリ秒なので、何回か繰り返す。"""
    other = os.path.join(os.path.dirname(book), "together.xlsx")
    shutil.copy(book, other)
    for i in range(10):
        for books, want in (([book, book], 1), ([book, other], 2)):
            # どちらの場面も、トークンの無い HOME から始める
            home = os.path.join(work, "together-%d-%d" % (i, want))
            os.makedirs(home)
            env = {k: v for k, v in os.environ.items() if k != "XCEL_PORT"}
            env["HOME"] = home
            ports = [free_port(), free_port()]
            procs = [subprocess.Popen([SERVE, b], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                      env=dict(env, XCEL_PORT=str(p))) for b, p in zip(books, ports)]
            try:
                up = [p for p, proc in zip(ports, procs) if "#k=" in proc.stdout.readline().decode()]
                check(len(up) == want, "%d 回目: %s を同時に起動して立ったのが %d 台（%d 台のはず）"
                      % (i, "同じブック" if want == 1 else "違うブック", len(up), want))
                with open(os.path.join(home, ".cache", "xcel", "token")) as f:
                    token = f.read().strip()
                for p in up:
                    try:
                        Server(p, token).call("GET", "/api/book")
                    except urllib.error.HTTPError as e:
                        raise Failed("%d 回目: 同時に起動したサーバーが、置いたトークンに %d を返す" % (i, e.code))
            finally:
                for proc in procs:
                    if proc.poll() is None:
                        proc.terminate()
                    proc.wait(timeout=TIMEOUT)


def channels_all(home, book, ch_env, cli, procs):
    """11. xcel channels は、XCEL_PORT に依らず記録の全部のサーバーに聞き、答えないサーバーには error を付けて返す。"""
    servers = os.path.join(home, ".cache", "xcel", "servers")
    other = os.path.join(os.path.dirname(book), "other2.xlsx")
    shutil.copy(book, other)
    ports = sorted([free_port(), free_port()])
    started = []
    for port, b in zip(ports, (book, other)):
        p = start_serve([b], dict(ch_env, XCEL_PORT=str(port)))
        procs.append(p)
        started.append(p)
    # 受けるだけで答えないサーバー。記録の PID は生きているこのプロセス
    silent = socket.socket()
    silent.bind(("127.0.0.1", 0))
    silent.listen(8)
    silent_port = silent.getsockname()[1]
    record = os.path.join(servers, str(silent_port))
    with open(record, "w") as f:
        json.dump({"pid": os.getpid(), "book": os.path.join(os.path.dirname(book), "silent.xlsx")}, f)
    try:
        t0 = time.time()
        code, out = cli(["channels"], dict(ch_env, XCEL_PORT=str(free_port())))
        took = time.time() - t0
        check(code == 0, "答えないサーバーがあると xcel channels が 0 で終わらない: %s" % out)
        j = json.loads(out)
        got = {s["port"]: s for s in j["servers"]}
        for port in ports:
            check(port in got and "error" not in got[port], "動いているサーバー %d の答えが無い: %s" % (port, out))
        check(silent_port in got and "error" in got[silent_port], "答えないサーバーに error が無い: %s" % out)
        check([s["port"] for s in j["servers"]] == sorted(got), "servers がポートの順でない: %s" % out)
        check(isinstance(j["channels"], list), "channels が一覧でない: %s" % out)
        check(took < TIMEOUT, "答えないサーバーで %.1f 秒待った" % took)
    finally:
        os.remove(record)
        silent.close()
        for p in started:
            p.terminate()
            p.wait(timeout=TIMEOUT)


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
    work = tempfile.mkdtemp()
    try:
        run(work)
    except Failed as e:
        print("失敗: %s" % e, file=sys.stderr)
        return 1
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("ok: initialize、initialized の後の届け先、送る→知らせ、道具の無い宣言、xcel reply と xcel resolve→SSE の comment、返事待ちの解決→知らせ、つないだときの送り直し、終わり、読めない SSE の件の後も届く、後から起動したサーバーにつなぐ、SIGTERM で記録を消す、XCEL_PORT の無い CLI が記録のブックでつなぎ残った記録を取り違えない、同じブックの 2 台目を断る、rename-book、xcel channels が全部のサーバーに聞き答えないサーバーに error を付ける、同時に起動した同じブックの 2 台目を断りトークンを食い違わせない")
    return 0


if __name__ == "__main__":
    sys.exit(main())
