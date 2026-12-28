///|
test "parse_shot: 引数" {
  let usage = "usage: xcel shot <book> [--sheet S] [--range A1:I30] [--scale 1-4] --out <out.png>"
  let ok = fn(
    sheet : String?,
    range : String?,
    scale : Int32,
  ) -> Result[ShotCommand, String] {
    Ok({ path: "b.xlsx", sheet, range, scale, out: "a.png", })
  }
  let cases : Array[(Array[String], Result[ShotCommand, String])] = [
    (["b.xlsx", "--out", "a.png"], ok(None, None, 2)),
    (
      [
        "b.xlsx", "--sheet", "S", "--range", "B2:A1", "--scale", "4", "--out=a.png",
      ],
      ok(Some("S"), Some("A1:B2"), 4),
    ),
    (["b.xlsx", "--scale", "1", "--out", "a.png"], ok(None, None, 1)),
    (
      ["b.xlsx", "--scale", "0", "--out", "a.png"],
      Err("bad --scale 0: 1 から 4 の整数"),
    ),
    (
      ["b.xlsx", "--scale", "5", "--out", "a.png"],
      Err("bad --scale 5: 1 から 4 の整数"),
    ),
    (
      ["b.xlsx", "--scale", "2.5", "--out", "a.png"],
      Err("bad --scale 2.5: 1 から 4 の整数"),
    ),
    (["b.xlsx", "--range", "ZZ", "--out", "a.png"], Err("bad --range ZZ")),
    (["b.xlsx"], Err("--out <out.png> が要る。" + usage)),
    (["b.xlsx", "c.xlsx", "--out", "a.png"], Err(usage)),
    (["b.xlsx", "--x", "--out", "a.png"], Err("unknown flag --x")),
  ]
  for c in cases {
    let got : Result[ShotCommand, String] = Ok(parse_shot(c.0)) catch {
      UsageError(m) => Err(m)
    }
    assert_eq(got, c.1)
  }
}

///|
test "chrome_candidates: XCEL_CHROME だけか、既定の置き場と PATH の順" {
  // XCEL_CHROME があれば、それだけ（無いパスでもほかの Chrome へ進まない）
  assert_eq(chrome_candidates(Some("/x/chrome"), ["/usr/bin"]), ["/x/chrome"])
  let got = chrome_candidates(None, ["/a", "", "/b"])
  assert_eq(
    got[0],
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  )
  let in_path = got.filter(p => p.has_prefix("/a/") || p.has_prefix("/b/"))
  // 名前の順が先で、同じ名前の中は PATH の順。空のフォルダは飛ばす
  assert_eq(in_path[:4].to_owned(), [
    "/a/google-chrome", "/b/google-chrome", "/a/google-chrome-stable", "/b/google-chrome-stable",
  ])
  assert_false(got.iter().any(p => p.has_prefix("/google")))
  // 空の XCEL_CHROME は無いのと同じ
  assert_eq(
    chrome_candidates(Some(""), ["/a"]),
    chrome_candidates(None, ["/a"]),
  )
}

///|
test "chrome_args: 撮影のページの URL と使い捨てのプロファイル。トークンは入らない" {
  let url = shot_url("http://127.0.0.1:4848", "abc")
  assert_eq(url, "http://127.0.0.1:4848/shot#t=abc")
  let args = chrome_args("/home/u/.cache/xcel/shot-12", url)
  assert_true(args.contains("--headless=new"))
  assert_true(args.contains("--user-data-dir=/home/u/.cache/xcel/shot-12"))
  assert_eq(args[args.length() - 1], url)
}

///|
test "shot_wait_result: 待った結果ごとに、PNG か理由を区別した断り" {
  let cases : Array[(ShotWait, Result[String, String])] = [
    (Got(Png("iVBO")), Ok("iVBO")),
    (
      Got(Failed("塊を読めない")),
      Err("撮影のページが描けなかった: 塊を読めない"),
    ),
    (
      ChromeExited(3, "bad flag"),
      Err("Chrome が撮る前に終わった（終了コード 3）: bad flag"),
    ),
    (
      ChromeExited(1, ""),
      Err("Chrome が撮る前に終わった（終了コード 1）"),
    ),
    (
      Gone,
      Err(
        "撮影の印が消えていた（xcel-serve を起動し直したか、期限が過ぎた）。もう一度打つ",
      ),
    ),
    (
      TimedOut,
      Err(
        "30 秒待っても撮影のページから結果が届かない。xcel-serve の画面（/）を開けるかを確かめる",
      ),
    ),
  ]
  for c in cases {
    assert_eq(shot_wait_result(c.0), c.1, msg=@debug.to_string(c.0))
  }
}

///|
test "text_tail: 末尾の n 字を、行の頭から" {
  let cases : Array[(String, Int32, String)] = [
    ("short\n", 10, "short"),
    ("line1\nline2\nline3", 8, "line3"),
    ("abcdefghij", 4, "ghij"),
    ("abcd", 4, "abcd"),
  ]
  for c in cases {
    assert_eq(text_tail(c.0, c.1), c.2, msg=c.0)
  }
}

///|
test "base64_decode: 戻す" {
  let cases : Array[(String, Bytes?)] = [
    ("", Some(b"")),
    ("YQ==", Some(b"a")),
    ("YWI=", Some(b"ab")),
    ("YWJj", Some(b"abc")),
    ("iVBORw0KGgo=", Some(b"\x89PNG\r\n\x1a\n")),
    ("YW!j", None),
  ]
  for c in cases {
    assert_eq(base64_decode(c.0), c.1, msg=c.0)
  }
}

///|
test "shot_wait_step: 1 回聞いた結果と Chrome の終了から、待ちを終えるか" {
  let cases : Array[(String, @view.ShotPoll, Int32?, ShotWait?)] = [
    ("まだで Chrome も動いている", Pending, None, None),
    (
      "まだで Chrome が終わった",
      Pending,
      Some(3),
      Some(ChromeExited(3, "末尾")),
    ),
    ("届いた", Finished(Png("b")), None, Some(Got(Png("b")))),
    (
      "Chrome が終わった後でも、届いた結果を使う",
      Finished(Png("b")),
      Some(0),
      Some(Got(Png("b"))),
    ),
    (
      "ページの失敗",
      Finished(Failed("m")),
      Some(1),
      Some(Got(Failed("m"))),
    ),
    ("印が消えた", Gone, None, Some(Gone)),
  ]
  for c in cases {
    assert_eq(shot_wait_step(c.1, c.2, "末尾"), c.3, msg=c.0)
  }
}

///|
test "chrome_missing: XCEL_CHROME の有無で文を分ける" {
  assert_eq(
    chrome_missing(Some("/x/chrome")),
    "XCEL_CHROME の /x/chrome を実行できない。Chrome か Chromium の実行ファイルのパスを入れる",
  )
  for env in [None, Some("")] {
    assert_eq(
      chrome_missing(env),
      "Chrome が見つからない。XCEL_CHROME に Chrome か Chromium の実行ファイルのパスを入れる",
    )
  }
}

///|
// 偽の消す関数と待つ関数は、remove_profile の引数の型に合わせて async にする（中で待たない）
#warnings("-unused_async")
async test "remove_profile: 消せるまで間を置いて試し直し、最初の失敗から上限を過ぎたら理由の文を返す" {
  // 上限までに待てる回数
  let tries = profile_remove_ms / profile_remove_poll_ms
  // (説明, 消せるまでに失敗する回数, 消せたか, 待った回数)
  let cases : Array[(String, Int32, Bool, Int32)] = [
    ("1 回目で消せる", 0, true, 0),
    ("2 回失敗してから消せる", 2, true, 2),
    ("上限ちょうどで消せる", tries, true, tries),
    ("上限を過ぎても消せない", tries + 1, false, tries),
  ]
  for c in cases {
    let mut failed = 0
    let mut waited = 0
    let remove = async fn(_p : String) -> Unit {
      if failed < c.1 {
        failed += 1
        raise UsageError("Directory not empty")
      }
    }
    let wait = async fn(ms : Int32) -> Unit noraise {
      assert_eq(ms, profile_remove_poll_ms) catch {
        _ => ()
      }
      waited += 1
    }
    let left = remove_profile("/h/.cache/xcel/shot-1", remove~, wait~)
    assert_eq(left is None, c.2, msg=c.0)
    assert_eq(waited, c.3, msg=c.0)
    // 本物の誤りの文を写すかは、shot-e2e の 1c が見る
    if left is Some(m) {
      assert_true(m.contains("/h/.cache/xcel/shot-1"), msg=c.0)
    }
  }
}

///|
test "with_left_profile: 元の理由を前に残し、消せなかった profile を後ろに添える" {
  let left = left_profile_message("/h/.cache/xcel/shot-1", "not empty")
  let cases : Array[(Error, String?, String)] = [
    (UsageError("ページの失敗"), None, "ページの失敗"),
    (
      UsageError("ページの失敗"),
      Some(left),
      "ページの失敗。" + left,
    ),
  ]
  for c in cases {
    let got = match with_left_profile(c.0, c.1) {
      UsageError(m) => m
      other => "\{other}"
    }
    assert_eq(got, c.2)
  }
}
