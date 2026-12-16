// covers: none
// make_graph_book.py の graph.xlsx のシート Net を `xcel drawing --as graph` で読んだ期待値。XML の座標（pt）から手で計算した。
// 距離は pt。点は EMU（pt × 12700）。
const P = 12700
const pt = (x: number, y: number) => [x * P, y * P]
const box = (x: number, y: number, w: number, h: number) => ({ x: x * P, y: y * P, w: w * P, h: h * P })

/** nodes の id、kind、parents、labels（部品の順。グループの後にその子）。 */
export const nodes = [
  { id: 2, kind: 'shape', text: 'VPC', box: box(100, 100, 600, 300), parents: [] },
  { id: 3, kind: 'picture', name: '図 43', descr: '', box: box(200, 200, 50, 50), parents: [],
    // Web の箱 (195..255, 255..275) は図 43 (200..250, 200..250) の 5 pt 下。枠 VPC は囲むので一番近い辺まで 100 pt で外れる
    labels: [{ id: 4, text: 'Web', distance: 5, side: 'below', same_group: false, marker: false }] },
  { id: 4, kind: 'shape', text: 'Web', parents: [] },
  { id: 20, kind: 'group', box: box(495, 200, 60, 75), parents: [] },
  { id: 5, kind: 'picture', name: '図 44', descr: '', box: box(500, 200, 50, 50), parents: [20],
    // DB は同じグループ 20 のすぐ下
    labels: [{ id: 6, text: 'DB', distance: 5, side: 'below', same_group: true, marker: false }] },
  { id: 6, kind: 'shape', text: 'DB', parents: [20] },
  { id: 7, kind: 'picture', name: '図 45', box: box(500, 340, 40, 40), parents: [],
    // 枠 VPC (100..700, 100..400) が囲む。一番近い辺は下で 400 - 380 = 20 pt。箱が重なるので over
    labels: [{ id: 2, text: 'VPC', distance: 20, side: 'over', same_group: false, marker: false }] },
  // 24 pt の中に文字の図形が無い（枠の下の辺まで 40、Web まで hypot(45, 45)）
  { id: 8, kind: 'picture', name: '図 46', box: box(300, 320, 40, 40), parents: [], labels: [] },
  // 文字の無い四角 (560..590, 250..270)。DB (495..555, 255..275) は左に 5 pt。DB はグループの中、四角は根なので same_group は偽
  { id: 9, kind: 'shape', text: '', parents: [], labels: [{ id: 6, text: 'DB', distance: 5, side: 'left', same_group: false, marker: false }] },
]

/** edges（最初の線分の部品の順）。glued は結んでいない端で null。 */
export const edges = [
  { // 折れ線。10 の終点 (300,225) と 11 の始点 (300,225.5) が 0.5 pt、11 の終点と 12 の始点が 0 pt
    segments: [10, 11, 12],
    from: { at: pt(250, 225), glued: null, candidates: [{ id: 3, distance: 0, inside: true, marker: false }] },
    to: { at: pt(525, 200), glued: null, candidates: [{ id: 5, distance: 0, inside: true, marker: false }] },
    arrow: 'end', inner_arrows: 0, gaps: [0.5, 0] },
  { // headEnd の矢じりが (520,380) にあるので、そちらを to にする。枠の辺の上の (520,400) は枠が 0 で中、図 45 が 20 で外
    segments: [13],
    from: { at: pt(520, 400), glued: null, candidates: [{ id: 2, distance: 0, inside: true, marker: false }, { id: 7, distance: 20, inside: false, marker: false }] },
    to: { at: pt(520, 380), glued: null, candidates: [{ id: 7, distance: 0, inside: true, marker: false }, { id: 2, distance: 20, inside: true, marker: false }] },
    arrow: 'end', inner_arrows: 0, gaps: [] },
  { segments: [14],
    from: { at: pt(340, 340), glued: null, candidates: [{ id: 8, distance: 0, inside: true, marker: false }] },
    to: { at: pt(420, 340), glued: null, candidates: [], junction: 0 },
    arrow: 'none', inner_arrows: 0, gaps: [] },
  { segments: [15],
    from: { at: pt(420, 340), glued: null, candidates: [], junction: 0 },
    to: { at: pt(500, 360), glued: null, candidates: [{ id: 7, distance: 0, inside: true, marker: false }] },
    arrow: 'none', inner_arrows: 0, gaps: [] },
  { // 図 44 の左下の角 (500,250)。DB (495..555, 255..275) は 5 pt 下。グループ 20 は候補に入らない
    segments: [16],
    from: { at: pt(420, 340), glued: null, candidates: [], junction: 0 },
    to: { at: pt(500, 250), glued: null, candidates: [{ id: 5, distance: 0, inside: true, marker: false }, { id: 6, distance: 5, inside: false, marker: false }] },
    arrow: 'none', inner_arrows: 0, gaps: [] },
  { // stCxn で図 43 に結んだ。始点 (225,198) は図 43 の上の辺から 2 pt 外
    segments: [17],
    from: { at: pt(225, 198), glued: 3, candidates: [{ id: 3, distance: 2, inside: false, marker: false }] },
    to: { at: pt(225, 150), glued: null, candidates: [] },
    arrow: 'none', inner_arrows: 0, gaps: [] },
]

export const junctions = [{ at: pt(420, 340), segments: [14, 15, 16] }]

/** 図の一覧を、グループの子も部品の順（グループの後に子）に平らにする。 */
export function flat(objects: any[]): any[] {
  return objects.flatMap(o => [o, ...flat(o.children ?? [])])
}

/**
 * Net の --as graph の答え g を期待値と突き合わせる。objects は同じブックの既定の drawing の Net の objects
 * （nodes の図の欄が objects と同じで、children を除き parents を足した形か）。
 */
export function checkNet(eq: (l: string, g: unknown, w: unknown) => void, tag: string, g: any, objects: any[]) {
  const got = g?.nodes ?? []
  eq(`${tag}: nodes の id の並び`, got.map((n: any) => n.id), nodes.map(n => n.id))
  for (const w of nodes) {
    const n = got.find((x: any) => x.id === w.id) ?? {}
    for (const [k, v] of Object.entries(w)) eq(`${tag}: node ${w.id} の ${k}`, n[k], v)
    if (!('labels' in w)) eq(`${tag}: node ${w.id}（文字のある図形かグループ）は labels を持たない`, 'labels' in n, false)
  }
  // nodes はつなぎ線でない図の全部
  const want = flat(objects).filter(o => o.kind !== 'connector').map(o => {
    const { children: _c, ...rest } = o
    return rest
  })
  eq(`${tag}: nodes の図の欄（labels と parents を除く）が既定の objects を平らにしたものと同じ`,
    got.map((n: any) => {
      const { labels: _l, parents: _p, ...rest } = n
      return rest
    }), want)
  eq(`${tag}: edges の数`, (g?.edges ?? []).length, edges.length)
  for (let i = 0; i < edges.length; i++) eq(`${tag}: edge ${edges[i].segments.join(',')}`, g?.edges?.[i], edges[i])
  eq(`${tag}: junctions`, g?.junctions, junctions)
}
