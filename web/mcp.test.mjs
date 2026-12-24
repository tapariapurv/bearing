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
// Due times land on the user's day and clock, across daylight saving too
for (const [tz, day, utc] of [['Asia/Kolkata', '2027-01-05', '2027-01-05T11:30:00Z'], ['America/New_York', '2027-01-05', '2027-01-05T22:00:00Z'], ['America/New_York', '2027-07-05', '2027-07-05T21:00:00Z']]) {
  const a = run(d, 'add_task', { title: 'T', due: day, time: '17:00', tz }), t = d.tasks.find(x => x.id === a.id)
  assert.deepEqual([a.due, a.time, t.due], [day, '17:00', utc])
  assert.equal(run(d, 'update_task', { id: a.id, due: '2027-07-09', tz }).time, '17:00') // a new day keeps the time
  assert.equal(run(d, 'update_task', { id: a.id, title: 'U', tz }).time, '17:00')
  const c = run(d, 'update_task', { id: a.id, time: '', tz }); assert.deepEqual([c.due, c.time], ['2027-07-09', undefined])
  assert.equal(run(d, 'update_task', { id: a.id, due: '', tz }).due, undefined)
}
const late = run(d, 'add_task', { title: 'Late one', due: '2027-01-05', time: '21:00', tz: 'America/New_York' })
assert.ok(run(d, 'list_tasks', { due_before: '2027-01-05', tz: 'America/New_York' }).some(t => t.id === late.id && t.due === '2027-01-05'))
assert.equal(run(d, 'add_task', { title: 'Plain', due: '2027-01-05' }).due, '2027-01-05')
assert.throws(() => run(d, 'add_task', { title: 'Bad', due: '2027-01-05', time: '25:00', tz: 'UTC' }))
// Rituals: the user's own day and working hours, wherever the server is
const now = Date.now; let tick = now(); Date.now = () => tick++   // a clock that moves between reads must not shift the plan
for (const tz of ['Asia/Kolkata', 'America/New_York']) {
  const r = { prefs: {}, goals: [], areas: [], sessions: [], journal: [], outbox: [], blocks: [], tasks: [] }, day = new Date().toLocaleDateString('sv-SE', { timeZone: tz })
  const hour = b => +new Date(b.start).toLocaleTimeString('sv-SE', { timeZone: tz }).slice(0, 2), date = b => new Date(b.start).toLocaleDateString('sv-SE', { timeZone: tz })
  run(r, 'set_one_thing', { title: 'Thesis', tz }); run(r, 'set_one_thing', { title: 'Thesis', tz })
  assert.equal(r.tasks.length, 1); assert.equal(r.oneThing.day, day); assert.equal(run(r, 'get_today', { tz }).due[0].due, day)
  for (const b of r.blocks) assert.equal(date(b), day)
  run(r, 'save_week_review', { wins: ['A', ' '], top: ['X', 'Y', 'Z', 'W'], tz }); run(r, 'save_week_review', { wins: ['A'], top: ['X', 'Y', 'Z'], tz })
  const held = r.blocks.filter(b => 'XYZ'.includes(b.title))
  assert.ok(r.blocks.every(b => /:(00|15|30|45):00Z$/.test(b.start)), JSON.stringify(r.blocks.map(b => b.start)))
  assert.equal(held.length, 3); for (const b of held) assert.ok(hour(b) >= 9 && hour(b) < 19 && date(b) > day, `${tz} ${b.start}`)
  assert.deepEqual(run(r, 'save_life_check', { scores: { Work: 3, Joy: 12, Nope: 1 }, tz }).scores, { Work: 3, Joy: 10 })
  assert.deepEqual(run(r, 'get_rituals', { tz }).life_check.lowest, ['Work'])
}
Date.now = now
console.log('ALL PASSED')
// connect: a PKCE code round trip, and the token api/mcp.js accepts
process.env.GOOGLE_SA = JSON.stringify({ private_key: 'test' })
const c = await import('./api/connect.js'), crypto = await import('node:crypto')
const acct = { prefs: { agentKey: 'k'.repeat(64) } }, tok = c.accessToken('a@b.co', acct), mac = tok.split('_').pop()
assert.ok(c.checkToken('a@b.co', acct, mac))
assert.ok(!c.checkToken('a@b.co', { prefs: { agentKey: 'j'.repeat(64) } }, mac)) // a new remote key signs it out
const verifier = 'v'.repeat(50), challenge = crypto.createHash('sha256').update(verifier).digest('base64url')
const p = Buffer.from(JSON.stringify({ e: 'a@b.co', c: challenge, x: Date.now() + 6e4 })).toString('base64url')
const res = () => { const r = { status: n => (r.code = n, r), json: o => (r.body = o, r) }; return r }
let r = await c.default({ method: 'POST', body: { grant_type: 'authorization_code', code: `${p}.${c.sign(p)}x`, code_verifier: verifier } }, res())
assert.equal(r.body.error, 'invalid_grant') // tampered code
r = await c.default({ method: 'POST', body: { grant_type: 'authorization_code', code: `${p}.${c.sign(p)}`, code_verifier: 'wrong' } }, res())
assert.equal(r.body.error, 'invalid_grant') // wrong verifier
console.log('CONNECT PASSED')

// The coach over MCP: applying a reply's changes lands on the caller's clock, once, and the chat reads back.
{
  const C = await import('./core.js'), { ask } = await import('./api/mcp.js'), z = { tz: 'Asia/Kolkata' }
  const c = C.fill({ chat: [{ id: 'M1', role: 'assistant', text: 'Ok.\n<visual>{"type":"stats","items":[{"label":"Done","value":4}]}</visual>\n<actions>{"changes":[{"action":"add","title":"Write","day":"2026-01-05","start":"09:00","minutes":30}],"tasks":[{"title":"Call Sam"}]}</actions>' }] })
  const got = (await ask(c, {}, { visuals: 'dark', ...z })).messages[0]
  assert.equal(got.text, 'Ok.\n\n![](visual:0)'); assert.equal(got.svgs.length, 1); assert.equal(got.actions.length, 2); assert.equal(got.applied, false)
  run(c, 'apply_coach', { id: 'M1', ...z })
  assert.equal(c.blocks[0].start, '2026-01-05T03:30:00Z'); assert.equal(c.tasks[0].title, 'Call Sam')
  assert.throws(() => run(c, 'apply_coach', { id: 'M1', ...z }), /Already/)
}
