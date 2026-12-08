///|
/// サーバーのブックの版と、最後に保存した版。版はブックを変える書き込みのたびに 1 つ上がり、下がらない。
/// 欄はパッケージの外から読めるが書けない。版を上げるのは Version::bump だけで、上げた証の Bumped もそこでしか作れない。
/// WHY 別のパッケージに置く: MoonBit の pub struct は、外のパッケージから欄を書けず、値も組めない。同じパッケージに
/// 置くと、口のどこからでも版を書き換えられ、型検査で止まらない（MoonBit 1.0.0-rc1、2026-12 に確認）。
pub struct Version {
  /// 今の版。開いた直後は 0
  mut now : Int32
  /// 最後に保存が通ったときの版。開いた直後は 0（開いたファイルと同じ）。画面は now と違えば「保存していない」とする
  mut saved : Int32
}

///|
/// 版を 1 つ上げた証。Version::bump だけが作る。書き込みの口は、ブックを変えたと返すのにこれが要る（Outcome::Changed）。
pub struct Bumped {
  /// 上げた後の版
  version : Int32
}

///|
pub fn Version::new() -> Version {
  { now: 0, saved: 0, }
}

///|
/// 版を 1 つ上げ、上げた証を返す。
pub fn Version::bump(self : Version) -> Bumped {
  self.now = self.now + 1
  { version: self.now, }
}

///|
/// changed なら版を 1 つ上げて証を返し、そうでなければ何もせず None。変えたかが書き込みの後で決まる口が使う。
pub fn Version::bump_if(self : Version, changed : Bool) -> Bumped? {
  if changed {
    Some(self.bump())
  } else {
    None
  }
}

///|
/// 次に上げる版。apply_set 専用で、書き込みを記録する版を先に決め、後で bump_if で上げる。
pub fn Version::next(self : Version) -> Int32 {
  self.now + 1
}

///|
/// 保存を始めたときの版の控え。Version::saving だけが作る。
pub struct Saving {
  /// 書くバイト列に入れた版
  version : Int32
}

///|
/// 保存を始める。書くバイト列を作った時点の版を控える（書くのを待つ間に別の書き込みが通っても、それはファイルに入らない）。
pub fn Version::saving(self : Version) -> Saving {
  { version: self.now, }
}

///|
/// 保存が通った。saving は保存を始めたときの控え（保存の間にほかの書き込みがあれば、now より古い）。
pub fn Version::saved_at(self : Version, saving : Saving) -> Unit {
  self.saved = saving.version
}
