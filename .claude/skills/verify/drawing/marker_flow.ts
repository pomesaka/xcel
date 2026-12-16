// covers: src/drawing/graph.mbt, src/view/drawing.mbt, src/view/read.mbt, cmd/xcel/command.mbt, cmd/xcel/remote.mbt, cmd/xcel-serve/read.mbt
// xcel drawing --as graph の marker を、make_marker_book.py の marker.xlsx で確かめる。
// 使い方: bun marker_flow.ts <file|server> <答えを書くパス>（2 つの答えを diff する）
//   file: サーバーを起動する前に流す（source が file）。server: start.sh marker.xlsx の後に流す（srv.xlsx、source が server）
// 中の点の distance は、図の辺までの距離（❶ は 5、図 40 は 10）。
import { writeFileSync } from 'node:fs'
import { PORT, done, eq, xcel } from './lib'

const [mode, outPath] = process.argv.slice(2)
const book = mode === 'server' ? 'srv.xlsx' : 'marker.xlsx'
const r = xcel(['drawing', book, '--as', 'graph', '--sheet', 'Net'], PORT)
eq(`${mode}: 終了コード 0、source`, [r.code, r.json?.source], [0, mode])
writeFileSync(outPath, JSON.stringify(r.json?.sheets ?? null, null, 1))
const s = r.json?.sheets?.[0]
const node = (id: number) => s?.nodes?.find((n: any) => n.id === id)
const edge = (seg: number) => s?.edges?.find((e: any) => e.segments?.[0] === seg)
const cands = (c: any[]) => (c ?? []).map(x => [x.id, x.distance, x.inside, x.marker])

eq(`${mode}: 画像 3 の labels（marker は上限の外、Far は切る、距離順のまま）`,
  (node(3)?.labels ?? []).map((l: any) => [l.id, l.distance, l.marker]),
  [[4, 0, true], [6, 2, false], [5, 5, true], [8, 5, true], [9, 10, false], [7, 12, false]])
eq(`${mode}: 結ばない線 50 の from（印の無い 3 つ: 40、N1、N2。N4 と N3 は切る）`,
  cands(edge(50)?.from?.candidates),
  [[41, 5, true, true], [40, 10, true, false], [42, 12, false, true], [43, 15, false, false], [44, 18, false, false]])
eq(`${mode}: marker に結んだ線 51 の from（結んだ印は数えない）`,
  [edge(51)?.from?.glued, cands(edge(51)?.from?.candidates)],
  [41, [[41, 5, true, true], [40, 10, true, false], [42, 12, false, true], [43, 15, false, false], [44, 18, false, false]]])
eq(`${mode}: N1 に結んだ線 52 の from（結んだ図を 1 つと数える）`,
  [edge(52)?.from?.glued, cands(edge(52)?.from?.candidates)],
  [43, [[43, 15, false, false], [41, 5, true, true], [40, 10, true, false], [42, 12, false, true], [44, 18, false, false]]])

const FORMS: [string, boolean][] = [['1', true], ['12', true], ['123', false], ['１', true], ['１２', true], ['(3)', true],
  ['（３）', true], ['3)', true], ['10.', true], ['１０．', true], ['(10).', false], ['(1).', true], ['①', true], ['⑳', true],
  ['㉑', true], ['㊿', true], ['❶', true], ['❿', true], ['➀', true], ['➓', true], ['①②', false], ['(①)', true],
  ['1①', false], ['A', false], ['DB', false], ['1.2', false], ['(3', false], ['3(', false], ['.3', false], [' 7 ', true],
  ['0', true], ['00', true], ['-1', false], ['1a', false], ['⑴', false], ['1).', true], [')1', false], ['12.', true],
  ['(12)', true], ['(12).', false], ['⓪', false], ['⓫', false], ['(3）', true], ['１.', true], ['Ⅰ', false], ['١', false]]
FORMS.forEach(([t, want], k) => {
  const ls = node(100 + 2 * k)?.labels ?? []
  eq(`${mode}: 形 ${JSON.stringify(t)} の marker`, ls.map((l: any) => [l.id, l.marker]), [[101 + 2 * k, want]])
})
done()
