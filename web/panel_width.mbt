///|
/// 右のパネル（コメントとエージェントの変更の一覧が同じ置き場を使う）の幅。左の境目をドラッグかキーで変える。
/// 覚えるのは人が選んだ幅（好み）だけで、使う幅は窓の幅から毎回導く。窓を狭めても好みは書き換えないので、
/// 広げ直せば元の幅に戻る。好みは localStorage に置き、ブックごとには分けない（ブックの属性でなく人の好みのため）。
/// DOM は dom_panel_width.mbt。窓の幅が 640px 未満ではパネルは下から出るシートになり、幅を使わない（CSS）。

///|
/// パネルの最小の幅。やりとりの見出し（戻る、範囲とシート名、解決にする、閉じる）が切れずに 1 行に並ぶ幅。
/// 280px ではシート名が 1 文字に切れた。320px は境目を入れる前に 1024px 未満の窓で使っていた幅。
let panel_min_px = 320

///|
/// パネルを広げても格子に残す幅。行の見出しと数列が見える幅。
let grid_keep_px = 400

///|
/// キーの 1 回で変える幅。Shift を押すと大きく変える。
let panel_step_px = 16

///|
let panel_big_step_px = 64

///|
/// 窓の幅で決まる、パネルの幅の下限と上限。窓が狭く上限が下限を下回るときは、下限を優先する（格子の方が狭くなる）。
priv struct PanelBounds {
  min : Int32
  max : Int32
}

///|
fn panel_bounds(viewport : Int32) -> PanelBounds {
  {
    min: panel_min_px,
    max: @cmp.maximum(panel_min_px, viewport - grid_keep_px),
  }
}

///|
fn PanelBounds::clamp(self : PanelBounds, w : Int32) -> Int32 {
  @cmp.minimum(self.max, @cmp.maximum(self.min, w))
}

///|
/// 好みが無いときの幅。窓の 45% を、広い窓では 384px、1024px 未満では 320px で止める。
fn default_panel_width(viewport : Int32) -> Int32 {
  let cap = if viewport < 1024 { 320 } else { 384 }
  @cmp.minimum(cap, viewport * 45 / 100)
}

///|
/// 境目に focus があるときのキーで決まる次の幅。境目はパネルの左の辺にあるので、← で広げ、→ で狭める。
/// Home はパネルを最小、End は最大にする（WAI-ARIA APG の Window Splitter。主の pane は aria-controls の先のパネル）。
/// 扱わないキーは None。
fn step_panel_width(
  key : String,
  shift : Bool,
  now : Int32,
  bounds : PanelBounds,
) -> Int32? {
  let step = if shift { panel_big_step_px } else { panel_step_px }
  match key {
    "ArrowLeft" => Some(bounds.clamp(now + step))
    "ArrowRight" => Some(bounds.clamp(now - step))
    "Home" => Some(bounds.min)
    "End" => Some(bounds.max)
    _ => None
  }
}

///|
/// localStorage に置いた好み。正の整数の文字列だけを読み、それ以外（空、壊れた値）は好みが無いとする。
fn parse_panel_pref(s : String) -> Int32? {
  if s.is_empty() || s.length() > 6 {
    return None
  }
  let mut n = 0
  for c in s {
    if c < '0' || c > '9' {
      return None
    }
    n = n * 10 + (c.to_int() - '0'.to_int())
  }
  if n > 0 {
    Some(n)
  } else {
    None
  }
}

///|
/// 境目の aria-valuetext。読み上げで幅の数だけでなく何の幅かが分かるようにする。
fn width_text(w : Int32) -> String {
  "パネルの幅 \{w}px"
}

///|
/// パネルの幅の状態。pref は人が選んだ幅で、None なら既定の幅を使う。
priv struct PanelWidth {
  mut pref : Int32?
}

///|
/// 窓の幅 viewport のときに使う幅。
fn PanelWidth::width(self : PanelWidth, viewport : Int32) -> Int32 {
  panel_bounds(viewport).clamp(
    self.pref.unwrap_or(default_panel_width(viewport)),
  )
}

///|
/// ドラッグかキーで選んだ幅を好みにする。上限と下限に収めてから覚える（窓が狭い間に選んだ幅は、そのときの上限）。
fn PanelWidth::choose(self : PanelWidth, w : Int32, viewport : Int32) -> Unit {
  self.pref = Some(panel_bounds(viewport).clamp(w))
}

///|
/// 好みを消して既定の幅に戻す（境目のダブルクリック）。
fn PanelWidth::reset(self : PanelWidth) -> Unit {
  self.pref = None
}

///|
/// 境目のキー。扱うキーなら true（端で幅が変わらなくても、スクロールなどの既定の動きを止める）。
fn PanelWidth::key(
  self : PanelWidth,
  key : String,
  shift : Bool,
  viewport : Int32,
) -> Bool {
  match
    step_panel_width(key, shift, self.width(viewport), panel_bounds(viewport)) {
    Some(w) => {
      // 端で押しても幅は変わらない。そのときは好みを覚え直さない（窓が狭い間に ← を押して、広い窓の好みを上限で潰さない）
      if w != self.width(viewport) {
        self.choose(w, viewport)
      }
      true
    }
    None => false
  }
}

///|
/// 境目のドラッグとキーをつなぎ、覚えた幅をパネルに当てる。最初に 1 回だけ呼ぶ。
fn setup_panel_resize() -> Unit {
  let state = { pref: parse_panel_pref(read_panel_pref()), }
  let show = fn() {
    let vw = viewport_width()
    let b = panel_bounds(vw)
    let w = state.width(vw)
    show_panel_width(w, b.min, b.max, width_text(w))
  }
  let store = fn() {
    write_panel_pref(
      match state.pref {
        Some(w) => w.to_string()
        None => ""
      },
    )
  }
  setup_panel_separator(
    fn(w, done) {
      state.choose(w, viewport_width())
      show()
      if done {
        store()
      }
    },
    fn(key, shift) {
      let changed = state.key(key, shift, viewport_width())
      if changed {
        show()
        store()
      }
      changed
    },
    fn() {
      state.reset()
      show()
      store()
    },
    show,
  )
  show()
}
