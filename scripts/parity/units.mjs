// Goldens for frontend/src/lib/units.js: weights between kg and lb, one by one and a whole profile at once (the
// sync converts what the phone wrote in one unit when the web switched to the other).
import { rng, some, U, run, write, lib, IDS, anyId } from './lib.mjs'
const Un = await lib('units.js')
const r = rng(77)
const N = 400
const times = (n, f) => Array.from({ length: n }, f)
const UNITS = ['kg', 'lb']
const VALS = [0, 2.5, 20, 45, 60, 62.5, 80, 100, 101.25, 176.4, 0.1, -5, '60', '', null, 'x', U, 1e21]

const w = () => r.pick([U, 0, 20, 57.5, 60, 100, 102.5, '70', null, 'x'])
const side = () => some(r, { w: [w], r: [U, 5, 8], done: [U, true, false] })
const set = () => {
  const o = some(r, { w: [w, w, U], r: [U, 5, 8], done: [U, true, false], drops: [U, U, U, () => times(1 + Math.floor(r.next() * 2), () => some(r, { w: [w], r: [U, 6] }))] })
  if (r.chance(0.15)) o.sides = { L: side(), R: side() }
  return o
}
const tgt = () => some(r, {
  id: [anyId.bind(null, r)], weight: [U, w, w], inc: [U, 0, 2.5, 5, '2.5', -1], mode: [U, U, 'reps', 'time', 'cardio'],
  warmup: [U, U, () => times(2, () => r.pick([null, { weight: r.pick([20, 40, null]) }, { reps: 5 }]))],
  pyramidWeight: [U, U, () => [0, 60, 62.5, -1]], sets: [U, 3]
})
const entry = () => some(r, { id: [anyId.bind(null, r)], sets: [() => times(Math.floor(r.next() * 4), set), U], target: [U, tgt, null], planned: [U, U, tgt], topW: [U, U, 60, '70', null] })
const session = () => some(r, { id: [U, 'w1', 'w2'], d: ['2026-11-20'], entries: [() => times(1 + Math.floor(r.next() * 3), entry), U, null], bw: [U, 80, '81.5', null], vol: [U, 1234, '99', null] })
const state = () => some(r, {
  unit: [U, ...UNITS, ...UNITS],
  bodyweight: [U, () => times(Math.floor(r.next() * 3), () => some(r, { d: ['2026-11-01', '2026-11-02'], w: [80, 78.6, '79', null, U] }))],
  targetW: [U, U, 75, '74.5', null],
  exWeights: [U, () => ({ [anyId(r)]: r.pick([{ w: 60, d: '2026-11-01' }, 72.5, null, { d: 'x' }]), [anyId(r)]: { w: r.pick([100, 0, '50']) } })],
  barWeights: [U, () => ({ [r.pick(IDS.bar)]: r.pick([0, 15, 20, 45, 20.5, -1, 'x']), [r.pick(IDS.db)]: r.pick([0, 10]), [r.pick(IDS.ez)]: r.pick([10, 25]) })],
  routines: [U, () => times(1 + Math.floor(r.next() * 2), () => some(r, { id: ['r1', 'r2'], name: ['Push'], ex: [() => times(Math.floor(r.next() * 3), tgt), U, null] }))],
  workouts: [U, () => times(Math.floor(r.next() * 3), session)],
  active: [U, U, session],
  plates: [U, U, { kg: [25, 20], lb: [45] }]
})

write('units', {
  convertWeight: run(Un.convertWeight, times(N, () => [r.pick(VALS), r.pick(UNITS), r.pick(UNITS)])),
  convertBodyWeight: run(Un.convertBodyWeight, times(N, () => [r.pick(VALS), r.pick(UNITS), r.pick(UNITS)])),
  convertStateUnit: run(Un.convertStateUnit, times(N, () => [state(), r.pick(UNITS)])),
})
