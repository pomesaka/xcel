///|
/// サーバーのブックの版と、最後に保存した版。版はブックを変える書き込みのたびに 1 つ上がり、下がらない。
/// 欄はパッケージの外から読めるが書けない。版を上げるのは Version::bump だけで、上げた証の Bumped もそこでしか作れない。
/// WHY 別のパッケージに置く: MoonBit の pub struct は、外のパッケージから欄を書けず、値も組めない。同じパッケージに
/// 置くと、口のどこからでも版を書き換えられ、型検査で止まらない（MoonBit 1.0.0-rc1、2026-12 に確認）。
/// WHY native 専用にしない: 止まることを確かめる panic のテストは js でしか効かない。native の API も使わない。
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
/// 書き手が読んだ版（base）を確かめた証。Version::admit だけが作る。版を上げる（bump）にはこれが要るので、
/// base を確かめずにブックを変える口は型検査で落ちる。
pub struct Fresh {
  /// 確かめたときの今の版
  at : Int32
}

///|
/// base を確かめて断る理由。
#derive(Eq, Debug)
pub(all) enum StaleBase {
  /// base が今の版 now より新しい（読んでいない版を名乗る）
  TooNew(base~ : Int32, now~ : Int32)
  /// base の後に番地のずれる編集があり、番地が読んだときと違う並び
  Shifted(base~ : Int32)
}

///|
/// 書き手が読んだ版 base を確かめ、受けるなら証を返す。base が無ければ確かめることが無いので受ける。
/// same_layout は、base のときの番地の並びが今と同じか。並びの記録はサーバー（Edits）が持つので渡す。
/// 呼ぶのは Edits::admit だけ（scripts/lint.sh の rule_admit）。偽の same_layout を渡すと、ずれた番地の書き込みが通るため。
pub fn Version::admit(
  self : Version,
  base : Int32?,
  same_layout~ : (Int32) -> Bool,
) -> Result[Fresh, StaleBase] {
  match base {
    Some(b) if b > self.now => Err(TooNew(base=b, now=self.now))
    Some(b) if !same_layout(b) => Err(Shifted(base=b))
    _ => Ok({ at: self.now, })
  }
}

///|
/// 版を 1 つ上げ、上げた証を返す。fresh はこの書き込みの base を確かめた証。
/// 確かめた後にほかの書き込みが版を上げていたら（証を取り違えた）、確かめが今の版に当たらないので止める。
/// WHY 止まっても届かない: 口は同期の関数で、admit_body から bump までの間にほかの書き込みは走らない。止まるのは、証を
/// 持ち越すか、口の途中に await を入れたとき。口を async にするときは、ここを断りの返事に変える
pub fn Version::bump(self : Version, fresh : Fresh) -> Bumped {
  guard fresh.at == self.now else {
    abort(
      "版を確かめた後（\{fresh.at}）に、ほかの書き込みが版を上げた（\{self.now}）",
    )
  }
  self.now = self.now + 1
  { version: self.now, }
}

///|
/// changed なら版を 1 つ上げて証を返し、そうでなければ何もせず None。変えたかが書き込みの後で決まる口が使う。
pub fn Version::bump_if(
  self : Version,
  fresh : Fresh,
  changed : Bool,
) -> Bumped? {
  if changed {
    Some(self.bump(fresh))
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
