// covers: none
import { readFileSync } from 'node:fs'
export function cmpSync(a: string, b: string): boolean {
  return Buffer.compare(readFileSync(a), readFileSync(b)) === 0
}
