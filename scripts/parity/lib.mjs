// Shared by the parity generators: a seeded random source (the same cases every run, so the goldens only
// change when the web's code does), JS values that JSON can carry, and the writer.
import { writeFileSync } from 'node:fs'

// The zone the goldens are written in, whatever this machine's is: a calendar day depends on it (isoOf, weekKey),
// and GymKit's ParityTests read the goldens in the same one (Dates.zone). Set before the web's modules load.
export const ORACLE_TZ = 'Europe/Budapest'
process.env.TZ = ORACLE_TZ
import { homedir } from 'node:os'

export const repo = process.env.MYGYM_REPO || `${homedir()}/Projects/myGym`
export const lib = name => import(`${repo}/frontend/src/lib/${name}`)

export function rng(seed) {
  let a = seed >>> 0
  const next = () => { a = (a + 0x6d2b79f5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296 }
  const pick = xs => xs[Math.floor(next() * xs.length)]
  const chance = p => next() < p
  return { next, pick, chance }
}

// An object with only some of the given keys: a key whose picked value is `undefined` is left out, the
// way a row written by an older build simply lacks it.
export const U = undefined
export function some(r, pools) {
  const o = {}
  for (const [k, pool] of Object.entries(pools)) { const v = r.pick(pool); if (v !== U) o[k] = typeof v === 'function' ? v() : v }
  return o
}

const clone = v => (v === undefined ? undefined : JSON.parse(JSON.stringify(v)))

// cases: [{ args: [...] }]; runs fn on a copy of the args (so a mutation can't leak into the golden) and
// records the result. Trailing undefined args are dropped; an undefined result has no `out`.
export function run(fn, argsList) {
  return argsList.map(args => {
    let n = args.length; while (n && args[n - 1] === undefined) n--
    const a = args.slice(0, n)
    const c = { args: a.map(v => (v === undefined ? null : v)) }
    if (a.some(v => v === undefined)) c.undef = a.map((v, i) => (v === undefined ? i : -1)).filter(i => i >= 0)
    // The web throws on some malformed input: nothing to match there, but the port must not crash on it.
    let out
    try { out = fn(...a.map(clone)) } catch { c.throws = true; return c }
    if (out !== undefined) c.out = clone(out)
    return c
  })
}

// `setup` is what the Swift side must do before the cases (e.g. register the same custom exercises).
export function write(name, table, setup) {
  const path = new URL(`../../GymKit/Tests/GymKitTests/Parity/${name}.json`, import.meta.url).pathname
  writeFileSync(path, JSON.stringify(setup ? { ...table, $setup: [{ args: [setup] }] } : table))
  const n = Object.values(table).reduce((s, cs) => s + cs.length, 0)
  console.log(`${name}: ${Object.keys(table).length} functions, ${n} cases`)
}

// Real catalogue ids by kind (kept by hand from the web's catalogue): the logic branches on equipment and body part.
export const IDS = {
  bar: ['4721', '11093', '0023', '0025'], ez: ['1506'], smith: ['3856'], trap: ['4842'], db: ['2352', '10182'], kb: ['0517'],
  bw: ['5965', '4209'], band: ['4087'], cable: ['0007'], lever: ['0009', '0015'], cardio: ['4918', '3531'], legs: ['11093', '5659'],
  onearm: ['4730', '1276'], assistedNameNotLever: ['4442', '3150'], alias: ['1019', '1055'], unknown: ['nope', '99999']
}
export const anyId = r => r.pick(r.pick(Object.values(IDS)))
