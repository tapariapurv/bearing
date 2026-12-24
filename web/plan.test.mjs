// node web/plan.test.mjs: scheduling, estimates, filters and habits in core.js
import assert from 'node:assert/strict'
import * as C from './core.js'
const at = (h, m = 0, day = 6) => new Date(2026, 0, day, h, m) // Tue 6 Jan 2026
const D = (x = {}) => C.fill({ tasks: [], ...x }), blk = (d, s, m, taskID, title = 'x') => C.addBlock(d, { title, start: s, minutes: m, taskID })
let d = D({ prefs: { buffer: 15 } }); blk(d, at(10), 60)
assert.equal(+C.nextFree(d, 60, at(9)), +at(11, 15)); assert.equal(+C.nextFree(d, 45, at(9)), +at(9))
d = D({ prefs: { hours: { 2: [0, 0], 3: [12, 14] } }, areas: [{ id: 'A', name: 'a', hours: [18, 20] }] })
assert.equal(+C.nextFree(d, 60, at(9)), +at(12, 0, 7)); assert.equal(+C.nextFree(d, 60, at(9), 'A'), +at(18))
d = D(); blk(d, at(10), 60); blk(d, at(12), 420); let t = C.addTask(d, { title: 'Essay' }); C.updateTask(d, t, { estimate: 150, tags: ['Deep'] })
let m = C.splitTask(d, t, at(9)); assert.deepEqual(m.map(b => [+new Date(b.start), (new Date(b.end) - new Date(b.start)) / 6e4]), [[+at(9), 60], [+at(11), 60], [+at(9, 0, 7), 30]])
assert.equal(C.splitTask(d, t, at(9)).length, 0)
d = D(); t = C.addTask(d, { title: 'a' }); const fixed = blk(d, at(10), 60), b = blk(d, at(10, 30), 60, t.id)
assert.equal(C.reflow(d, { now: at(9) }), 1); assert.equal(+new Date(b.start), +at(11)); assert.equal(+new Date(fixed.start), +at(10)); assert.equal(C.reflow(d, { now: at(9) }), 0)
d = D(); t = C.addTask(d, { title: 'a' }); const u = C.addTask(d, { title: 'b' }); blk(d, at(9), 120, t.id); const nx = blk(d, at(13), 60, u.id)
assert.equal(C.finishEarly(d, t, at(10)), 1); assert.equal(+new Date(nx.start), +at(10))
d = D(); for (const n of [30, 50, 90]) { const x = C.addTask(d, { title: `Read chapter ${n}` }); x.done = true; x.estimate = n }
assert.equal(C.suggestMinutes(d, 'Read chapter 9'), 50); assert.equal(C.suggestMinutes(d, 'Laundry'), null)
d = D({ prefs: { capacity: 60 } }); t = C.addTask(d, { title: 'Essay draft', due: at(0) }); t.estimate = 90; assert.deepEqual(C.workload(d, at(8)), { planned: 90, limit: 60, over: true })
t.tags = ['Deep']; t.priority = 4
assert.ok(C.matches(t, '#deep p1 today essay', at(8))); assert.ok(!C.matches(t, 'overdue', at(8))); assert.ok(!C.matches(t, '<30m', at(8))); assert.ok(C.matches(t, '', at(8)))
assert.equal(C.quadrant(t, at(8)), 0); assert.equal(C.quadrant({ priority: 1 }, at(8)), 3)
assert.equal(C.streak(['2026-01-05', '2026-01-04', '2026-01-02'], at(8)), 2)
d.sessions = [{ title: '=1+1, "x"', start: at(9), seconds: 1500 }]; assert.match(C.timesheet(d), /2026-01-06,09:00,25,"'=1\+1, ""x""",,$/)
// Time zones, over a daylight saving change too
assert.equal(C.zoneOffset('Asia/Kolkata', Date.UTC(2026, 0, 5)), 330); assert.equal(C.iso(C.inZone(Date.UTC(2026, 2, 8, 9), 'America/New_York')), '2026-03-08T13:00:00Z'); assert.equal(C.iso(C.inZone(Date.UTC(2026, 2, 7, 9), 'America/New_York')), '2026-03-07T14:00:00Z')
const z = C.zoned('Call Ana 3pm London', new Date(2026, 6, 1)); assert.equal(z.title, 'Call Ana'); assert.equal(C.iso(z.start), '2026-07-01T14:00:00Z')
assert.equal(C.iso(C.zoned('Sync at 9:30 new york', new Date(2026, 0, 5)).start), '2026-01-05T14:30:00Z'); for (const s of ['Read 3 chapters', 'Lunch 1pm', 'Run 5 km', 'Call 13pm London', 'Essay 3pm library']) assert.equal(C.zoned(s), null, s)
const s = { blocks: [{ start: '2026-01-05T14:00:00Z', end: '2026-01-05T15:00:00Z' }, { done: true, start: '2026-01-05T14:00:00Z', end: '2026-01-05T15:00:00Z' }] }; C.shiftZone(s, 'America/New_York', 'Asia/Tokyo', 0); assert.equal(s.blocks[0].start, '2026-01-05T00:00:00Z'); assert.equal(s.blocks[1].start, '2026-01-05T14:00:00Z')
console.log('plan ok')
