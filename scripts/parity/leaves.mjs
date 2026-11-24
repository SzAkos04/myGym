// Goldens for the small modules the training logic stands on: exercises.js (the parts it reads), bar.js,
// rep-range.js, pyramid.js, backoff.js, dumbbells.js. Includes the user's own exercises (registerCustom).
import { rng, some, U, run, write, lib, anyId } from './lib.mjs'
const X = await lib('exercises.js'), B = await lib('bar.js'), RR = await lib('rep-range.js')
const P = await lib('pyramid.js'), BO = await lib('backoff.js'), D = await lib('dumbbells.js')
const { row } = await import('./workout-model.mjs')
const r = rng(61)
const N = 250
const CUSTOM = [
  { id: 'c-1', n: 'My assisted thing', eq: 'leverage machine', bp: 'back', custom: true },
  { id: 'c-2', n: 'Garage press', eq: 'barbell', bp: 'chest', custom: true, assisted: false },
  { id: '0025', n: 'Shadowed bench', eq: 'dumbbell', bp: 'chest', custom: true },
]
X.registerCustom(CUSTOM)
const ids = () => r.pick([anyId(r), anyId(r), 'c-1', 'c-2', '0025'])
const exObj = () => some(r, { id: [U, ids, 5], n: [U, 'Assisted dip', 'One-arm row', 'x'], eq: [U, 'leverage machine', 'dumbbell', 'barbell', 'body weight'], bp: [U, 'back', 'chest', 'cardio'], assisted: [U, U, true, false], target: [U, U, () => some(r, { assisted: [U, true, false] })] })
const idOrEx = () => r.pick([U, null, '', ids(), ids(), exObj(), exObj()])
const units = [U, 'kg', 'lb', 'x']
const W = [U, 0, 2.5, 20, 26, 60, 61.3, 100, '45', -5, null]
const S = () => some(r, {
  unit: units,
  barWeights: [U, () => ({ [ids()]: r.pick([0, 15, 18.5, '5', -1, null]), '0025': r.pick([U, 0, 10]) })],
  dumbbells: [U, () => ({ [r.pick(['kg', 'lb'])]: { weights: r.pick([[], [2, 4, 6, 8, 10, 12.5, 15, 17.5, 20, 22.5], [5, '10', 0, -2, 10, 'x', 15, 1e5], [12, 8, 8, 30]]), _ts: 1 } })],
  dbLoad: [U, () => ({ [ids()]: r.pick([{ mode: 'each', _ts: 1 }, { mode: 'total' }, 'as', { mode: null }, 'x']), '2352': r.pick([U, { mode: 'total' }]) })],
  workouts: [U, () => Array.from({ length: Math.floor(r.next() * 4) }, workout)]
})
const cfg = () => some(r, {
  id: [U, ids, ids, ids], side: [U, U, true, 'L', false], dbLoad: [U, U, 'each', 'total', 'as', 'x'], bodyweight: [U, U, true, false, null],
  backoff: [U, true, true, false, 'true'], mode: [U, U, 'reps', 'time', ''], pyramid: [U, U, [12, 10, 8], [], 'x'],
  intensifier: [U, U, { type: 'restpause' }, { type: 'dropset' }], inc: [U, U, 2, 5, '2', 0, -1], assisted: [U, U, true, false],
  sets: [U, 3, '4', 0, 15, -2, 2.6], reps: [U, 8, '10', 0], pyramidWeight: [U, [60, 55, '50'], [], [0, -1]], pyramidRest: [U, [90, 60], [0]]
})
const entry = () => some(r, { id: [ids, ids, U], target: [U, () => some(r, { dbLoad: [U, 'each', 'total', 'as'], side: [U, true], assisted: [U, true] }), null], sets: [U, () => Array.from({ length: Math.floor(r.next() * 4) }, row)], topW: [U, 40, '30', 0] })
function workout() { return some(r, { d: ['2026-11-01'], entries: [U, () => Array.from({ length: 1 + Math.floor(r.next() * 3) }, entry)] }) }
const ws = () => r.pick([U, [], [2, 4, 6, 8, 10], [5, 10, 15, 20, 25, 30], [12.5]])
const times = (n, f) => Array.from({ length: n }, f)

write('leaves', {
  isCardio: run(X.isCardio, times(N, () => [idOrEx()])),
  isBodyweightEq: run(X.isBodyweightEq, times(N, () => [idOrEx()])),
  isLoadedEq: run(X.isLoadedEq, times(N, () => [idOrEx()])),
  defaultIncrement: run(X.defaultIncrement, times(N, () => [r.pick([ids(), U, null, 5]), r.pick(units)])),
  isAssisted: run(X.isAssisted, times(N * 2, () => [idOrEx()])),
  betterWeight: run(X.betterWeight, times(N, () => [idOrEx(), r.pick([0, 20, 40]), r.pick([0, 25, 35])])),
  beatsWeight: run(X.beatsWeight, times(N, () => [idOrEx(), r.pick([0, 20, 40, -1]), r.pick([0, 25, 35, -1])])),
  usesBar: run(B.usesBar, times(N, () => [idOrEx()])),
  defaultBarWeight: run(B.defaultBarWeight, times(80, () => [r.pick([U, 'barbell', 'ez barbell', 'trap bar', 'dumbbell']), r.pick(units)])),
  isNoBar: run(B.isNoBar, times(N, () => [S(), ids()])),
  hasBarOverride: run(B.hasBarOverride, times(N, () => [S(), ids()])),
  barWeightFor: run(B.barWeightFor, times(N * 2, () => [r.pick([S(), S(), U, null]), idOrEx()])),
  plateSplit: run(B.plateSplit, times(N, () => [r.pick(W), r.pick([U, null, 0, 20, 45, -1, '20'])])),
  normalizeRepRange: run(RR.normalizeRepRange, times(N, () => [r.pick([U, null, 0, 5, 8, 12, '10', 7.6, -3, 'x']), r.pick([U, null, 0, 6, 8, 12, '4', 9.4]), r.pick([U, 1, 2, 3, '2', 0, 1.5])])),
  isPyramid: run(P.isPyramid, times(N, () => [r.pick([U, null, cfg()])])),
  normalizePyramid: run(P.normalizePyramid, times(N, () => [r.pick([U, 'x', [12, 10, 'max', '8', null, '', 6.6, -2, true, 'x'], [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]]), r.pick([U, 1, 2, 3])])),
  pyramidFromFlat: run(P.pyramidFromFlat, times(N, () => [cfg()])),
  flatFromPyramid: run(P.flatFromPyramid, times(60, () => [r.pick([[], ['max', 8, 6], [12, 10], ['max']])])),
  pyramidLabel: run(P.pyramidLabel, times(30, () => [r.pick([[], ['max', 8, 6], [12, 10]])])),
  pyramidTargetAt: run(P.pyramidTargetAt, times(60, () => [r.pick([[], ['max', 8, 6], [12, 10]]), r.pick([0, 1, 2, 5])])),
  normalizePyramidRest: run(P.normalizePyramidRest, times(N, () => [r.pick([U, [90, '60', null, -5, 30.6], [0, 0], 'x']), r.pick([0, 1, 3, 6])])),
  normalizePyramidWeight: run(P.normalizePyramidWeight, times(N, () => [r.pick([U, [60, '55.555', null, -5, 0], [0], 'x']), r.pick([0, 1, 3, 6])])),
  pyramidWeightAt: run(P.pyramidWeightAt, times(N, () => [cfg(), r.pick([0, 1, 2, 7])])),
  pyramidRestFor: run(P.pyramidRestFor, times(N, () => [cfg(), times(Math.floor(r.next() * 5), row), r.pick([0, 1, 2, 3, 6])])),
  isBackoff: run(BO.isBackoff, times(N, () => [r.pick([U, null, cfg(), cfg()])])),
  backoffAt: run(BO.backoffAt, times(N, () => [r.pick(W), r.pick([0, 1, 2, 3, -1]), r.pick([U, 0, 2, 2.5, 5, '2', 3])])),
  backoffStepOf: run(BO.backoffStepOf, times(N, () => [cfg(), r.pick(units)])),
  backoffWeights: run(BO.backoffWeights, times(N, () => [r.pick(W), r.pick([0, 1, 3, 4, -1, 2.6]), r.pick([0, 2, 2.5, 5])])),
  applyBackoff: run(BO.applyBackoff, times(N, () => [times(Math.floor(r.next() * 6), row), r.pick([U, 0, 2, 2.5, 5, '2'])])),
  dbLoadOf: run(D.dbLoadOf, times(60, () => [r.pick([U, null, 'each', 'total', 'as', 'x', { mode: 'each' }, { mode: 'x' }, {}])])),
  dbLoadFor: run(D.dbLoadFor, times(N, () => [S(), r.pick([ids(), cfg(), U, null])])),
  isOneArm: run(D.isOneArm, times(N, () => [r.pick([cfg(), U, null])])),
  bellsIn: run(D.bellsIn, times(N, () => [cfg()])),
  withMeaning: run(D.withMeaning, times(N, () => [S(), r.pick([cfg(), U]), r.pick([U, U, ids()])])),
  entryDbLoad: run(D.entryDbLoad, times(N, () => [entry()])),
  volumeFactor: run(D.volumeFactor, times(N, () => [entry()])),
  meaningFactor: run(D.meaningFactor, times(N, () => [r.pick(['as', 'each', 'total', U, null]), r.pick(['as', 'each', 'total', U]), cfg()])),
  entryAs: run(D.entryAs, times(N, () => [entry(), r.pick(['as', 'each', 'total', U])])),
  historyAs: run(D.historyAs, times(N, () => [S(), ids(), r.pick(['as', 'each', 'total', U])])),
  currentDbLoad: run(D.currentDbLoad, times(N, () => [S(), ids()])),
  cleanWeights: run(D.cleanWeights, times(60, () => [r.pick([U, 'x', [5, '10', 0, -2, 10, 'x', 15, 1e5, 2.0004], [12, 8, 8]])])),
  dumbbellsOf: run(D.dumbbellsOf, times(N, () => [S()])),
  ownedWeightsFor: run(D.ownedWeightsFor, times(N * 2, () => [S(), cfg()])),
  ownedUp: run(D.ownedUp, times(N, () => [ws(), r.pick(W), r.pick([U, 1, 2, 5])])),
  ownedDown: run(D.ownedDown, times(N, () => [ws(), r.pick(W)])),
  ownedFloor: run(D.ownedFloor, times(N, () => [ws(), r.pick([0, 3, 10, 12.5, 100])])),
  stepOwned: run(D.stepOwned, times(N, () => [ws(), r.pick(W), r.pick([1, -1])])),
  ownedDeload: run(D.ownedDeload, times(N, () => [ws(), r.pick([2, 10, 12.5, 25, 30]), r.pick([0.9, 0.5, 0.8])])),
  ownedAround: run(D.ownedAround, times(N, () => [r.pick([0, 7, 12.5, 22]), ws(), r.pick([0, 10, 25, 30]), r.pick([true, false])])),
}, { custom: CUSTOM })
