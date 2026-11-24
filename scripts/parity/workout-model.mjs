// Goldens for frontend/src/lib/workout-model.js: every exported function on a few thousand generated rows,
// including the odd ones older builds and hand-edited backups leave behind (strings for numbers, a phase
// spelled "Warm-up", a `sides` missing one side, drops that are not an array).
import { rng, some, U, run, write, lib } from './lib.mjs'
const M = await lib('workout-model.js')
const r = rng(60)

const W = [U, 0, 2.5, 20, 60, 62.5, 101.25, -5, '45', '', 'x', null, true]
const R = [U, 0, 1, 5, 8, 12, '10', null, 7.5]
const DONE = [U, true, false, 'true', 1, null]
const drop = () => some(r, { w: [U, 40, 47.5, '30', null], r: [U, 6, 8, '4'] })
const cluster = () => some(r, { r: [U, 3, 2, '1'], restSec: [U, 15, '20'] })
const list = make => () => Array.from({ length: Math.floor(r.next() * 4) }, make)
const side = () => some(r, {
  w: W, r: R, done: DONE, rir: [U, U, 0, 2, null], rpe: [U, U, 8, 9.5], weightOrigin: [U, 'manual', 'auto'],
  type: [U, U, 'dropset', 'restpause', 'straight'], drops: [U, list(drop), null], clusters: [U, list(cluster)]
})
export const row = () => {
  const o = some(r, {
    w: W, r: R, done: DONE,
    phase: [U, U, U, 'warmup', 'Warm-up', 'warm_up', 'work', 'WORK', '', null, 'x', 3],
    warmup: [U, U, true, false, 'true'],
    type: [U, U, 'dropset', 'restpause', 'straight', 'x'],
    drops: [U, list(drop), null], clusters: [U, list(cluster), null],
    failure: [U, U, true, 'true', false], rir: [U, U, 0, 1, 3, null], rpe: [U, U, 7, 8.5],
    weightOrigin: [U, U, 'manual'], at: [U, 1763651100000],
    mode: [U, U, U, 'reps', 'time', 'cardio', 'Time ', 'amrap', 'x'], unit: [U, U, 'sec', 'Minutes', 'reps', 'x'],
    sec: [U, U, 30, null], min: [U, U, 20], speed: [U, U, 8.5], seconds: [U, U, 45], durationSec: [U, U, 60],
    reps: [U, U, 8], actualReps: [U, U, 6]
  })
  if (r.chance(0.3)) o.sides = r.chance(0.9) ? { L: side(), R: side() } : r.pick([{ L: side() }, { L: 0, R: side() }, 'x', null])
  return o
}
const rows = n => Array.from({ length: n }, row)
const target = () => some(r, { sets: [U, 3], reps: [U, 5, 8], weight: [U, 60], mode: [U, U, 'time', 'cardio', 'x'], unit: [U, 'sec', 'min'], sec: [U, 30], min: [U, 10], speed: [U, 6], r: [U, 5] })
const entry = () => some(r, { id: [U, '0025'], target: [U, target, null], sets: [U, () => rows(Math.floor(r.next() * 5)), 'x'], mode: [U, 'time'], sec: [U, 40], reps: [U, 8] })
const N = 300
const nums = [U, 0, 1, 2, 3, 5, 7, 12, 13, 20, 100, -4, '6', 2.6, null]

write('workout-model', {
  phaseForSet: run(M.phaseForSet, Array.from({ length: N }, () => [row(), r.pick([U, 'work', 'warmup', 'x'])])),
  isWarmupRow: run(M.isWarmupRow, Array.from({ length: N }, () => [row()])),
  setType: run(M.setType, Array.from({ length: N }, () => [row()])),
  isFailureSet: run(M.isFailureSet, Array.from({ length: N }, () => [row()])),
  toggleFailure: run(M.toggleFailure, Array.from({ length: N }, () => [row()])),
  dropsOf: run(M.dropsOf, Array.from({ length: N }, () => [row()])),
  clustersOf: run(M.clustersOf, Array.from({ length: N }, () => [row()])),
  extraVolumeOf: run(M.extraVolumeOf, Array.from({ length: N }, () => [row()])),
  addDrop: run(M.addDrop, Array.from({ length: N }, () => [row(), r.pick([U, drop(), drop(), null])])),
  addCluster: run(M.addCluster, Array.from({ length: N }, () => [row(), r.pick([U, cluster(), cluster(), null])])),
  removeDropAt: run(M.removeDropAt, Array.from({ length: N }, () => [row(), r.pick([0, 1, 2, 5])])),
  removeClusterAt: run(M.removeClusterAt, Array.from({ length: N }, () => [row(), r.pick([0, 1, 2, 5])])),
  setDropAt: run(M.setDropAt, Array.from({ length: N }, () => [row(), r.pick([0, 1, 3]), drop()])),
  setClusterAt: run(M.setClusterAt, Array.from({ length: N }, () => [row(), r.pick([0, 1, 3]), cluster()])),
  nextDropWeight: run(M.nextDropWeight, Array.from({ length: N }, () => [r.pick([U, 0, 20, 60, 62.5, 100, 101.25, 7, '50', -10, null]), r.pick([U, 10, 20, 25, 0, 95, 0.5, '15', null]), r.pick([U, 0, 1, 2.5, 5, 1.25, '2.5', -1])])),
  nextBurstReps: run(M.nextBurstReps, Array.from({ length: 60 }, () => [r.pick(nums)])),
  splitBurstReps: run(M.splitBurstReps, Array.from({ length: 60 }, () => [r.pick(nums)])),
  isSideSet: run(M.isSideSet, Array.from({ length: N }, () => [row()])),
  hasCompletedWork: run(M.hasCompletedWork, Array.from({ length: N }, () => [row()])),
  completedVolumeOf: run(M.completedVolumeOf, Array.from({ length: N }, () => [row()])),
  makeSideSet: run(M.makeSideSet, Array.from({ length: N }, () => [r.chance(0.05) ? U : row()])),
  syncSideAggregate: run(M.syncSideAggregate, Array.from({ length: N }, () => [row()])),
  setSideField: run(M.setSideField, Array.from({ length: N }, () => [row(), r.pick(['L', 'R', 'X']), r.pick(['w', 'r', 'done', 'rir', 'rpe']), r.pick([null, U, 0, 50, 8, true, 2])])),
  sideFollows: run(M.sideFollows, Array.from({ length: N }, () => [row(), r.pick(['L', 'R']), r.pick(['w', 'r', 'rir'])])),
  setSideFieldMirrored: run(M.setSideFieldMirrored, Array.from({ length: N }, () => [row(), r.pick(['L', 'R']), r.pick(['w', 'r', 'rir']), r.pick([null, 0, 52.5, 9])])),
  toggleSide: run(M.toggleSide, Array.from({ length: N }, () => [row(), r.pick(['L', 'R', 'X'])])),
  addSideDrop: run(M.addSideDrop, Array.from({ length: N }, () => [row(), r.pick([U, 20, 10]), r.pick([U, 2.5, 5])])),
  removeSideDropAt: run(M.removeSideDropAt, Array.from({ length: N }, () => [row(), r.pick([0, 1, 4])])),
  setSideDropAt: run(M.setSideDropAt, Array.from({ length: N }, () => [row(), r.pick(['L', 'R']), r.pick([0, 1]), drop()])),
  addSideCluster: run(M.addSideCluster, Array.from({ length: N }, () => [row(), r.pick([U, 15, 20])])),
  removeSideClusterAt: run(M.removeSideClusterAt, Array.from({ length: N }, () => [row(), r.pick([0, 1, 4])])),
  setSideClusterAt: run(M.setSideClusterAt, Array.from({ length: N }, () => [row(), r.pick(['L', 'R']), r.pick([0, 1]), r.pick([0, 2, 5, '3', null])])),
  normalizeMode: run(M.normalizeMode, Array.from({ length: 80 }, () => [r.pick([U, 'reps', 'TIME', ' cardio', 'x', '', null, 3]), r.pick([U, 'time', 'x', null])])),
  modeForSet: run(M.modeForSet, Array.from({ length: N }, () => [row(), r.pick([U, target(), target(), null])])),
  modeForEntry: run(M.modeForEntry, Array.from({ length: N }, () => [entry(), r.pick([U, U, null, 'time', 'x'])])),
})
