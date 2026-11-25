// Goldens for routines in a loop (lib/queue.js, lib/rotation.js, history.js effectiveRoutineIds): passes just started,
// half done, done, pinned to a date, with a routine deleted since, a coach's queue that is not the loop, a strict one.
import { rng, some, U, run, write, lib } from './lib.mjs'
const Q = await lib('queue.js'), R = await lib('rotation.js'), H = await lib('history.js')
const r = rng(67)
const times = (n, f) => Array.from({ length: n }, f)
const N = 150
const noon = iso => new Date(iso + 'T12:00:00').getTime()
const day = k => { const d = new Date('2026-11-10T12:00:00'); d.setDate(d.getDate() + k); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}` }
const ROUT = [{ id: 'rA', name: 'Anterior' }, { id: 'rP', name: 'Posterior' }, { id: 'rF', name: 'Full Body' }, { id: 'rX', name: 'Arms' }]

const state = () => {
  const routines = ROUT.filter(() => r.chance(0.9)).map(x => ({ ...x, ex: [] }))
  const seq = r.pick([['rA', 'rP'], ['rA', 'rP', 'rF'], ['rP', 'rA'], ['rA', 'rA', 'rP'], ['rA', 'gone', 'rP'], []])
  const startK = r.pick([0, 3, 6, 9])
  const S = some(r, {
    rotation: [U, () => some(r, { id: ['rot1', 'rot1', U], sequence: [seq], label: [U, 'A/P', ''] })],
    scheduleMode: [U, 'rotation', 'week'],
    week: [U, () => ({ 1: r.pick(['rX', ['rX', 'rA'], 'rA']), 4: r.pick([['rF'], 'rP']) })],
  })
  S.routines = routines
  const rid = S.rotation?.id
  if (r.chance(0.8)) S.queue = some(r, {
    ids: [() => r.pick([seq, ['rA', 'rP'], ['rP', 'rA', 'rF'], ['rA', 'rA'], ['gone'], []])],
    since: [noon(day(startK)) - 3600000, noon(day(startK)), U],
    startsOn: [day(startK), day(startK), U, 5],
    label: [U, 'A/P', 'Coach W1'],
    rotationId: [rid, rid, 'coach', U],
    strict: [U, U, true]
  })
  if (r.chance(0.1)) S.queue = r.pick([null, { ids: 'x' }, []])
  S.workouts = times(Math.floor(r.next() * 7), i => {
    const k = startK - 2 + i * 2 + Math.floor(r.next() * 2)
    const id = r.pick(['rA', 'rP', 'rF', 'rX'])
    return some(r, {
      id: ['w' + i], d: [day(k), day(k), U], start: [noon(day(k)), noon(day(k)), U, '5'],
      routineIds: [[id], [id], [id, 'rX'], U], routineId: [U, id], name: [ROUT.find(x => x.id === id).name, 'Anterior + Arms', 'Freestyle']
    })
  })
  S.week ??= {}
  S.dayPlan = r.pick([{}, {}, { [day(startK + r.pick([2, 4, 15]))]: r.pick(['rP', 'rA', 'rest', 'rX']) }, { [day(1)]: 'rA', [day(20)]: 'rP' }])
  if (r.chance(0.2)) S.active = some(r, { start: [noon(day(15)), noon(day(30)), U], routineIds: [['rA'], ['rX']], backfill: [U, U, { durationMin: 30 }] })
  return S
}
// A pass this app runs with every session done (or all but one): what refilling, saving and starting over do then.
const completed = () => {
  const seq = r.pick([['rA', 'rP'], ['rA', 'rP', 'rF'], ['rP', 'rA']])
  const startK = r.pick([0, 4])
  const S = { routines: ROUT.map(x => ({ ...x, ex: [] })), week: {}, rotation: { id: 'rot1', sequence: seq, label: 'A/P' },
    queue: { ids: r.pick([seq, [...seq.slice(1), seq[0]]]), since: noon(day(startK)) - 1000, startsOn: day(startK), label: 'A/P', rotationId: 'rot1', ...(r.chance(0.2) ? { strict: true } : {}) },
    dayPlan: r.pick([{}, { [day(startK + 9)]: seq[0] }]) }
  const done = r.chance(0.8) ? seq : seq.slice(0, -1)
  S.workouts = done.map((id, i) => ({ id: 'c' + i, d: day(startK + 1 + i * 2), start: noon(day(startK + 1 + i * 2)), routineIds: [id], name: ROUT.find(x => x.id === id).name }))
  if (r.chance(0.3)) S.workouts.push({ id: 'old', d: day(startK - 3), start: noon(day(startK - 3)), routineIds: [seq[0]], name: 'x' })
  return S
}
const today = () => day(r.pick([0, 4, 8, 12, 15, 20]))
const now = () => noon(day(r.pick([12, 15, 16]))) + r.pick([0, 3600000])
// The web's mutators change S in place and some return a flag: both are recorded. A loop saved without an id gets
// the web's uid(): written as "<uid>", which the Swift side is given.
const m = fn => (s, ...a) => { const had = s.rotation?.id; const ret = fn(s, ...a); if (s.rotation && s.rotation.id !== had && had == null) { s.rotation.id = '<uid>'; if (s.queue?.rotationId && s.queue.rotationId !== had) s.queue.rotationId = '<uid>' }; return { s, ret: ret ?? null } }
const cases = (n, f) => times(n, f)

write('rotation', {
  queueOf: run(Q.queueOf, cases(N, () => [state()])),
  queueDone: run(Q.queueDone, cases(N, () => [state()])),
  queueRemaining: run(Q.queueRemaining, cases(N, () => [state()])),
  queueNext: run(Q.queueNext, cases(N * 2, () => { const t = today(); return [state(), r.pick([t, t, day(r.pick([0, 3, 6, 9, 15]))]), t] })),
  queueLiveOn: run(Q.queueLiveOn, cases(N, () => { const t = today(); return [state(), r.pick([t, day(9)]), t] })),
  pinState: run(Q.pinState, cases(N, () => [state(), r.pick(['rA', 'rP', 'rX', 'rest', U, null])])),
  queueView: run(Q.queueView, cases(N * 2, () => [state(), today()])),
  weekTally: run(Q.weekTally, cases(N, () => [state(), today()])),
  scheduleModeOf: run(R.scheduleModeOf, cases(N, () => [state()])),
  queueRecovery: run(R.queueRecovery, cases(N, () => [state()])),
  rotationIds: run(R.rotationIds, cases(N, () => [state()])),
  effectiveRoutineIds: run(H.effectiveRoutineIds, cases(N * 3, () => { const t = today(); return [state(), r.pick([t, t, day(r.pick([1, 2, 4, 9, 15, 20]))]), t] })),
  startPass: run(m(R.startPass), cases(N, () => [state(), today(), now()])),
  saveRotation: run(m(R.saveRotation), cases(N * 2, () => [state(), r.pick([['rA', 'rP'], ['rP', 'rA'], ['rA', 'rP', 'rF'], ['rA'], []]), r.pick(['A/P', '']), today(), now()])),
  stopPass: run(m(R.stopPass), cases(N, () => [state(), today()])),
  chooseRotation: run(m(R.chooseRotation), cases(N, () => [state(), today(), now()])),
  chooseFixedWeek: run(m(R.chooseFixedWeek), cases(N, () => [state(), today()])),
  startNewPass: run(m(R.startNewPass), cases(N, () => [state(), today(), now()])),
  refillAfter: run(m(R.refillAfter), cases(N * 3, () => { const S = state(); const w = r.pick([...S.workouts, { d: day(14), start: noon(day(14)), routineIds: [r.pick(['rA', 'rP', 'rF'])], name: 'x' }]); return [S, w, today(), now()] })),
  refillCompleted: run(m(R.refillAfter), cases(N * 2, () => { const S = completed(); return [S, r.pick(S.workouts), today(), now()] })),
  refillIfCompleted: run(m(R.refillIfComplete), cases(N, () => [completed(), today(), now()])),
  saveCompleted: run(m(R.saveRotation), cases(N, () => { const S = completed(); return [S, r.pick([S.rotation.sequence, ['rA', 'rP'], ['rP', 'rA', 'rF']]), 'A/P', today(), now()] })),
  viewCompleted: run(Q.queueView, cases(N, () => [completed(), today()])),
  effectiveCompleted: run(H.effectiveRoutineIds, cases(N, () => { const t = today(); return [completed(), t, t] })),
  refillIfComplete: run(m(R.refillIfComplete), cases(N * 2, () => [state(), today(), now()])),
})
