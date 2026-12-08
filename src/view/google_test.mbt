///|
test "google_original は Google の書き出しの包みから元の式を導く" {
  let cases : Array[(String, @view.GoogleOriginal?)] = [
    (
      "IFERROR(__xludf.DUMMYFUNCTION(\"=GOOGLEFINANCE(\"\"X\"\")\"),5)",
      Some(Formula("GOOGLEFINANCE(\"X\")")),
    ),
    // 画面の綴り（接頭辞なし）でも同じ
    ("IFERROR(DUMMYFUNCTION(\"=FOO(A1)\"),\"a\")", Some(Formula("FOO(A1)"))),
    (
      "IFERROR(__xludf.DUMMYFUNCTION(\"\"\"COMPUTED_VALUE\"\"\"),3)",
      Some(ArrayPart),
    ),
    ("IFERROR(__xludf.DUMMYFUNCTION(\"x\"),1)", Some(Formula("x"))),
    // 包みでない式
    ("IFERROR(A1,0)", None),
    ("__xludf.DUMMYFUNCTION(\"=FOO()\")", None),
    ("IFERROR(__xludf.DUMMYFUNCTION(A1),1)", None),
    ("SUM(", None),
  ]
  for c in cases {
    assert_eq(@view.google_original(c.0), c.1, msg=c.0)
  }
}

///|
test "GoogleOriginal: to_json で書いた欄を of_json が同じ値に読む" {
  let cases : Array[@view.GoogleOriginal] = [Formula("FOO(A1)"), ArrayPart]
  for g in cases {
    assert_eq(@view.GoogleOriginal::of_json(g.to_json()), Some(g))
  }
  assert_eq(@view.GoogleOriginal::of_json({ "x": 1 }), None)
}
