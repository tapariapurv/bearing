// node --test coach.test.mjs: what the coach notices, and how its replies and visuals come out
import assert from 'node:assert'; import fs from 'node:fs'
import { signals, system, parts, visual, svg } from './app/coach.js'
const now = Date.parse('2026-11-25T15:00:00Z'), z = 300, D = 864e5, iso = (n, h = 0) => new Date(now - n * D + h * 36e5).toISOString() // 10:00 in New York
const s = (n, h, min, distractions = 0, goalID) => ({ id: `${n}${h}`, title: 'Work', start: iso(n, h), seconds: min * 60, pausedSeconds: 0, distractions, goalID })
const d = {
  prefs: { coachNotes: 'Call me Sam', coachReadsJournal: false }, journal: [{ id: '2026-11-24', text: 'a private line' }],
  goals: [{ id: 'G', title: 'Thesis', weeklyHours: 8, level: 'Core' }], habits: [{ name: 'Read', days: ['2026-11-12', '2026-11-13', '2026-11-14', '2026-11-15'] }],
  tasks: [{ id: 'T1', title: 'Send form', due: iso(3) }, { id: 'T2', title: 'Outline', done: true, doneAt: iso(1), goalID: 'G' }],
  sessions: [s(1, 0, 15, 2, 'G'), s(2, 0, 15, 2), s(3, 0, 15, 2), s(4, 0, 15, 2)], reflections: [{ id: '2026-11-24', ratings: [], missed: ['Gym'] }, { id: '2026-11-23', ratings: [], missed: ['Gym'] }],
}
const sig = signals(d, now, z).join('\n')
for (const x of ['"Send form", by 3 days', '"Thesis" got 0.3 h', '8.0 distractions per hour', 'average 15 minutes', '"Gym" was planned and not done 2 times', '"Read" is slipping', 'No one thing', 'Finished 1 task']) assert(sig.includes(x), `${x}\n---\n${sig}`)
assert.deepEqual(signals({}, now, z), ['No one thing is chosen for today.'])
const sys = system(d, now, z)
for (const x of ['Wednesday 2026-11-25 10:00', 'Call me Sam', '[T1] Send form', 'Outline [Thesis]']) assert(sys.includes(x), x)
assert(!sys.includes('a private line'), 'the journal stays out when switched off')

const p = parts('Hi **Sam**\n## Plan\n- one\n2. two\n<visual>{"type":"bars","title":"A","unit":"h","items":[{"label":"<b>x</b>","value":"3","target":8}]}</visual>\nDone <remember>x</remember>\n<actions>{"summary":"s"}</actions>')
assert.deepEqual(p.map(x => x.k), ['p', 'h', 'li', 'ol', 'v', 'p']); assert.equal(p.at(-1).text, 'Done')
assert.deepEqual(parts('Hi\n<visual>{"type":"ba').map(x => x.k), ['p']); assert.deepEqual(parts('Hi <vis').map(x => x.text), ['Hi'])
assert.equal(visual('nope'), null); assert.equal(visual({ type: 'line', items: [{ value: 1 }] }), null); assert.equal(visual({ type: 'timeline', items: [{ label: 'x', start: '25:00' }] }), null)
const pics = [p[4].v, visual({ type: 'stats', title: 'This week', items: [{ label: 'Focus', value: '9.5 h', note: '2 h more than last week' }, { label: 'Tasks done', value: 14, note: '4 on time' }, { label: 'Quality', value: 82 }] }),
  visual({ type: 'bars', title: 'Focus this week', unit: 'h', items: [{ label: 'Thesis', value: 3.5, target: 8 }, { label: 'Biology', value: 6, target: 5 }, { label: 'Reading', value: 0 }] }),
  visual({ type: 'line', title: 'Focus per day', unit: 'h', items: ['Thu', 'Fri', 'Sat', 'Sun', 'Mon', 'Tue', 'Wed'].map((label, i) => ({ label, value: [2, 3, 1, 0, 4.5, 3, 2.5][i] })) }),
  visual({ type: 'timeline', title: 'Today', items: [{ label: 'Thesis draft', start: '9:00', end: '10:30', note: 'deep work' }, { label: 'Lecture', start: '11:00' }] })].map(v => svg(v))
for (const x of pics) assert(!/NaN|undefined|<b>/.test(x), x)
process.env.OUT && fs.writeFileSync(process.env.OUT, `<body style="margin:30px;width:640px">${pics.slice(1).join('<br><br>')}`)

// The coach's tools: lookups read but never write or show a private journal, and a reply's changes reach the tasks they name
{
  const C = await import('./core.js'), { guide, look, run, talk } = await import('./tools.js'), id = '1A2B3C4D-0000-4000-8000-000000000001', b = '9A2B3C4D-0000-4000-8000-000000000002'
  const x = C.fill({ prefs: { coachReadsJournal: false }, journal: [{ id: '2026-11-24', text: 'secret zebra' }], captures: [{ id: 'N', date: iso(1), title: 'Zebra', text: 'stripes' }], blocks: [{ id: b, title: 'Gym', start: iso(0), end: iso(0, 1) }],
    tasks: [{ id, title: 'Zebra essay', notes: '', priority: 1 }], chat: [{ id: 'M', role: 'assistant', text: `Ok.<actions>${JSON.stringify({ tasks: [{ title: 'Read', due: '2026-12-01' }], changes: [{ action: 'remove', title: 'Gym', blockId: '9a2b3c4d' }], tools: [{ name: 'update_task', args: { id: '1a2b3c4d', due: '2026-12-02', priority: 4 } }, { name: 'delete_task', args: { id: 'FFFFFFFF' } }, { name: 'start_focus' }, { name: 'search', args: { query: 'x' } }] })}</actions>` }] })
  assert(system(x, now, z).includes('[1A2B3C4D] Zebra essay')); assert(!guide(x).includes('get_journal') && guide(x).includes('update_task('))
  const got = look(x, '<look>[{"name":"search","args":{"query":"zebra"}},{"name":"get_journal"},{"name":"delete_task","args":{"id":"1A2B3C4D"}}]</look>', { tz: 'UTC' })
  assert(got.includes('stripes') && got.includes('Zebra essay') && !got.includes('secret'), got); assert.equal(x.tasks.length, 1); assert.equal(look(x, 'Hi'), null)
  assert(system(x, now, z).includes('id') && /Update task: Zebra essay, due 2026-12-02.*: not applied/.test(system(x, now, z)))
  run(x, 'apply_coach', { id: 'M', tz: 'America/New_York' })
  const t = C.task(x, id), n = x.tasks.find(t => t.title === 'Read'); assert.equal(t.priority, 4); assert.equal(+new Date(t.due), Date.parse('2026-12-02T05:00Z')); assert.equal(+new Date(n.due), Date.parse('2026-12-01T05:00Z')); assert.equal(x.blocks.length, 0)
  assert.match(x.chat[0].failed, /delete task.*start focus.*search/); assert(system(x, now, z).includes('applied, but failed: delete task'))
  let n2 = 0; assert.equal(await talk(x, [], async m => ++n2 < 3 ? '<look>{"name":"search","args":{"query":"zebra"}}</look>' : `after ${m.length}`), 'after 4')
  assert.deepEqual(parts('<look>[{"name":"search"}]</look>'), [])
}

// A person's own key: it goes only to the service they picked, and never comes back in an error that syncs with the chat
{
  const { PROVIDERS, own, refusal } = await import('./app/coach.js'), msgs = [{ role: 'system', content: 'S' }, { role: 'assistant', content: 'Hi' }, { role: 'user', content: 'Yo' }]
  const csp = JSON.parse(fs.readFileSync(new URL('../windows/src-tauri/tauri.conf.json', import.meta.url))).app.security.csp
  for (const [id, [, base]] of Object.entries(PROVIDERS)) {
    const [url, o] = own({ id, key: 'K9', model: 'm' }, msgs, true), b = JSON.parse(o.body)
    assert.equal(url, base + '/chat/completions'); assert(!(url + o.body).includes('K9')); assert(JSON.stringify(o.headers).includes('K9'))
    assert.deepEqual(b.messages.map(m => m.role), ['system', 'user', 'assistant', 'user']); assert.equal(b.max_tokens, id === 'anthropic' ? 4096 : undefined)
    assert(csp.includes(new URL(url).origin), `the Windows and Linux apps may not reach ${url}`); assert.equal(own({ id, key: 'K9' })[1].method, undefined)
  }
  assert.equal(refusal({ error: { message: 'Bad key K9' } }, { id: 'openai', key: 'K9' }, 401), 'OpenAI (ChatGPT): Bad key …')
  for (const j of [[{ error: { message: 'no' } }], { error: 'no' }, { detail: 'no' }]) assert.equal(refusal(j, { id: 'google', key: 'K9' }, 400), 'Google (Gemini): no')
  assert.equal(refusal({}, { id: 'groq', key: 'K9' }, 500), 'Groq: 500')
}
