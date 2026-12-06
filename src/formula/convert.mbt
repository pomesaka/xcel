///|
/// CONVERT(number, from_unit, to_unit) の単位の表と変換。
/// 単位の名前と分類は CONVERT の文書の表
/// （https://support.microsoft.com/en-us/office/convert-function-d785bef1-808e-4aac-bdcd-666c810f9af2）、
/// 大きさは単位の定義（国際ヤード・ポンド、SI の定義定数、米国の慣用単位）から、分類ごとの基準の単位で書いた。
/// 定義の改まった物理定数（u、eV、parsec）と mmHg は、Excel が保存した CONVERT の値に合わせて古い値を持つ。
/// 接頭辞を付けられるかも、Excel が保存した値（単位ごとに 21 の接頭辞を付けて変換した表）で決めた

///|
#derive(Eq)
priv enum UnitKind {
  Mass
  Distance
  Time
  Pressure
  Force
  Energy
  Power
  Magnetism
  Temperature
  Volume
  Surface
  Information
  Speed
}

///|
/// 単位。size は分類の基準の単位（g、m、s、Pa、N、J、W、T、K、m3、m2、bit、m/s）でいくつか。
/// dim は接頭辞を何乗するか（m2 は 2、m3 は 3、ほかは 1）。prefix は 10 進の接頭辞を付けられるか。
priv struct MeasureUnit {
  names : Array[String]
  kind : UnitKind
  size : Double
  dim : Int32
  prefix : Bool
}

///|
fn unit(
  names : Array[String],
  kind : UnitKind,
  size : Double,
  prefix~ : Bool = false,
  dim~ : Int32 = 1,
) -> MeasureUnit {
  { names, kind, size, dim, prefix, }
}

///|
const LBM_G : Double = 453.59237

///|
const INCH_M : Double = 0.0254

///|
const FOOT_M : Double = 0.3048

///|
const MILE_M : Double = 1609.344

///|
const NMI_M : Double = 1852.0

///|
const STD_GRAVITY : Double = 9.80665

///|
/// 光が 1 ユリウス年（365.25 日）に進む距離（m）。
const LIGHT_YEAR_M : Double = 9460730472580800.0

///|
/// 米国の測量フィート（1200/3937 m）。
let survey_foot_m : Double = 1200.0 / 3937.0

///|
/// 1 パーセク（m）。Excel の値で、天文単位 149597870700 m の 648000/π 倍（3.0856775814913673e16）より
/// 7 桁目から小さい。Excel が保存した CONVERT(1,"parsec","km") の 30856775812815.53 から。
const PARSEC_M : Double = 30856775812815531.0

///|
/// 力のポンド（N）。
let lbf_n : Double = LBM_G / 1000.0 * STD_GRAVITY

///|
/// 機械の馬力（W）。550 フィート・ポンド毎秒。
let horsepower_w : Double = 550.0 * FOOT_M * lbf_n

///|
/// 米国の液量のガロン（m3）。231 立方インチ。
let us_gallon_m3 : Double = 231.0 * INCH_M * INCH_M * INCH_M

///|
/// 英国のガロン（m3）。
const UK_GALLON_M3 : Double = 0.00454609

///|
/// ピカ（活字の 1/6 インチ）とポイント（1/72 インチ）。
let pica_m : Double = INCH_M / 6.0

///|
let point_m : Double = INCH_M / 72.0

///|
/// 単位の表。温度は size を使わず、temperature_to_kelvin で変換する。
let units : Array[MeasureUnit] = [
  // 質量（g）
  unit(["g"], Mass, 1.0, prefix=true),
  unit(["sg"], Mass, lbf_n / FOOT_M * 1000.0),
  unit(["lbm"], Mass, LBM_G),
  unit(["u"], Mass, 1.660538782e-24, prefix=true),
  unit(["ozm"], Mass, LBM_G / 16.0),
  unit(["grain"], Mass, LBM_G / 7000.0),
  unit(["cwt", "shweight"], Mass, LBM_G * 100.0),
  unit(["uk_cwt", "lcwt", "hweight"], Mass, LBM_G * 112.0),
  unit(["stone"], Mass, LBM_G * 14.0),
  unit(["ton"], Mass, LBM_G * 2000.0),
  unit(["uk_ton", "LTON", "brton"], Mass, LBM_G * 2240.0),
  // 距離（m）
  unit(["m"], Distance, 1.0, prefix=true),
  unit(["mi"], Distance, MILE_M),
  unit(["Nmi"], Distance, NMI_M),
  unit(["in"], Distance, INCH_M),
  unit(["ft"], Distance, FOOT_M),
  unit(["yd"], Distance, 3.0 * FOOT_M),
  unit(["ang"], Distance, 1.0e-10, prefix=true),
  unit(["ell"], Distance, 45.0 * INCH_M),
  unit(["ly"], Distance, LIGHT_YEAR_M, prefix=true),
  unit(["parsec", "pc"], Distance, PARSEC_M, prefix=true),
  unit(["Picapt", "Pica"], Distance, point_m),
  unit(["pica"], Distance, pica_m),
  unit(["survey_mi"], Distance, 5280.0 * survey_foot_m),
  // 時間（s）
  unit(["yr"], Time, 365.25 * 86400.0),
  unit(["day", "d"], Time, 86400.0),
  unit(["hr"], Time, 3600.0),
  unit(["mn", "min"], Time, 60.0),
  unit(["sec", "s"], Time, 1.0, prefix=true),
  // 圧力（Pa）
  unit(["Pa", "p"], Pressure, 1.0, prefix=true),
  unit(["atm", "at"], Pressure, 101325.0, prefix=true),
  unit(["mmHg"], Pressure, 133.322, prefix=true),
  unit(["psi"], Pressure, lbf_n / (INCH_M * INCH_M)),
  unit(["Torr"], Pressure, 101325.0 / 760.0),
  // 力（N）
  unit(["N"], Force, 1.0, prefix=true),
  unit(["dyn", "dy"], Force, 1.0e-5, prefix=true),
  unit(["lbf"], Force, lbf_n),
  // エネルギー（J）
  unit(["J"], Energy, 1.0, prefix=true),
  unit(["e"], Energy, 1.0e-7, prefix=true),
  unit(["c"], Energy, 4.184, prefix=true),
  unit(["cal"], Energy, 4.1868, prefix=true),
  unit(["eV", "ev"], Energy, 1.602176487e-19, prefix=true),
  unit(["HPh", "hh"], Energy, horsepower_w * 3600.0),
  unit(["Wh", "wh"], Energy, 3600.0, prefix=true),
  unit(["flb"], Energy, FOOT_M * lbf_n),
  unit(["BTU", "btu"], Energy, 1055.05585262),
  // 仕事率（W）
  unit(["HP", "h"], Power, horsepower_w),
  unit(["PS"], Power, 75.0 * STD_GRAVITY),
  unit(["W", "w"], Power, 1.0, prefix=true),
  // 磁気（T）
  unit(["T"], Magnetism, 1.0, prefix=true),
  unit(["ga"], Magnetism, 1.0e-4, prefix=true),
  // 温度（K。大きさは使わない）
  unit(["C", "cel"], Temperature, 1.0),
  unit(["F", "fah"], Temperature, 1.0),
  unit(["K", "kel"], Temperature, 1.0, prefix=true),
  unit(["Rank"], Temperature, 1.0),
  unit(["Reau"], Temperature, 1.0),
  // 体積（m3）
  unit(["tsp"], Volume, us_gallon_m3 / 768.0),
  unit(["tspm"], Volume, 5.0e-6),
  unit(["tbs"], Volume, us_gallon_m3 / 256.0),
  unit(["oz"], Volume, us_gallon_m3 / 128.0),
  unit(["cup"], Volume, us_gallon_m3 / 16.0),
  unit(["pt", "us_pt"], Volume, us_gallon_m3 / 8.0),
  unit(["uk_pt"], Volume, UK_GALLON_M3 / 8.0, prefix=true),
  unit(["qt"], Volume, us_gallon_m3 / 4.0),
  unit(["uk_qt"], Volume, UK_GALLON_M3 / 4.0),
  unit(["gal"], Volume, us_gallon_m3),
  unit(["uk_gal"], Volume, UK_GALLON_M3),
  unit(["l", "L", "lt"], Volume, 1.0e-3, prefix=true),
  unit(["ang3", "ang^3"], Volume, 1.0e-30, prefix=true, dim=3),
  unit(["barrel"], Volume, 42.0 * us_gallon_m3),
  unit(["bushel"], Volume, 2150.42 * INCH_M * INCH_M * INCH_M),
  unit(["ft3", "ft^3"], Volume, FOOT_M * FOOT_M * FOOT_M),
  unit(["in3", "in^3"], Volume, INCH_M * INCH_M * INCH_M),
  unit(["ly3", "ly^3"], Volume, LIGHT_YEAR_M * LIGHT_YEAR_M * LIGHT_YEAR_M),
  unit(["m3", "m^3"], Volume, 1.0, prefix=true, dim=3),
  unit(["mi3", "mi^3"], Volume, MILE_M * MILE_M * MILE_M),
  unit(["yd3", "yd^3"], Volume, 27.0 * FOOT_M * FOOT_M * FOOT_M),
  unit(["Nmi3", "Nmi^3"], Volume, NMI_M * NMI_M * NMI_M),
  unit(
    ["Picapt3", "Picapt^3", "Pica3", "Pica^3"],
    Volume,
    point_m * point_m * point_m,
  ),
  unit(["GRT", "regton"], Volume, 100.0 * FOOT_M * FOOT_M * FOOT_M),
  unit(["MTON"], Volume, 40.0 * FOOT_M * FOOT_M * FOOT_M),
  // 面積（m2）
  unit(["uk_acre"], Surface, 4840.0 * 9.0 * FOOT_M * FOOT_M),
  unit(["us_acre"], Surface, 43560.0 * survey_foot_m * survey_foot_m),
  unit(["ang2", "ang^2"], Surface, 1.0e-20, prefix=true, dim=2),
  unit(["ar"], Surface, 100.0, prefix=true),
  unit(["ft2", "ft^2"], Surface, FOOT_M * FOOT_M),
  unit(["ha"], Surface, 10000.0),
  unit(["in2", "in^2"], Surface, INCH_M * INCH_M),
  unit(["ly2", "ly^2"], Surface, LIGHT_YEAR_M * LIGHT_YEAR_M),
  unit(["m2", "m^2"], Surface, 1.0, prefix=true, dim=2),
  unit(["Morgen"], Surface, 2500.0),
  unit(["mi2", "mi^2"], Surface, MILE_M * MILE_M),
  unit(["Nmi2", "Nmi^2"], Surface, NMI_M * NMI_M),
  unit(["Picapt2", "Pica2", "Pica^2", "Picapt^2"], Surface, point_m * point_m),
  unit(["yd2", "yd^2"], Surface, 9.0 * FOOT_M * FOOT_M),
  // 情報（bit）
  unit(["bit"], Information, 1.0, prefix=true),
  unit(["byte"], Information, 8.0, prefix=true),
  // 速さ（m/s）
  unit(["admkn"], Speed, 6080.0 * FOOT_M / 3600.0),
  unit(["kn"], Speed, NMI_M / 3600.0),
  unit(["m/h", "m/hr"], Speed, 1.0 / 3600.0, prefix=true),
  unit(["m/s", "m/sec"], Speed, 1.0, prefix=true),
  unit(["mph"], Speed, MILE_M / 3600.0, prefix=true),
]

///|
/// 10 進の接頭辞（文書の表）。2 文字の da を先に試す。
let decimal_prefixes : Array[(String, Double)] = [
  ("da", 1.0e1),
  ("Y", 1.0e24),
  ("Z", 1.0e21),
  ("E", 1.0e18),
  ("P", 1.0e15),
  ("T", 1.0e12),
  ("G", 1.0e9),
  ("M", 1.0e6),
  ("k", 1.0e3),
  ("h", 1.0e2),
  ("e", 1.0e1),
  ("d", 1.0e-1),
  ("c", 1.0e-2),
  ("m", 1.0e-3),
  ("u", 1.0e-6),
  ("n", 1.0e-9),
  ("p", 1.0e-12),
  ("f", 1.0e-15),
  ("a", 1.0e-18),
  ("z", 1.0e-21),
  ("y", 1.0e-24),
]

///|
/// 2 進の接頭辞（文書の表）。情報の単位（bit、byte）にだけ付けられる。
let binary_prefixes : Array[(String, Double)] = [
  ("Yi", 1208925819614629174706176.0),
  ("Zi", 1180591620717411303424.0),
  ("Ei", 1152921504606846976.0),
  ("Pi", 1125899906842624.0),
  ("Ti", 1099511627776.0),
  ("Gi", 1073741824.0),
  ("Mi", 1048576.0),
  ("ki", 1024.0),
]

///|
fn unit_named(name : StringView) -> MeasureUnit? {
  for u in units {
    if u.names.iter().any(n => n[:] == name) {
      return Some(u)
    }
  }
  None
}

///|
/// 単位の名前の読み方を、名前そのもの、2 進の接頭辞、10 進の接頭辞の順に全部並べる。倍率は接頭辞の大きさ。
/// 1 つの名前が 2 通りに読めることがある（"pc" はパーセクとピコカロリー）ので、どれを使うかは相手の単位の分類で決める。
/// 根拠: CONVERT の文書「単位の名前と接頭辞は大文字小文字を区別する。単位が無いか、2 進の接頭辞を付けられない単位なら #N/A」と、
/// Excel が保存した CONVERT(1,"pc","J") の 4.184e-12。
fn parse_unit(name : String) -> Array[(MeasureUnit, Double)] {
  let out = []
  if unit_named(name) is Some(u) {
    out.push((u, 1.0))
  }
  for p in binary_prefixes {
    if name.has_prefix(p.0) &&
      unit_named(name[p.0.length():]) is Some(u) &&
      u.kind == Information {
      out.push((u, p.1))
    }
  }
  for p in decimal_prefixes {
    if name.has_prefix(p.0) &&
      unit_named(name[p.0.length():]) is Some(u) &&
      u.prefix {
      out.push((u, @math.pow(p.1, u.dim.to_double())))
    }
  }
  out
}

///|
/// 温度の単位の値を K にする。
fn temperature_to_kelvin(u : MeasureUnit, x : Double) -> Double {
  match u.names[0] {
    "C" => x + 273.15
    "F" => (x + 459.67) * 5.0 / 9.0
    "Rank" => x * 5.0 / 9.0
    "Reau" => x * 1.25 + 273.15
    _ => x
  }
}

///|
/// K の値を温度の単位の値にする。
fn kelvin_to_temperature(u : MeasureUnit, k : Double) -> Double {
  match u.names[0] {
    "C" => k - 273.15
    "F" => k * 9.0 / 5.0 - 459.67
    "Rank" => k * 9.0 / 5.0
    "Reau" => (k - 273.15) * 0.8
    _ => k
  }
}

///|
/// CONVERT(number, from_unit, to_unit)。
/// 根拠: CONVERT の文書「型が正しくなければ #VALUE!。単位が無いか、分類が違えば #N/A」。
fn fn_convert(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 3)
  let x = num_arg(args, 0, ctx)
  let from = text_arg(args, 1, ctx)
  let to = text_arg(args, 2, ctx)
  let pairs = []
  for f in parse_unit(from) {
    for t in parse_unit(to) {
      if f.0.kind == t.0.kind {
        pairs.push((f, t))
      }
    }
  }
  guard pairs is [((fu, fs), (tu, ts)), ..] else { raise Fail(NA) }
  if fu.kind == Temperature {
    let k = temperature_to_kelvin(fu, x * fs)
    return num(kelvin_to_temperature(tu, k) / ts)
  }
  num(x * (fu.size * fs) / (tu.size * ts))
}
