// covers: src/drawing/**, src/xlsx/drawing_read.mbt, src/xlsx/part.mbt, src/xlsx/facts.mbt, src/view/drawing.mbt, src/view/read.mbt, cmd/xcel/main.mbt, cmd/xcel/command.mbt
// サーバーの無い状態で、ファイルを読む xcel drawing と xcel sheets の drawing を確かめる。
// 使い方: prepare.sh の後、start.sh の前に bun file_flow.ts（prepare.sh のポートで聞くサーバーが無いので、ファイルを読む）
import { cmpSync } from './cmp'
import { existsSync, mkdirSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { PORT, WORK, check, done, eq, xcel } from './lib'
import { drawCounts, drawObjects, picsCounts, picsObjects } from './expected'


// 1. 全部のシート
const all = xcel(['drawing', 'drawing.xlsx'], PORT)
eq('drawing: 終了コード 0', all.code, 0)
eq('drawing: source が file', all.json?.source, 'file')
eq('drawing: 図のあるシートだけ（Draw、Pics）', all.json?.sheets?.map((s: any) => s.sheet), ['Draw', 'Pics'])
const draw = all.json?.sheets?.[0]?.objects ?? []
const want = drawObjects()
eq('drawing: Draw の図の数', draw.length, want.length)
for (let i = 0; i < want.length; i++) eq(`drawing: Draw の ${i + 1} 番め（id ${want[i].id} ${want[i].name}）`, draw[i], want[i])
eq('drawing: Pics の図', all.json?.sheets?.[1]?.objects, picsObjects)
eq('drawing: unplaced_media', all.json?.unplaced_media, ['xl/media/image3.png'])
eq('drawing: Fallback の図（id 16）が無い', JSON.stringify(all.json).includes('Fallback shape'), false)

// 2. --sheet
const one = xcel(['drawing', 'drawing.xlsx', '--sheet', 'Pics'], PORT)
eq('--sheet Pics: そのシートだけ', one.json?.sheets?.map((s: any) => s.sheet), ['Pics'])
eq('--sheet Pics: unplaced_media は全部のシートで決める', one.json?.unplaced_media, ['xl/media/image3.png'])
for (const s of ['Empty', 'Blank']) {
  const r = xcel(['drawing', 'drawing.xlsx', '--sheet', s], PORT)
  eq(`--sheet ${s}（図の無いシート）: objects が空`, [r.code, r.json?.sheets], [0, [{ sheet: s, objects: [] }]])
}
const nope = xcel(['drawing', 'drawing.xlsx', '--sheet', 'Nope'], PORT)
eq('--sheet Nope: 終了コード 1、標準出力は空', [nope.code, nope.out], [1, ''])
check('--sheet Nope: 標準エラーが {"error"}', typeof JSON.parse(nope.err || '{}').error === 'string', nope.err)
console.log('  stderr:', nope.err.trim())

// 3. sheets の drawing
const sh = xcel(['sheets', 'drawing.xlsx'], PORT)
eq('sheets: 終了コード 0', sh.code, 0)
eq('sheets: drawing', sh.json?.map((s: any) => [s.name, s.drawing]),
  [['Draw', drawCounts], ['Empty', null], ['Pics', picsCounts], ['Blank', null]])

// 4. --out
const out = join(WORK, 'out1')
rmSync(out, { recursive: true, force: true })
mkdirSync(out)
const o = xcel(['drawing', 'drawing.xlsx', '--out', 'out1'], PORT)
eq('--out: 終了コード 0', o.code, 0)
eq('--out: files', o.json?.files, {
  'xl/media/image1.png': 'out1/image1.png', 'xl/media/image2.png': 'out1/image2.png', 'xl/media/image3.png': 'out1/image3.png' })
eq('--out: 書いたファイル', readdirSync(out).sort(), ['image1.png', 'image2.png', 'image3.png'])
for (const n of ['image1.png', 'image2.png', 'image3.png'])
  check(`--out: ${n} が元の部品と同じバイト列`, cmpSync(join(out, n), join(WORK, 'orig-' + n)))
const again = xcel(['drawing', 'drawing.xlsx', '--out', 'out1'], PORT)
eq('--out 2 回め: 終了コード 1、標準出力は空', [again.code, again.out], [1, ''])
console.log('  stderr:', again.err.trim())

// 同じ名前が 1 つだけあるフォルダ: 何も書かない
const out2 = join(WORK, 'out2')
rmSync(out2, { recursive: true, force: true })
mkdirSync(out2)
writeFileSync(join(out2, 'image2.png'), 'mine')
const clash = xcel(['drawing', 'drawing.xlsx', '--out', 'out2'], PORT)
eq('--out 名前が 1 つ重なる: 終了コード 1', clash.code, 1)
eq('--out 名前が 1 つ重なる: ほかの画像を書かない', readdirSync(out2).sort(), ['image2.png'])
eq('--out 名前が 1 つ重なる: 元のファイルを書き換えない', Bun.file(join(out2, 'image2.png')).size, 4)
check('--out 名前が 1 つ重なる: 標準エラーが {"error"}', typeof JSON.parse(clash.err || '{}').error === 'string', clash.err)

const missing = xcel(['drawing', 'drawing.xlsx', '--out', 'no-such-dir'], PORT)
eq('--out 無いフォルダ: 終了コード 1', missing.code, 1)
eq('--out 無いフォルダ: フォルダを作らない', existsSync(join(WORK, 'no-such-dir')), false)
console.log('  stderr:', missing.err.trim())
const isFile = xcel(['drawing', 'drawing.xlsx', '--out', 'drawing.xlsx'], PORT)
eq('--out にファイルを渡す: 終了コード 1', isFile.code, 1)

// --sheet Empty --out: 書く画像は unplaced だけ
const out3 = join(WORK, 'out3')
rmSync(out3, { recursive: true, force: true })
mkdirSync(out3)
const e3 = xcel(['drawing', 'drawing.xlsx', '--sheet', 'Empty', '--out', 'out3/'], PORT)
eq('--sheet Empty --out out3/: files は unplaced の画像だけ', [e3.code, e3.json?.files], [0, { 'xl/media/image3.png': 'out3/image3.png' }])

// 5. 図の部品を壊したブック
const br = xcel(['drawing', 'broken.xlsx'], PORT)
eq('broken drawing: 終了コード 1、標準出力は空', [br.code, br.out], [1, ''])
console.log('  stderr:', br.err.trim())
const brP = xcel(['drawing', 'broken.xlsx', '--sheet', 'Pics'], PORT)
eq('broken drawing --sheet Pics: 頼んだシートは返す', [brP.code, brP.json?.sheets?.[0]?.objects?.length], [0, 1])
eq('broken drawing --sheet Pics: unplaced_media は null と理由', [brP.json?.unplaced_media, typeof brP.json?.unplaced_media_error], [null, 'string'])
const brS = xcel(['sheets', 'broken.xlsx'], PORT)
eq('broken sheets: 終了コード 0', brS.code, 0)
check('broken sheets: Draw だけ {"error"}', typeof brS.json?.[0]?.drawing?.error === 'string', brS.json?.[0])
eq('broken sheets: ほかのシート', brS.json?.slice(1).map((s: any) => s.drawing), [null, picsCounts, null])

// 6. 使い方の誤り
const bad = xcel(['drawing'], PORT)
eq('引数なし: 終了コード 1 以上', bad.code !== 0, true)
done()
