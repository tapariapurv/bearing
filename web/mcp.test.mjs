// node mcp.test.mjs: checks the hosted get_today and time zones (India, -330 min)
import assert from 'node:assert'
const { run } = await import('./api/mcp.js')
const day = new Date(Date.now() + 330 * 6e4).toISOString().slice(0, 10), z = h => new Date(Date.parse(`${day}T00:00Z`) - 330 * 6e4 + h * 36e5).toISOString()
const d = { prefs: {}, goals: [], areas: [], sessions: [], journal: [], outbox: [],
  blocks: [{ id: 'B', title: 'Essay', start: z(10), end: z(11) }, { id: 'Y', title: 'Old', start: z(-14), end: z(-13) }],
  tasks: [{ id: '1', title: 'Late', due: z(-24), priority: 1 }, { id: '2', title: 'Today', due: z(0), priority: 4 }, { id: '3', title: 'Later', due: z(48), priority: 1 }, { id: '4', title: 'Done', due: z(0), done: true }] }
const t = run(d, 'get_today', { offset: -330 })
assert.equal(t.today, day)
assert.deepEqual(t.schedule.map(s => [s.title, s.start]), [['Essay', `${day} 10:00`]])
assert.deepEqual(t.due.map(x => x.title), ['Late', 'Today'])
assert.equal(t.due[1].due, day)
run(d, 'time_block', { id: '3', start: `${day}T15:00`, minutes: 30, offset: -330 })
assert.equal(run(d, 'get_schedule', { offset: -330 }).at(-1).start, `${day} 15:00`)
console.log('ALL PASSED')
