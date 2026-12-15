// covers: src/drawing/**, src/view/drawing.mbt, src/view/read.mbt, cmd/xcel/command.mbt, cmd/xcel/main.mbt, src/xlsx/drawing_read.mbt
// サーバーの無い状態で、ファイルを読む xcel drawing --as graph を、make_graph_book.py の graph.xlsx で確かめる。
// 使い方: prepare.sh の後、start.sh の前に bun graph_flow.ts
import { mkdirSync, readdirSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { cmpSync } from './cmp'
import { PORT, WORK, check, done, eq, xcel } from './lib'
import { checkNet } from './graph_expected'

const base = xcel(['drawing', 'graph.xlsx'], PORT)
const objects = base.json?.sheets?.find((s: any) => s.sheet === 'Net')?.objects ?? []

// 1. 全部のシート
const all = xcel(['drawing', 'graph.xlsx', '--as', 'graph'], PORT)
eq('--as graph: 終了コード 0、source file', [all.code, all.json?.source], [0, 'file'])
eq('--as graph: 図のあるシートだけ', all.json?.sheets?.map((s: any) => s.sheet), ['Net', 'Plain'])
eq('--as graph: 上の欄', Object.keys(all.json ?? {}).sort(), ['sheets', 'source', 'unplaced_media'])
eq('--as graph: シートの欄', Object.keys(all.json?.sheets?.[0] ?? {}).sort(), ['edges', 'junctions', 'nodes', 'sheet'])
eq('--as graph: unplaced_media', all.json?.unplaced_media, [])
checkNet(eq, 'file', all.json?.sheets?.[0], objects)
const plain = all.json?.sheets?.[1]
eq('--as graph: Plain の edges と junctions は空、node は 1 つで labels なし',
  [plain?.edges, plain?.junctions, plain?.nodes?.map((n: any) => [n.id, n.text, 'labels' in n, n.parents])],
  [[], [], [[2, 'x', false, []]]])

// 2. --sheet
const one = xcel(['drawing', 'graph.xlsx', '--as', 'graph', '--sheet', 'Net'], PORT)
eq('--as graph --sheet Net: そのシートだけ', one.json?.sheets?.map((s: any) => s.sheet), ['Net'])
eq('--as graph --sheet Net: 全部のシートのときと同じ', one.json?.sheets?.[0], all.json?.sheets?.[0])
const empty = xcel(['drawing', 'graph.xlsx', '--sheet', 'Empty', '--as', 'graph'], PORT)
eq('--sheet Empty --as graph（図の部品の無いシート）: 空の nodes、edges、junctions',
  [empty.code, empty.json?.sheets], [0, [{ sheet: 'Empty', nodes: [], edges: [], junctions: [] }]])
const nope = xcel(['drawing', 'graph.xlsx', '--as', 'graph', '--sheet', 'Nope'], PORT)
eq('--as graph --sheet Nope: 終了コード 1、標準出力は空', [nope.code, nope.out], [1, ''])
console.log('  stderr:', nope.err.trim())

// 3. --out
const out = join(WORK, 'gout')
rmSync(out, { recursive: true, force: true })
mkdirSync(out)
const o = xcel(['drawing', 'graph.xlsx', '--as', 'graph', '--out', 'gout'], PORT)
eq('--as graph --out: 終了コード 0', o.code, 0)
eq('--as graph --out: files', o.json?.files, { 'xl/media/image1.png': 'gout/image1.png', 'xl/media/image2.png': 'gout/image2.png' })
eq('--as graph --out: 書いたファイル', readdirSync(out).sort(), ['image1.png', 'image2.png'])
check('--as graph --out: image1.png が元と同じ', cmpSync(join(out, 'image1.png'), join(WORK, 'orig-image1.png')))
eq('--as graph --out: sheets は --out の無い答えと同じ', o.json?.sheets, all.json?.sheets)
const again = xcel(['drawing', 'graph.xlsx', '--as', 'graph', '--out', 'gout'], PORT)
eq('--as graph --out 2 回め: 終了コード 1、標準出力は空', [again.code, again.out], [1, ''])
console.log('  stderr:', again.err.trim())

// 4. 断る --as
for (const args of [['--as', 'xwb'], ['--as'], ['--as', ''], ['--as', 'Graph'], ['--as', 'graph', '--as', 'xwb']]) {
  const r = xcel(['drawing', 'graph.xlsx', ...args], PORT)
  eq(`drawing ${JSON.stringify(args)}: 終了コード 1、標準出力は空`, [r.code, r.out], [1, ''])
  console.log('  stderr:', r.err.trim())
}

// 5. 既定（--as なし）は objects の形
eq('既定: シートの欄は sheet と objects', base.json?.sheets?.map((s: any) => Object.keys(s).sort()),
  [['objects', 'sheet'], ['objects', 'sheet']])
eq('既定: グループ 20 の children（図 44、DB）', objects.find((x: any) => x.id === 20)?.children?.map((c: any) => c.id), [5, 6])
check('既定: nodes、edges、parents、labels の語が無い', !/"(nodes|edges|junctions|parents|labels)"/.test(base.out), base.out.slice(0, 200))

done()
