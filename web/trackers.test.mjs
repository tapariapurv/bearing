// node web/trackers.test.mjs — imports, two-way matching and work logs, against made-up answers. No network.
import assert from 'node:assert/strict'
import { sync, sendTime, logTarget, dirty, idFor, services, microsoftStart, microsoftDone } from './app/trackers.js'
import { isPublic, send } from './api/relay.js'
let log = []
const fake = routes => async r => { log.push(r); const hit = Object.entries(routes).find(([k]) => `${r.method} ${r.url}`.startsWith(k)); return hit ? { status: 200, text: JSON.stringify(typeof hit[1] === 'function' ? hit[1](r) : hit[1]) } : { status: 404, text: '' } }
const run = async (kind, v, routes, tasks = [], dropped) => (log = [], sync(kind, { key: 'k', ...v }, fake(routes), tasks, dropped, Date.UTC(2031, 0, 5)))
const firsts = {
  'GitHub': [{}, { 'GET https://api.github.com/issues': [{ title: 'Hi', html_url: 'u', url: 'https://api.github.com/r', state: 'open' }] }],
  'GitLab': [{ host: 'gl.example' }, { 'GET https://gl.example/api/v4/issues': [{ title: 'Hi', web_url: 'u', due_date: '2031-03-03', project_id: 1, iid: 2 }] }, 1],
  'Gitea': [{ host: 'gt.example' }, { 'GET https://gt.example/api/v1/repos/issues/search': [{ title: 'Hi', html_url: 'https://gt.example/a/b/issues/1', due_date: '2031-03-03T00:00:00Z' }] }, 1],
  'Linear': [{}, { 'POST https://api.linear.app/graphql': { data: { viewer: { assignedIssues: { nodes: [{ id: 'i', title: 'Hi', url: 'u', dueDate: '2031-03-03' }] } } } } }, 1],
  'Jira': [{ host: 'x.atlassian.net', user: 'a' }, { 'GET https://x.atlassian.net/rest/api/3/search/jql': { issues: [{ key: 'AB-1', fields: { summary: 'Hi', duedate: '2031-03-03' } }] } }, 1],
  'Trello': [{ user: 'a' }, { 'GET https://api.trello.com/1/members/me/cards': [{ id: 'c', name: 'Hi', url: 'u', due: '2031-03-03T10:00:00Z' }, { name: 'Done', url: 'v', dueComplete: true }] }, 1],
  'ClickUp': [{}, { 'GET https://api.clickup.com/api/v2/user': { user: { id: 1 } }, 'GET https://api.clickup.com/api/v2/team/9/task': { tasks: [{ id: 'z', name: 'Hi', url: 'u', due_date: String(+new Date(2031, 2, 3)) }] }, 'GET https://api.clickup.com/api/v2/team': { teams: [{ id: '9' }] } }, 1],
  'Asana': [{}, { 'GET https://app.asana.com/api/1.0/users/me': { data: { workspaces: [{ gid: '1' }] } }, 'GET https://app.asana.com/api/1.0/tasks': { data: [{ gid: '2', name: 'Hi', permalink_url: 'u', due_on: '2031-03-03' }] } }, 1],
  'monday.com': [{ id: '5' }, { 'POST https://api.monday.com/v2': { data: { boards: [{ items_page: { items: [{ id: '1', name: 'Hi', url: 'u', column_values: [{ id: 'd', type: 'date', text: '2031-03-03' }] }, { id: '2', name: 'x', url: 'v', column_values: [{ id: 's', type: 'status', text: 'Done' }] }] } }] } } }, 1],
  'Notion': [{ id: 'db' }, { 'POST https://api.notion.com/v1/databases/db/query': { results: [{ id: 'p', url: 'u', properties: { N: { type: 'title', title: [{ plain_text: 'Hi' }] }, D: { type: 'date', date: { start: '2031-03-03' } } } }] } }, 1],
  'Redmine': [{ host: 'r.example' }, { 'GET https://r.example/issues.json': { issues: [{ id: 3, subject: 'Hi', due_date: '2031-03-03' }] } }, 1],
  'OpenProject': [{ host: 'o.example' }, { 'GET https://o.example/api/v3/work_packages': { _embedded: { elements: [{ id: 3, subject: 'Hi', dueDate: '2031-03-03' }] } } }, 1],
  'Azure DevOps': [{ user: 'o', id: 'p' }, { 'POST https://dev.azure.com/o/p/_apis/wit/wiql': { workItems: [{ id: 3 }] }, 'GET https://dev.azure.com/o/p/_apis/wit/workitems': { value: [{ id: 3, fields: { 'System.Title': 'Hi', 'Microsoft.VSTS.Scheduling.DueDate': '2031-03-03T00:00:00Z' } }] } }, 1],
  'Nextcloud Deck': [{ host: 'n.example', user: 'a', id: '4' }, { 'GET https://n.example/index.php/apps/deck/api/v1.0/boards/4/stacks': [{ id: 1, cards: [{ id: 3, title: 'Hi', duedate: '2031-03-03T00:00:00Z' }, { id: 5, title: 'x', archived: true }] }] }, 1],
  'Fathom': [{}, { 'GET https://api.fathom.ai/external/v1/meetings': { items: [{ title: 'M', url: 'u', action_items: [{ description: 'Hi' }, { description: 'x', completed: true }] }] } }],
  'Google Tasks': [{}, { 'GET https://tasks.googleapis.com/tasks/v1/users/@me/lists': { items: [{ id: 'L' }] }, 'GET https://tasks.googleapis.com/tasks/v1/lists/L/tasks': { items: [{ id: 't', title: 'Hi', webViewLink: 'u', due: '2031-03-03T00:00:00.000Z', status: 'needsAction' }] } }, 1],
  'Microsoft To Do': [{ user: 'app' }, { 'POST https://login.microsoftonline.com/common/oauth2/v2.0/token': { access_token: 'a', refresh_token: 'new' }, 'GET https://graph.microsoft.com/v1.0/me/todo/lists/L/tasks': { value: [{ id: 't', title: 'Hi', status: 'notStarted', dueDateTime: { dateTime: '2031-03-03T00:00:00.0000000' } }] }, 'GET https://graph.microsoft.com/v1.0/me/todo/lists': { value: [{ id: 'L' }] } }, 1],
  'Microsoft Planner': [{ user: 'app' }, { 'POST https://login.microsoftonline.com/common/oauth2/v2.0/token': { access_token: 'a', refresh_token: 'new' }, 'GET https://graph.microsoft.com/v1.0/me/planner/tasks': { value: [{ id: 't', title: 'Hi', percentComplete: 0, dueDateTime: '2031-03-03T10:00:00Z' }, { id: 'x', title: 'x', percentComplete: 100 }] } }, 1],
  'Slack': [{}, { 'GET https://slack.com/api/reactions.list': { ok: true, items: [{ type: 'message', channel: 'C1', message: { ts: '1.2', text: 'Hi', reactions: [{ name: 'pushpin' }] } }, { type: 'message', channel: 'C1', message: { ts: '1.3', text: 'no', reactions: [{ name: 'eyes' }] } }] } }],
}
for (const { name } of services) {
  const [v, routes, due] = firsts[name], r = await run(name, v, routes)
  assert.deepEqual([r.add.length, r.add[0].title, r.add[0].due], [1, 'Hi', due ? '2031-03-03' : null], name)
  const t = { id: r.add[0].id, title: 'Hi', due: r.add[0].due, done: false, links: [r.add[0].url], origin: r.add[0].origin }
  const again = await run(name, v, routes, [t]); assert.deepEqual([again.add, again.change, again.problem], [[], [], null], name + ' again')
  assert.equal((await run(name, v, routes, [], [r.add[0].url])).add.length, 0, name + ' stays deleted')
  if (name.startsWith('Microsoft')) assert.deepEqual(r.v, { key: 'new', user: 'app' })
}
// Both ways, on GitLab.
const gl = { host: 'gl.example' }, row = o => ({ title: 'Hi', web_url: 'https://gl.example/a/b/-/issues/2', due_date: null, project_id: 1, iid: 2, state: 'opened', ...o }), one = 'https://gl.example/api/v4/projects/1/issues/2'
const o = { kind: 'GitLab', url: row().web_url, ref: one, title: 'Hi', due: null, done: false }, mine = c => [{ id: 'T', title: 'Hi', due: null, done: false, links: [o.url], origin: o, ...c }]
let r = await run('GitLab', gl, { 'GET https://gl.example/api/v4/issues': [row()], ['PUT ' + one]: {} }, mine({ done: true, title: 'Mine' }))
assert.deepEqual(JSON.parse(log.at(-1).body), { title: 'Mine', state_event: 'close' }); assert.deepEqual(r.change, [{ id: 'T', origin: { ...o, title: 'Mine', done: true } }])
r = await run('GitLab', { ...gl, back: 'off' }, { 'GET https://gl.example/api/v4/issues': [row()] }, mine({ done: true })); assert.ok(!log.some(l => l.method !== 'GET')); assert.equal(r.change.length, 0)
r = await run('GitLab', gl, { 'GET https://gl.example/api/v4/issues': [], ['GET ' + one]: row({ state: 'closed', due_date: '2031-01-02' }) }, mine()); assert.equal(r.change[0].done, true); assert.equal(r.change[0].due, '2031-01-02')
r = await run('GitLab', gl, { 'GET https://gl.example/api/v4/issues': [] }, mine()); assert.deepEqual(r.change, [{ id: 'T', origin: null }])
r = await run('GitLab', gl, { 'GET https://gl.example/api/v4/issues': [row()] }, mine({ origin: undefined })); assert.deepEqual([r.add.length, r.change[0].origin.ref], [0, one])
r = await run('GitLab', gl, { 'GET https://gl.example/api/v4/issues': [] }, mine({ origin: { ...o, ref: 'https://evil.example/x' } })); assert.match(r.problem, /isn't on GitLab/); assert.ok(!log.some(l => l.url.includes('evil')))
assert.ok(dirty(mine({ done: true })[0]) && !dirty(mine()[0]) && !dirty({ title: 'x' }))
// Slack: finishing takes the emoji off.
r = await run('Slack', {}, { ...firsts.Slack[1], 'POST https://slack.com/api/reactions.remove': { ok: true } }, [{ id: 'S', title: 'Hi', done: true, links: [], origin: { kind: 'Slack', url: 'https://slack.com/archives/C1/p12', ref: '["C1","1.2"]', title: 'Hi', due: null, done: false } }])
assert.deepEqual([log.at(-1).url, JSON.parse(log.at(-1).body)], ['https://slack.com/api/reactions.remove', { channel: 'C1', timestamp: '1.2', name: 'pushpin' }])
// Focus time.
const keys = { GitLab: { key: 'k', ...gl } }
assert.deepEqual(logTarget({ links: ['https://gl.example/a/b/-/issues/7'] }, keys), { kind: 'GitLab', ref: 'https://gl.example/api/v4/projects/a%2Fb/issues/7' })
assert.equal(logTarget({ links: ['https://evil.example/a/b/-/issues/7'] }, keys), null)
log = []; await sendTime('GitLab', keys.GitLab, fake({ POST: {} }), one, 1500, 't'); assert.deepEqual([log[0].url, log[0].body], [one + '/add_spent_time', '{"duration":"25m"}'])
log = []; await sendTime('ClickUp', { key: 'k' }, fake({ 'GET https://api.clickup.com': { id: 'z', team_id: '9' }, POST: {} }), 'z', 1500, 't', 9e6); assert.equal(JSON.parse(log[1].body).duration, 1500000)
// Microsoft sign-in, ids and the relay's address check.
assert.equal((await microsoftStart(fake({ POST: { device_code: 'd', user_code: 'ABC', verification_uri: 'u' } }), 'app')).code, 'ABC')
assert.equal(await microsoftDone(async () => ({ status: 400, text: '{"error":"authorization_pending"}' }), 'app', 'd'), null)
assert.match(idFor('a'), /^[0-9A-F]{8}-[0-9A-F]{4}-5[0-9A-F]{3}-8[0-9A-F]{3}-[0-9A-F]{12}$/); assert.notEqual(idFor('a'), idFor('b'))
for (const ip of ['127.0.0.1', '10.1.2.3', '169.254.169.254', '192.168.1.1', '172.20.0.1', '::1', '::ffff:10.0.0.1']) assert.ok(!isPublic(ip), ip)
assert.ok(isPublic('140.82.112.3'))
for (const url of ['http://example.com', 'https://127.0.0.1/', 'https://localhost/', 'https://[::1]/', 'https://2130706433/']) await assert.rejects(send({ url }), url)
console.log('TRACKERS PASSED')
