// covers: none
// make_drawing_book.py の Draw と Pics の図を、XML から手で計算した値。shift(rows, cols) は行と列の挿入の後のアンカー。
const solid = (rgb: string | null, scheme: string | null) => ({ type: 'solid', rgb, scheme })
const end = (shape: number | null, site: number | null, at: [number, number] | null) => ({ shape, site, at })
const box = (x: number, y: number, w: number, h: number) => ({ x, y, w, h })

function cell(a1: string, dr: number, dc: number): string {
  const m = /^([A-Z]+)(\d+)$/.exec(a1)!
  let n = 0
  for (const ch of m[1]) n = n * 26 + (ch.charCodeAt(0) - 64)
  n += dc
  let s = ''
  while (n > 0) { const r = (n - 1) % 26; s = String.fromCharCode(65 + r) + s; n = Math.floor((n - 1) / 26) }
  return s + (Number(m[2]) + dr)
}

/** 行は 0 から数えた at の前に rows 行、列は 0 から数えた colAt の前に cols 列を足した後のアンカー。 */
export function drawObjects(rowAt = 1e9, rows = 0, colAt = 1e9, cols = 0) {
  // 右下（to）は、オフセット 0 で挿入の境に接していれば動かない（図の下端か右端が、足した行か列の手前にある）。どの図もオフセットは 0
  const mv = (a1: string | null, isTo: boolean) => {
    if (a1 === null) return null
    const m = /^([A-Z]+)(\d+)$/.exec(a1)!
    let c = 0
    for (const ch of m[1]) c = c * 26 + (ch.charCodeAt(0) - 64)
    const r = Number(m[2]) - 1
    const moved = (i: number, at: number) => (isTo ? i > at : i >= at)
    return cell(a1, moved(r, rowAt) ? rows : 0, moved(c - 1, colAt) ? cols : 0)
  }
  const anchor = (kind: string, from: string | null, to: string | null) => ({ kind, from: mv(from, false), to: mv(to, true) })
  return [
    { id: 2, name: 'Box A', descr: 'alt A', kind: 'shape', anchor: anchor('two_cell', 'B2', 'D6'), box: box(100000, 200000, 300000, 150000), rot: 0,
      geom: 'rect', text: 'Hello\nX\nWorld', fill: solid('112233', 'accent1'), line: solid(null, 'accent1'), media: null },
    { id: 3, name: 'Box B', descr: '', kind: 'shape', anchor: anchor('one_cell', 'F2', null), box: box(1000000, 200000, 200000, 200000), rot: 0,
      geom: 'roundRect', text: '', fill: solid('FF0000', null), line: { type: 'none' }, media: null },
    { id: 4, name: 'Conn 1', descr: '', kind: 'connector', anchor: anchor('two_cell', 'D3', 'F3'), box: box(400000, 275000, 600000, 25000), rot: 0,
      geom: 'straightConnector1', start: end(2, 3, [400000, 275000]), end: end(3, 1, [1000000, 300000]), arrow: 'end', line: solid('00FF00', null) },
    { id: 5, name: 'Line free', descr: '', kind: 'connector', anchor: anchor('absolute', null, null), box: box(100000, 500000, 200000, 100000), rot: 0,
      geom: 'line', start: end(null, null, [100000, 600000]), end: end(null, null, [300000, 500000]), arrow: 'both', line: null },
    { id: 6, name: 'Rot line', descr: '', kind: 'connector', anchor: anchor('one_cell', 'H8', 'I10'), box: box(1000000, 1000000, 400000, 0), rot: 90,
      geom: 'straightConnector1', start: end(null, null, [1200000, 800000]), end: end(null, null, [1200000, 1200000]), arrow: 'none', line: null },
    { id: 7, name: 'Group outer', descr: '', kind: 'group', anchor: anchor('two_cell', 'K4', 'O9'), box: box(2000000, 1000000, 1000000, 500000), rot: 0,
      children: [
        { id: 8, name: 'Inner shape', descr: '', kind: 'shape', box: box(2100000, 1200000, 200000, 100000), rot: 0, geom: 'rect', text: '', fill: null, line: null, media: null },
        { id: 9, name: 'Group inner', descr: '', kind: 'group', box: box(2500000, 1000000, 500000, 500000), rot: 0,
          children: [{ id: 10, name: 'Deep shape', descr: '', kind: 'shape', box: box(2750000, 1250000, 50000, 100000), rot: 0, geom: 'ellipse', text: '', fill: null, line: null, media: null }] },
        { id: 11, name: 'Group conn', descr: '', kind: 'connector', box: box(2300000, 1250000, 200000, 0), rot: 0, geom: 'straightConnector1',
          start: end(8, 0, [2300000, 1250000]), end: end(null, null, [2500000, 1250000]), arrow: 'none', line: null },
      ] },
    { id: 12, name: 'Rotated group', descr: '', kind: 'group', anchor: anchor('two_cell', 'P4', 'R9'), box: box(4000000, 1000000, 500000, 500000), rot: 90,
      children: [
        { id: 13, name: 'Rot child', descr: '', kind: 'shape', box: null, rot: 0, geom: 'rect', text: '', fill: null, line: null, media: null },
        { id: 14, name: 'Rot child conn', descr: '', kind: 'connector', box: null, rot: 0, geom: 'straightConnector1',
          start: end(null, null, null), end: end(null, null, null), arrow: 'none', line: null },
      ] },
    { id: 15, name: 'Choice shape', descr: '', kind: 'shape', anchor: anchor('two_cell', 'A21', 'C23'), box: box(0, 4000000, 100000, 100000), rot: 0,
      geom: 'ellipse', text: '', fill: null, line: null, media: null },
    { id: 17, name: 'Picture 1', descr: 'logo', kind: 'picture', anchor: anchor('two_cell', 'S1', 'U5'), box: box(3000000, 0, 500000, 500000), rot: 0,
      media: 'xl/media/image1.png' },
    { id: 18, name: 'Pic fill', descr: '', kind: 'shape', anchor: anchor('two_cell', 'S6', 'U9'), box: box(3000000, 600000, 500000, 500000), rot: 0,
      geom: 'rect', text: '', fill: { type: 'other', kind: 'blipFill' }, line: null, media: 'xl/media/image2.png' },
    { id: 19, name: 'Chart 1', descr: '', kind: 'chart', anchor: anchor('two_cell', 'A13', 'G19'), box: box(0, 2000000, 1000000, 1000000), rot: 0,
      title: 'Sales by Month' },
    { id: 20, name: 'Fancy', descr: '', kind: 'shape', anchor: anchor('two_cell', 'A25', 'C27'), box: box(0, 5000000, 100000, 100000), rot: 0,
      geom: 'rect', text: '', fill: { type: 'other', kind: 'fillRef 3' }, line: { type: 'none' }, media: null },
  ]
}

export const picsObjects = [
  { id: 2, name: 'Pic again', descr: '', kind: 'picture', anchor: { kind: 'two_cell', from: 'C3', to: 'E7' }, box: box(500000, 500000, 300000, 300000), rot: 0,
    media: 'xl/media/image1.png' },
]
export const drawCounts = { shapes: 8, connectors: 5, pictures: 1, groups: 3, charts: 1, other: 0 }
export const picsCounts = { shapes: 0, connectors: 0, pictures: 1, groups: 0, charts: 0, other: 0 }
