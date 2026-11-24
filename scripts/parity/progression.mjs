// Goldens for frontend/src/lib/progression.js: realistic training histories (every policy, misses, stalls,
// deloads, plan changes, two routines, bodyweight, assistance machines, owned dumbbells, timed holds, per side,
// back-off sets) and what the web prescribes next; plus a simulation that trains 30 sessions in a row on the
// engine's own prescriptions, which the Swift replays session by session.
import { rng, some, U, run, write, lib, IDS } from './lib.mjs'
const P = await lib('progression.js')
const H = await lib('history.js')
const { buildSessionEntries } = await lib('session-start.js').catch(() => ({}))
const r = rng(63)
const times = (n, f) => Array.from({ length: n }, f)
const N = 200

const KINDS = {
  bar: () => r.pick(IDS.bar), legs: () => r.pick(IDS.legs), db: () => r.pick(IDS.db), bw: () => r.pick(IDS.bw),
  assisted: () => r.pick(IDS.lever), cable: () => IDS.cable[0], unknown: () => 'nope', band: () => IDS.band[0]
}
const cfgFor = (id, kind) => {
  const prog = r.pick([U, 'linear', 'linear', 'greyskull', 'double', 'double', 'triple', 'triple', 'off', 'time', 'x'])
  const timed = r.chance(0.12)
  const c = some(r, {
    sets: [U, 2, 3, 3, 4, 5], reps: [U, 5, 8, 10, 12], weight: [U, 0, 20, 40, 60, 100], inc: [U, U, U, 1, 2, 2.5, 5],
    repsMin: [U, U, 6, 8], setsMax: [U, U, 4, 5, 12], repsMax: [U, U, 12, 15], deloadFactor: [U, U, 0.8, 0.95, 0.3],
    side: [U, U, U, U, true], bodyweight: [U, U, U, true, false], assisted: [U, U, U, U, true]
  })
  c.id = id
  if (prog) c.prog = prog
  if (timed) Object.assign(c, { mode: 'time', sec: r.pick([20, 30, 45]), prog: r.pick(['time', 'time', 'off', U]) })
  if (r.chance(0.08)) c.backoff = true
  return c
}
const S0 = () => some(r, {
  unit: [U, 'kg', 'lb'],
  dumbbells: [U, U, () => ({ kg: { weights: [2, 4, 6, 8, 10, 12.5, 15, 17.5, 20, 22.5, 25, 27.5, 30] }, lb: { weights: [5, 10, 15, 20, 25, 30, 35, 40, 45, 50] } })],
  dbLoad: [U, U, () => ({ [IDS.db[0]]: { mode: r.pick(['total', 'each']) } })]
})

// A history of `n` sessions of one exercise, built the way a lifter's log looks: steady weights with
// jumps, sometimes every rep, sometimes a miss, stamped plans, two routines, excluded sessions.
function historyOf(cfg, n) {
  const workouts = []
  let w = cfg.weight > 0 ? cfg.weight : r.pick([0, 20, 40, 60, 62.5, 80])
  const timed = cfg.mode === 'time'
  for (let i = 0; i < n; i++) {
    const sets = Number(cfg.sets) || 3
    const goal = Number(cfg.reps) || 8
    const rowReps = cfg.prog === 'triple' && r.chance(0.5) ? times(r.pick([sets, sets + 1]), () => r.pick([goal, goal - 2, goal + 1])) : U
    const target = some(r, { sets: [sets, sets, sets + 1], reps: [goal], weight: [w], repsMin: [cfg.repsMin], sec: [cfg.sec], mode: [cfg.mode], side: [cfg.side] })
    if (rowReps) target.rowReps = rowReps
    if (r.chance(0.1)) target.backoffStep = r.pick([2, 2.5])
    const quality = r.pick(['clean', 'clean', 'clean', 'miss', 'miss', 'bad', 'over'])
    const rows = times(rowReps ? rowReps.length : target.sets, k => {
      const g = rowReps ? rowReps[k] : goal
      const got = quality === 'clean' ? g : quality === 'over' ? g * 2 : quality === 'bad' ? Math.max(0, g - 4) : (k === 0 ? g : g - r.pick([0, 1, 2]))
      const row = timed ? { sec: quality === 'clean' ? cfg.sec : Math.max(0, cfg.sec - 10), w: 0, done: true }
        : { w: target.backoffStep ? Math.max(0, w - k * target.backoffStep) : w, r: got, done: r.chance(0.95) }
      if (cfg.side && !timed && r.chance(0.5)) {
        row.sides = { L: { w: row.w, r: Math.ceil(got / 2), done: row.done }, R: { w: row.w, r: Math.floor(got / 2), done: row.done } }
      }
      return row
    })
    if (r.chance(0.3)) rows.unshift({ w: Math.round(w / 2), r: goal, done: true, phase: 'warmup', warmup: true })
    const rid = r.pick(['r1', 'r1', 'r2', U])
    const entry = { id: cfg.id, sets: rows, target, ...(rid && r.chance(0.7) ? { rid } : {}) }
    if (r.chance(0.6)) entry.planned = r.chance(0.8) ? P.plannedOf(cfg) : { ...P.plannedOf(cfg), reps: goal + 2 }
    if (r.chance(0.05)) entry.noProg = true
    workouts.push({ id: 'w' + i, d: `2026-0${1 + (i % 9)}-${String(1 + (i % 28)).padStart(2, '0')}`, start: 1760000000000 + i * 86400000, routineIds: rid ? [rid] : [], entries: [entry] })
    if (quality === 'clean' && r.chance(0.7)) w = w + (r.chance(0.5) ? (Number(cfg.inc) || 2.5) : 0)
    if (quality === 'bad' && r.chance(0.3)) w = Math.round(w * 0.9 / 2.5) * 2.5
  }
  return workouts
}
const scenario = () => {
  const kind = r.pick(Object.keys(KINDS))
  const cfg = cfgFor(KINDS[kind](), kind)
  const S = { ...S0(), workouts: historyOf(cfg, r.pick([0, 1, 2, 3, 4, 5, 6, 8, 10])), exWeights: {} }
  const routine = r.pick([U, { id: 'r1' }, { id: 'r2', prog: r.pick(['double', 'greyskull']) }, { id: 'r3' }])
  return { S, cfg, routine }
}

const presc = run(P.nextPrescription, times(N * 6, () => { const s = scenario(); return [s.S, s.cfg, s.routine] }))
const apply = run((S, cfg, routine, step, floor) => {
  const rows = H.buildSets(S, cfg, { rid: routine?.id, planReps: true, step })
  return P.applyPrescription(rows, P.nextPrescription(S, cfg, routine), step, floor)
}, times(N * 3, () => { const s = scenario(); return [s.S, { ...s.cfg, warmupSets: r.pick([U, 0, 2]) }, s.routine, r.pick([U, 2.5, 5]), r.pick([U, 0, 20])] }))

// Thirty sessions in a row on the engine's own prescriptions. The lifter's capacity per session is drawn
// here and written into the golden, so the Swift side replays exactly the same sets.
function simulate() {
  const s = scenario()
  const S = { ...s.S, workouts: [] }
  const cfg = { ...s.cfg }
  const steps = []
  for (let i = 0; i < 30; i++) {
    const p = P.nextPrescription(S, cfg, s.routine)
    const rows = P.applyPrescription(H.buildSets(S, cfg, { rid: s.routine?.id, planReps: true }), p)
    const capacity = r.pick([0, 1, 1, 1, 2, 3])          // 0: misses reps, 1: exactly, 2+: beats it
    const logged = rows.map(row => {
      if (row.sides) return { ...row, done: true, sides: { L: { ...row.sides.L, done: true, r: capacity ? row.sides.L.r * capacity : Math.max(0, row.sides.L.r - 1) }, R: { ...row.sides.R, done: true, r: capacity ? row.sides.R.r * capacity : Math.max(0, row.sides.R.r - 1) } } }
      if (row.sec != null) return { ...row, done: true, sec: capacity ? row.sec : Math.max(0, row.sec - 5) }
      return { ...row, done: true, r: capacity ? (row.r || 0) * capacity : Math.max(0, (row.r || 0) - 1) }
    })
    S.workouts.push({ id: 's' + i, d: `2026-03-${String(1 + i).padStart(2, '0')}`, start: 1770000000000 + i * 86400000, routineIds: s.routine ? [s.routine.id] : [],
      entries: [{ id: cfg.id, sets: logged, target: { ...cfg }, planned: P.plannedOf(cfg), ...(s.routine ? { rid: s.routine.id } : {}) }] })
    steps.push({ capacity, p, rows })
  }
  return { S0: { ...s.S, workouts: [] }, cfg, routine: s.routine ?? null, steps }
}

write('progression', {
  nextPrescription: presc,
  buildAndApply: apply,
  readSession: run(P.readSession, times(N * 2, () => { const s = scenario(); const w = s.S.workouts[0]; return [w ? w.entries[0] : r.pick([U, null, {}]), r.pick([U, s.cfg])] })),
  sessionsFor: run(P.sessionsFor, times(N, () => { const s = scenario(); return [s.S, s.cfg.id, s.cfg, r.pick([U, 'r1', 'r2'])] })),
  stallCount: run((S, cfg, policy) => P.stallCount(P.sessionsFor(S, cfg.id, cfg), policy), times(N * 2, () => { const s = scenario(); return [s.S, s.cfg, r.pick(['linear', 'double', 'triple', 'greyskull'])] })),
  selectDeloadCandidate: run(a => P.selectDeloadCandidate(a), times(N * 2, () => [some(r, {
    currentWeight: [60, 62.5, 100, 20, 0, 13], targetWeight: [60, 62.5, 100, U], targetReps: [5, 8, 10, 12, U], step: [2.5, 5, 1, 0],
    factor: [U, 0.9, 0.8, 0.95, 2], reps: [U, 8, 12], repsMin: [U, U, 6, 8, null], perSide: [U, true, false],
    owned: [U, U, [2, 4, 6, 8, 10, 12.5, 15, 17.5, 20, 22.5, 25, 27.5, 30, 40, 50, 60]]
  })])),
  plannedOf: run(P.plannedOf, times(N, () => [r.pick([scenario().cfg, U, null, { mode: 'time', sec: 30, sets: '2' }])])),
  planChanged: run(P.planChanged, times(N, () => { const c = scenario().cfg; return [r.pick([P.plannedOf(c), { ...P.plannedOf(c), reps: 99 }, U, { sets: '3' }]), c] })),
  policyFor: run(P.policyFor, times(N, () => { const s = scenario(); return [s.cfg, s.routine, r.pick([U, 'reps', 'time', 'cardio', 'x'])] })),
  weightIncrement: run(P.weightIncrement, times(N, () => [r.pick([scenario().cfg, U, null]), r.pick([U, 'kg', 'lb'])])),
  epley1RM: run(P.epley1RM, times(80, () => [r.pick([0, 60, 62.5, -5, U, '100']), r.pick([0, 1, 5, 10, 0.5, U])])),
  deloadTarget1RM: run(P.deloadTarget1RM, times(80, () => [r.pick([60, 100, 0]), r.pick([5, 8, 1]), r.pick([U, 0.9, 0.8, 3]), r.pick([U, true])])),
  snapWeight: run(P.snapWeight, times(80, () => [r.pick([61.3, 62.4, 99.99, 0.04, -3]), r.pick([0, 2.5, 5, 1.25, -1])])),
  addStep: run(P.addStep, times(N, () => [r.pick([60, 61.3, 0, U, '50', -10]), r.pick([2.5, 5, -2.5, -100, 1]), r.pick([2.5, 5, 0, 1.25])])),
  stepWeight: run(P.stepWeight, times(80, () => [r.pick([60, 61.3, 0, U]), r.pick([2.5, 5]), r.pick([1, -1])])),
  deloadTo: run(P.deloadTo, times(80, () => [r.pick([60, 20, 2.5, 100, 7]), r.pick([2.5, 5, 1]), r.pick([U, 0.9, 0.5])])),
  tripleSetsOf: run(c => { const t = P.tripleSetsOf(c); return t }, times(80, () => [r.pick([scenario().cfg, U, { sets: '3', setsMax: 20 }, { sets: 0 }])])),
  simulate30: times(60, () => ({ args: [simulate()] })),
})
