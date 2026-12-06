///|
/// エンジニアリングの関数の Microsoft の文書の例（2026-12-06 に読んだ）。
test "進数の変換、DELTA、GESTEP、誤差関数: 文書の例" {
  check_table(
    [
      ("BIN2DEC(1100100)", n(100.0)),
      ("BIN2DEC(1111111111)", n(-1.0)),
      ("BIN2HEX(11111011,4)", t("00FB")),
      ("BIN2HEX(1110)", t("E")),
      ("BIN2HEX(1111111111)", t("FFFFFFFFFF")),
      ("BIN2OCT(1001,3)", t("011")),
      ("BIN2OCT(1100100)", t("144")),
      ("BIN2OCT(1111111111)", t("7777777777")),
      ("DEC2BIN(9,4)", t("1001")),
      ("DEC2BIN(-100)", t("1110011100")),
      ("DEC2HEX(100,4)", t("0064")),
      ("DEC2HEX(-54)", t("FFFFFFFFCA")),
      ("DEC2HEX(28)", t("1C")),
      ("DEC2HEX(64,1)", err(Num)),
      ("DEC2OCT(58,3)", t("072")),
      ("DEC2OCT(-100)", t("7777777634")),
      ("HEX2BIN(\"F\",8)", t("00001111")),
      ("HEX2BIN(\"B7\")", t("10110111")),
      ("HEX2BIN(\"FFFFFFFFFF\")", t("1111111111")),
      ("HEX2DEC(\"A5\")", n(165.0)),
      ("HEX2DEC(\"FFFFFFFF5B\")", n(-165.0)),
      ("HEX2DEC(\"3DA408B9\")", n(1034160313.0)),
      ("HEX2OCT(\"F\",3)", t("017")),
      ("HEX2OCT(\"3B4E\")", t("35516")),
      ("HEX2OCT(\"FFFFFFFF00\")", t("7777777400")),
      ("OCT2BIN(3,3)", t("011")),
      ("OCT2BIN(7777777000)", t("1000000000")),
      ("OCT2DEC(54)", n(44.0)),
      ("OCT2DEC(7777777533)", n(-165.0)),
      ("OCT2HEX(100,4)", t("0040")),
      ("OCT2HEX(7777777533)", t("FFFFFFFF5B")),
      ("DELTA(5,4)", n(0.0)),
      ("DELTA(5,5)", n(1.0)),
      ("DELTA(0.5,0)", n(0.0)),
      ("GESTEP(5,4)", n(1.0)),
      ("GESTEP(5,5)", n(1.0)),
      ("GESTEP(-4,-5)", n(1.0)),
      ("GESTEP(-1)", n(0.0)),
      ("ROUND(ERF(0.745),8)", n(0.70792892)),
      ("ROUND(ERF(1),8)", n(0.84270079)),
      ("ROUND(ERF.PRECISE(0.745),8)", n(0.70792892)),
      ("ROUND(ERF.PRECISE(1),8)", n(0.84270079)),
      ("ROUND(ERFC(1),8)", n(0.15729921)),
      ("ROUND(ERFC.PRECISE(1),8)", n(0.15729921)),
    ],
    env_of([]),
  )
}

///|
/// 文書の Remarks に書かれたエラーの条件と、境目の値。
test "進数の変換、DELTA、GESTEP、誤差関数: エラーと境目" {
  check_table(
    [
      ("BIN2DEC(12)", err(Num)),
      ("BIN2DEC(\"11111111111\")", err(Num)),
      ("BIN2DEC(\"0111111111\")", n(511.0)),
      ("BIN2DEC(\"1000000000\")", n(-512.0)),
      ("HEX2DEC(\"ff\")", n(255.0)),
      ("HEX2DEC(\"G\")", err(Num)),
      ("DEC2BIN(-513)", err(Num)),
      ("DEC2BIN(512)", err(Num)),
      ("DEC2BIN(511)", t("111111111")),
      ("DEC2BIN(-512)", t("1000000000")),
      ("DEC2BIN(9.9)", t("1001")),
      ("DEC2BIN(9,0)", err(Num)),
      ("DEC2BIN(9,-1)", err(Num)),
      ("DEC2BIN(9,\"a\")", err(Value)),
      ("DEC2BIN(9,4.9)", t("1001")),
      ("DEC2BIN(-1,3)", t("1111111111")),
      ("DEC2BIN(\"x\")", err(Value)),
      ("DEC2OCT(536870912)", err(Num)),
      ("DEC2HEX(549755813887)", t("7FFFFFFFFF")),
      ("DEC2HEX(549755813888)", err(Num)),
      ("HEX2BIN(\"200\")", err(Num)),
      ("HEX2BIN(\"FFFFFFFDFF\")", err(Num)),
      ("HEX2BIN(\"FFFFFFFE00\")", t("1000000000")),
      ("HEX2OCT(\"20000000\")", err(Num)),
      ("OCT2BIN(1000)", err(Num)),
      ("BIN2HEX(1,-1)", err(Num)),
      ("DELTA(\"a\")", err(Value)),
      ("GESTEP(1,\"a\")", err(Value)),
      ("ERF(1,1)", n(0.0)),
      ("ROUND(ERF(-1),8)", n(-0.84270079)),
      ("ROUND(ERF(0,1)-ERF(1),12)", n(0.0)),
      ("ERFC(0)", n(1.0)),
      ("ROUND(ERFC(-1),8)", n(1.84270079)),
      ("ERFC(20)>0", b(true)),
      // 裾の値も桁を落とさない（参照の値は erfc と Φ の定義から計算した値）
      ("ROUND(ERFC(5)/1.5374597944280349E-12,12)", n(1.0)),
      ("ROUND(ERFC(2),15)", n(0.004677734981047)),
      ("ROUND(NORM.S.DIST(-6,TRUE)/9.8658764503769814E-10,12)", n(1.0)),
      ("ROUND(NORM.S.DIST(1.96,TRUE),12)", n(0.975002104852)),
      ("ERF(\"a\")", err(Value)),
    ],
    env_of([]),
  )
}

///|
/// CONVERT の文書の例と Remarks（2026-12-06 に読んだ）。
/// 文書は CONVERT(6,"gal","l") を 22.71741274 と書くが、Excel が保存した CONVERT の値は 1 ガロンを米国のガロン
/// （231 立方インチ = 3.785411784 l）で変換しているので、定義どおりの値で確かめる
test "CONVERT" {
  check_table(
    [
      ("ROUND(CONVERT(1,\"lbm\",\"kg\"),7)", n(0.4535924)),
      ("ROUND(CONVERT(68,\"F\",\"C\"),10)", n(20.0)),
      ("CONVERT(2.5,\"ft\",\"sec\")", err(NA)),
      ("ROUND(CONVERT(CONVERT(100,\"ft\",\"m\"),\"ft\",\"m\"),6)", n(9.290304)),
      ("ROUND(CONVERT(6,\"C\",\"F\"),10)", n(42.8)),
      ("ROUND(CONVERT(6,\"tsp\",\"tbs\"),10)", n(2.0)),
      ("ROUND(CONVERT(6,\"gal\",\"l\"),9)", n(22.712470704)),
      ("ROUND(CONVERT(6,\"mi\",\"km\"),6)", n(9.656064)),
      ("ROUND(CONVERT(6,\"km\",\"mi\"),9)", n(3.728227153)),
      ("ROUND(CONVERT(6,\"in\",\"ft\"),10)", n(0.5)),
      ("ROUND(CONVERT(6,\"cm\",\"in\"),9)", n(2.362204724)),
      // 大文字小文字を区別する。単位が無いか、分類が違えば #N/A
      ("CONVERT(1,\"LBM\",\"kg\")", err(NA)),
      ("CONVERT(1,\"m\",\"g\")", err(NA)),
      ("CONVERT(1,\"xyz\",\"m\")", err(NA)),
      ("CONVERT(\"a\",\"m\",\"ft\")", err(Value)),
      // 接頭辞
      ("CONVERT(1,\"km\",\"m\")", n(1000.0)),
      ("CONVERT(1,\"dam\",\"m\")", n(10.0)),
      ("ROUND(CONVERT(1,\"km2\",\"m2\"),6)", n(1000000.0)),
      ("ROUND(CONVERT(1,\"km^2\",\"m^2\"),6)", n(1000000.0)),
      ("ROUND(CONVERT(1,\"cm3\",\"ml\"),10)", n(1.0)),
      ("CONVERT(1,\"kibyte\",\"bit\")", n(8192.0)),
      ("CONVERT(1,\"Gbyte\",\"Mbyte\")", n(1000.0)),
      ("CONVERT(1,\"kift\",\"ft\")", err(NA)),
      ("CONVERT(1,\"kft\",\"ft\")", err(NA)),
      ("CONVERT(1,\"mK\",\"K\")", n(0.001)),
      // 温度
      ("ROUND(CONVERT(0,\"C\",\"K\"),10)", n(273.15)),
      ("ROUND(CONVERT(100,\"cel\",\"fah\"),10)", n(212.0)),
      ("ROUND(CONVERT(0,\"Reau\",\"C\"),10)", n(0.0)),
      ("ROUND(CONVERT(491.67,\"Rank\",\"F\"),10)", n(32.0)),
      // 分類ごとの代表
      ("ROUND(CONVERT(1,\"hr\",\"mn\"),10)", n(60.0)),
      ("ROUND(CONVERT(1,\"atm\",\"Pa\"),6)", n(101325.0)),
      ("ROUND(CONVERT(1,\"lbf\",\"N\"),10)", n(4.4482216153)),
      ("ROUND(CONVERT(1,\"cal\",\"J\"),10)", n(4.1868)),
      ("ROUND(CONVERT(1,\"HP\",\"W\"),6)", n(745.699872)),
      ("ROUND(CONVERT(1,\"T\",\"ga\"),6)", n(10000.0)),
      ("ROUND(CONVERT(1,\"ha\",\"m2\"),6)", n(10000.0)),
      ("ROUND(CONVERT(1,\"kn\",\"m/h\"),6)", n(1852.0)),
      ("ROUND(CONVERT(1,\"byte\",\"bit\"),6)", n(8.0)),
      // 定義の改まった定数は、Excel の持つ古い値（u と eV は CODATA 2006、mmHg は 133.322 Pa、parsec は 3.0856775812815531e16 m）
      ("ROUND(CONVERT(1,\"u\",\"g\")*1E24,12)", n(1.660538782)),
      ("ROUND(CONVERT(1,\"eV\",\"J\")*1E19,12)", n(1.602176487)),
      ("ROUND(CONVERT(760,\"mmHg\",\"Pa\"),8)", n(101324.72)),
      ("ROUND(CONVERT(1,\"pc\",\"m\")/1E16,12)", n(3.085677581282)),
      // 接頭辞を付けられる単位は、Excel が保存した値に合わせる。uk_pt と mph は付けられ、ly2 と ly3 は付けられない
      ("ROUND(CONVERT(8,\"kuk_pt\",\"l\"),8)", n(4546.09)),
      ("ROUND(CONVERT(1,\"kmph\",\"m/h\"),6)", n(1609344.0)),
      ("CONVERT(1,\"kly2\",\"m2\")", err(NA)),
      ("CONVERT(1,\"kly^3\",\"m3\")", err(NA)),
      // 2 通りに読める名前は、相手の単位の分類で決める。pc はパーセクとピコカロリー
      ("ROUND(CONVERT(1,\"pc\",\"J\")*1E12,10)", n(4.184)),
      ("ROUND(CONVERT(1,\"pc\",\"ly\"),6)", n(3.261564)),
    ],
    env_of([]),
  )
}

///|
/// 根拠は engineering.mbt の BIT 系の文書（2026-12-06 に読んだ）。
test "BIT 系: 文書の例とエラー" {
  check_table(
    [
      ("BITAND(1,5)", n(1.0)),
      ("BITAND(13,25)", n(9.0)),
      ("BITOR(23,10)", n(31.0)),
      ("BITXOR(5,3)", n(6.0)),
      ("BITLSHIFT(4,2)", n(16.0)),
      ("BITRSHIFT(13,2)", n(3.0)),
      // 負の shift_amount は逆の向き
      ("BITLSHIFT(13,-2)", n(3.0)),
      ("BITRSHIFT(4,-2)", n(16.0)),
      // 境目: (2^48)-1 は受け、2^48 は #NUM!。shift の絶対値は 53 まで
      ("BITAND(281474976710655,1)", n(1.0)),
      ("BITOR(281474976710656,1)", err(Num)),
      ("BITXOR(-1,1)", err(Num)),
      ("BITAND(1.5,1)", err(Num)),
      ("BITLSHIFT(1,53)", n(9007199254740992.0)),
      ("BITLSHIFT(1,54)", err(Num)),
      ("BITRSHIFT(1,-54)", err(Num)),
      // shift_amount の小数は 0 の側へ切り捨てる（Excel が保存した値）
      ("BITRSHIFT(8,1.5)", n(4.0)),
      ("BITLSHIFT(8,-1.5)", n(4.0)),
      ("BITAND(\"a\",1)", err(Value)),
      ("BITLSHIFT(1)", err(Value)),
    ],
    env_of([]),
  )
}

///|
/// 数でない値のセル。GCD と LCM は 1 つのセルの参照が空、文字、論理値なら #VALUE!、進数の変換は論理値なら #VALUE!。
test "数でない値のセルを渡した GCD、LCM、進数の変換" {
  check_table(
    [
      ("GCD(A1)", err(Value)),
      ("GCD(A2)", err(Value)),
      ("LCM(4,A3)", err(Value)),
      ("GCD(A4)", err(Div0)),
      ("GCD(A5,6)", n(3.0)),
      ("GCD(A1:A3,A5)", n(9.0)),
      ("BIN2DEC(A3)", err(Value)),
      ("HEX2OCT(A3)", err(Value)),
      ("BIN2DEC(A1)", n(0.0)),
    ],
    env_of([
      ("A2", t("x")),
      ("A3", @core.Value::Bool(true)),
      ("A4", err(Div0)),
      ("A5", n(9.0)),
    ]),
  )
}
