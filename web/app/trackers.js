// Other task apps: bring open tasks in, keep them matched both ways, and send focus time back.
// One file for every platform. The web apps import it and reach the services through /api/relay; the Mac and iPhone
// apps run it in JavaScriptCore with their own network call. So: no URL, btoa, setTimeout or DOM in here.
// `http({ method, url, headers, body })` answers `{ status, text }`. Keys arrive in `v` and are never kept here.

const enc = encodeURIComponent
const day = s => typeof s === 'string' && /^\d{4}-\d\d-\d\d/.test(s) ? s.slice(0, 10) : null // the written day, not shifted by time zone
const pad = n => String(n).padStart(2, '0')
const localDay = ms => { const d = new Date(+ms); return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}` }
const midnight = s => { const [y, m, d] = s.split('-'); return +new Date(+y, m - 1, +d) }
function b64(s) {
  const A = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/', b = unescape(enc(s)); let o = ''
  for (let i = 0; i < b.length; i += 3) { const n = b.charCodeAt(i) << 16 | (b.charCodeAt(i + 1) || 0) << 8 | (b.charCodeAt(i + 2) || 0); o += A[n >> 18] + A[n >> 12 & 63] + (i + 1 < b.length ? A[n >> 6 & 63] : '=') + (i + 2 < b.length ? A[n & 63] : '=') }
  return o
}
const basic = (u, p) => ({ authorization: 'Basic ' + b64(`${u}:${p}`) }), bearer = k => ({ authorization: 'Bearer ' + k })
const host = s => { const h = String(s || '').trim().replace(/\/+$/, ''); return h.includes('://') ? h : 'https://' + h }
const form = o => Object.entries(o).map(([k, x]) => `${k}=${enc(x)}`).join('&')
const worked = (m, title) => `Worked ${m >= 60 ? `${Math.floor(m / 60)} h ${m % 60} min` : `${m} min`} on this in Bearing.`
const HOST = ['host', 'Server address'], GRAPH = 'https://graph.microsoft.com/v1.0', MSLOGIN = 'https://login.microsoftonline.com/common/oauth2/v2.0'
const path = (link, base) => link.startsWith(base + '/') ? link.slice(base.length + 1).split(/[?#]/)[0].split('/') : null
const num = s => /^\d+$/.test(s || '') ? s : null
const DONE = 'done', ALL = ['title', 'due', 'done']

// Each service: list(c) and one(c, ref) give items, set(c, ref, change, now) writes back, log(c, ref, minutes, title, at) sends time,
// at(link, c) reads a ref out of a pasted link. `can` says which fields go both ways.
const S = {
  'GitHub': {
    key: 'Personal access token', head: v => bearer(v.key), can: ['title', 'done'],
    item: i => ({ title: i.title, url: i.html_url, done: i.state === 'closed', ref: i.url }),
    async list(c) { return (await c.get('https://api.github.com/issues', { filter: 'assigned', state: 'open', per_page: 100 })).map(this.item) },
    async one(c, r) { return this.item(await c.get(r)) },
    set: (c, r, ch) => c.send('PATCH', r, { ...ch.title && { title: ch.title }, ...ch.done !== undefined && { state: ch.done ? 'closed' : 'open' } }),
    at: l => { const p = path(l, 'https://github.com'); return p && num(p[3]) && /^(issues|pull)$/.test(p[2]) ? `https://api.github.com/repos/${p[0]}/${p[1]}/issues/${p[3]}` : null },
    log: (c, r, m) => c.send('POST', r + '/comments', { body: worked(m) }) },
  'GitLab': {
    fields: [HOST], key: 'Personal access token', head: v => ({ 'private-token': v.key }), can: ALL,
    item: (i, c) => ({ title: i.title, url: i.web_url, due: day(i.due_date), done: i.state === 'closed', ref: `${c.h}/api/v4/projects/${i.project_id}/issues/${i.iid}` }),
    async list(c) { return (await c.get(c.h + '/api/v4/issues', { scope: 'assigned_to_me', state: 'opened', per_page: 100 })).map(i => this.item(i, c)) },
    async one(c, r) { return this.item(await c.get(r), c) },
    set: (c, r, ch) => c.send('PUT', r, { ...ch.title && { title: ch.title }, ...ch.due !== undefined && { due_date: ch.due || '' }, ...ch.done !== undefined && { state_event: ch.done ? 'close' : 'reopen' } }),
    at: (l, c) => { const p = path(l, c.h), i = p?.indexOf('-'); return i > 0 && num(p.at(-1)) ? `${c.h}/api/v4/projects/${enc(p.slice(0, i).join('/'))}/issues/${p.at(-1)}` : null },
    log: (c, r, m) => c.send('POST', r + '/add_spent_time', { duration: m + 'm' }) },
  'Gitea': {
    fields: [HOST], key: 'API key', head: v => ({ authorization: 'token ' + v.key }), can: ALL,
    item: (i, c) => ({ title: i.title, url: i.html_url, due: day(i.due_date), done: i.state === 'closed', ref: S.Gitea.at(i.html_url, c) }),
    async list(c) { return (await c.get(c.h + '/api/v1/repos/issues/search', { assigned: true, state: 'open', type: 'issues', limit: 50 })).map(i => this.item(i, c)) },
    async one(c, r) { return this.item(await c.get(r), c) },
    set: (c, r, ch) => c.send('PATCH', r, { ...ch.title && { title: ch.title }, ...ch.due !== undefined && (ch.due ? { due_date: ch.due + 'T00:00:00Z' } : { unset_due_date: true }), ...ch.done !== undefined && { state: ch.done ? 'closed' : 'open' } }),
    at: (l, c) => { const p = path(l, c.h); return p?.length === 4 && num(p[3]) ? `${c.h}/api/v1/repos/${p[0]}/${p[1]}/issues/${p[3]}` : null },
    log: (c, r, m) => c.send('POST', r + '/times', { time: m * 60 }) },
  'Linear': {
    key: 'API key', head: v => ({ authorization: v.key }), can: ALL,
    item: i => ({ title: i.title, url: i.url, due: day(i.dueDate), done: /^(completed|canceled)$/.test(i.state?.type), ref: i.id }),
    ql: (c, query, variables) => c.ql('https://api.linear.app/graphql', query, variables),
    async list(c) { return (await this.ql(c, '{ viewer { assignedIssues(first: 100, filter: { state: { type: { nin: ["completed", "canceled"] } } }) { nodes { id title url dueDate state { type } } } } }')).viewer.assignedIssues.nodes.map(this.item) },
    async one(c, r) { return this.item((await this.ql(c, 'query($id: String!) { issue(id: $id) { id title url dueDate state { type } } }', { id: r })).issue) },
    async set(c, r, ch) {
      const input = { ...ch.title && { title: ch.title }, ...ch.due !== undefined && { dueDate: ch.due } }
      if (ch.done !== undefined) {
        const s = (await this.ql(c, 'query($id: String!) { issue(id: $id) { team { states { nodes { id type position } } } } }', { id: r })).issue.team.states.nodes.sort((a, b) => a.position - b.position)
        input.stateId = (ch.done ? s.find(x => x.type === 'completed') : s.find(x => x.type === 'unstarted') || s[0])?.id
      }
      await this.ql(c, 'mutation($id: String!, $input: IssueUpdateInput!) { issueUpdate(id: $id, input: $input) { success } }', { id: r, input })
    },
    at: l => { const p = path(l, 'https://linear.app'); return p?.[1] === 'issue' ? p[2] : null },
    log(c, r, m) { return this.ql(c, 'mutation($input: CommentCreateInput!) { commentCreate(input: $input) { success } }', { input: { issueId: r, body: worked(m) } }) } },
  'Jira': {
    fields: [['host', 'Site address, like name.atlassian.net'], ['user', 'Account email']], key: 'API key', head: v => basic(v.user, v.key), can: ALL,
    item: (i, c) => ({ title: i.fields?.summary, url: `${c.h}/browse/${i.key}`, due: day(i.fields?.duedate), done: i.fields?.status?.statusCategory?.key === DONE, ref: `${c.h}/rest/api/3/issue/${i.key}` }),
    async list(c) { return (await c.get(c.h + '/rest/api/3/search/jql', { jql: 'assignee = currentUser() AND statusCategory != Done', fields: 'summary,duedate,status', maxResults: 100 })).issues.map(i => this.item(i, c)) },
    async one(c, r) { return this.item(await c.get(r, { fields: 'summary,duedate,status' }), c) },
    async set(c, r, ch) {
      const fields = { ...ch.title && { summary: ch.title }, ...ch.due !== undefined && { duedate: ch.due } }
      if (Object.keys(fields).length) await c.send('PUT', r, { fields })
      if (ch.done === undefined) return
      const t = (await c.get(r + '/transitions')).transitions.find(t => (t.to?.statusCategory?.key === DONE) === ch.done)
      if (!t) throw Error('Jira has no step that does this from its current status.')
      await c.send('POST', r + '/transitions', { transition: { id: t.id } })
    },
    at: (l, c) => { const p = path(l, c.h); return p?.[0] === 'browse' && p[1] ? `${c.h}/rest/api/3/issue/${p[1]}` : null },
    log: (c, r, m, _, now) => c.send('POST', r + '/worklog', { timeSpentSeconds: m * 60, started: new Date(now).toISOString().replace('Z', '+0000') }) },
  'Trello': {
    fields: [['user', 'API key']], key: 'Token', head: v => ({ authorization: `OAuth oauth_consumer_key="${v.user}", oauth_token="${v.key}"` }), can: ALL,
    item: i => ({ title: i.name, url: i.url, due: day(i.due), notes: i.desc, done: !!i.dueComplete || !!i.closed, ref: i.id }), F: 'name,due,dueComplete,closed,url,desc',
    async list(c) { return (await c.get('https://api.trello.com/1/members/me/cards', { filter: 'visible', fields: this.F })).map(this.item).filter(i => !i.done) },
    async one(c, r) { return this.item(await c.get('https://api.trello.com/1/cards/' + r, { fields: this.F })) },
    set: (c, r, ch) => c.send('PUT', 'https://api.trello.com/1/cards/' + r, { ...ch.title && { name: ch.title }, ...ch.due !== undefined && { due: ch.due }, ...ch.done !== undefined && { dueComplete: ch.done, ...!ch.done && { closed: false } } }),
    at: l => { const p = path(l, 'https://trello.com'); return p?.[0] === 'c' ? p[1] : null },
    log: (c, r, m) => c.send('POST', `https://api.trello.com/1/cards/${r}/actions/comments`, { text: worked(m) }) },
  'ClickUp': {
    key: 'Personal access token', head: v => ({ authorization: v.key }), can: ALL, U: 'https://api.clickup.com/api/v2',
    item: i => ({ title: i.name, url: i.url, due: i.due_date ? localDay(i.due_date) : null, done: /^(closed|done)$/.test(i.status?.type), ref: i.id }),
    async list(c) {
      const me = (await c.get(this.U + '/user')).user.id, out = []
      for (const t of (await c.get(this.U + '/team')).teams) out.push(...(await c.get(`${this.U}/team/${t.id}/task`, { 'assignees[]': me, subtasks: true })).tasks)
      return out.map(this.item)
    },
    async one(c, r) { return this.item(await c.get(`${this.U}/task/${r}`)) },
    async set(c, r, ch) {
      const b = { ...ch.title && { name: ch.title }, ...ch.due !== undefined && { due_date: ch.due ? midnight(ch.due) : null } }
      if (ch.done !== undefined) { const s = (await c.get(`${this.U}/list/${(await c.get(`${this.U}/task/${r}`)).list.id}`)).statuses; b.status = (ch.done ? s.find(x => x.type === 'closed') || s.find(x => x.type === DONE) : s.find(x => x.type === 'open') || s[0]).status }
      await c.send('PUT', `${this.U}/task/${r}`, b)
    },
    at: l => { const p = path(l, 'https://app.clickup.com'); return p?.[0] === 't' ? p.at(-1) : null },
    async log(c, r, m, title, now) { const t = await c.get(`${this.U}/task/${r}`); await c.send('POST', `${this.U}/team/${t.team_id}/time_entries`, { tid: t.id, start: now - m * 60000, duration: m * 60000, description: title }) } },
  'Asana': {
    key: 'Personal access token', head: v => bearer(v.key), can: ALL, U: 'https://app.asana.com/api/1.0', F: 'name,due_on,permalink_url,notes,completed',
    item: i => ({ title: i.name, url: i.permalink_url, due: day(i.due_on), notes: i.notes, done: !!i.completed, ref: i.gid }),
    async list(c) {
      const out = []
      for (const w of (await c.get(this.U + '/users/me')).data.workspaces) out.push(...(await c.get(this.U + '/tasks', { assignee: 'me', workspace: w.gid, completed_since: 'now', limit: 100, opt_fields: this.F })).data)
      return out.map(this.item)
    },
    async one(c, r) { return this.item((await c.get(`${this.U}/tasks/${r}`, { opt_fields: this.F })).data) },
    set(c, r, ch) { return c.send('PUT', `${this.U}/tasks/${r}`, { data: { ...ch.title && { name: ch.title }, ...ch.due !== undefined && { due_on: ch.due }, ...ch.done !== undefined && { completed: ch.done } } }) },
    log(c, r, m) { return c.send('POST', `${this.U}/tasks/${r}/stories`, { data: { text: worked(m) } }) } }, // time entries need a paid Asana plan, comments don't
  'monday.com': {
    fields: [['id', 'Board ID']], key: 'API key', head: v => ({ authorization: v.key }), can: ALL, Q: 'id name url column_values { id type text }',
    item(i, c) {
      const s = i.column_values.find(x => x.type === 'status'), d = i.column_values.find(x => x.type === 'date')
      return { title: i.name, url: i.url, due: day(d?.text), done: s?.text?.toLowerCase() === DONE, ref: JSON.stringify([i.id, String(c.v.id), s?.id, d?.id]) }
    },
    ql: (c, query, variables) => c.ql('https://api.monday.com/v2', query, variables),
    async list(c) { if (!num(c.v.id)) throw Error("The board ID is the number in the board's address."); return (await this.ql(c, `{ boards(ids: [${c.v.id}]) { items_page(limit: 100) { items { ${this.Q} } } } }`)).boards.flatMap(b => b.items_page.items).map(i => this.item(i, c)).filter(i => !i.done) },
    async one(c, r) { const i = (await this.ql(c, `query($i: [ID!]) { items(ids: $i) { ${this.Q} } }`, { i: [JSON.parse(r)[0]] })).items[0]; if (!i) throw GONE(); return this.item(i, c) },
    async set(c, r, ch) {
      const [i, b, s, d] = JSON.parse(r), x = { ...ch.title && { name: ch.title } }
      if (ch.due !== undefined && d) x[d] = ch.due ? { date: ch.due } : null
      if (ch.done !== undefined && s) x[s] = ch.done ? { label: 'Done' } : { label: '' }
      await this.ql(c, 'mutation($i: ID!, $b: ID!, $x: JSON!) { change_multiple_column_values(item_id: $i, board_id: $b, column_values: $x) { id } }', { i, b, x: JSON.stringify(x) })
    },
    log(c, r, m) { return this.ql(c, 'mutation($i: ID!, $t: String!) { create_update(item_id: $i, body: $t) { id } }', { i: JSON.parse(r)[0], t: worked(m) }) } },
  'Notion': {
    fields: [['id', 'Database ID']], key: 'Integration secret', head: v => ({ ...bearer(v.key), 'notion-version': '2022-06-28' }), can: ALL,
    item(r) {
      const p = Object.entries(r.properties || {}), by = f => p.find(([, x]) => f(x)) || []
      const [tn, t] = by(x => x.type === 'title'), [sn, s] = by(x => x.type === 'status' || x.status), [cn, k] = by(x => x.type === 'checkbox' || x.checkbox !== undefined), [dn, d] = by(x => x.type === 'date')
      return { title: (t?.title || []).map(x => x.plain_text).join(''), url: r.url, due: day(d?.date?.start), done: s ? s.status?.name?.toLowerCase() === DONE : k?.checkbox === true, ref: JSON.stringify([r.id, tn, dn, sn, cn]) }
    },
    async list(c) { return (await c.send('POST', `https://api.notion.com/v1/databases/${enc(c.v.id)}/query`, { page_size: 100 })).results.map(this.item).filter(i => !i.done) },
    async one(c, r) { const p = await c.get('https://api.notion.com/v1/pages/' + JSON.parse(r)[0]); if (p.archived) throw GONE(); return this.item(p) },
    set(c, r, ch) {
      const [id, t, d, s, k] = JSON.parse(r), properties = {}
      if (ch.title && t) properties[t] = { title: [{ text: { content: ch.title } }] }
      if (ch.due !== undefined && d) properties[d] = { date: ch.due ? { start: ch.due } : null }
      if (ch.done !== undefined) { if (s) properties[s] = { status: { name: ch.done ? 'Done' : 'Not started' } }; else if (k) properties[k] = { checkbox: ch.done } }
      return c.send('PATCH', 'https://api.notion.com/v1/pages/' + id, { properties })
    },
    log: (c, r, m) => c.send('POST', 'https://api.notion.com/v1/comments', { parent: { page_id: JSON.parse(r)[0] }, rich_text: [{ text: { content: worked(m) } }] }) },
  'Redmine': {
    fields: [HOST], key: 'API key', head: v => ({ 'x-redmine-api-key': v.key }), can: ALL,
    item: (i, c) => ({ title: i.subject, url: `${c.h}/issues/${i.id}`, due: day(i.due_date), done: !!i.closed_on || !!i.status?.is_closed, ref: String(i.id) }),
    async list(c) { return (await c.get(c.h + '/issues.json', { assigned_to_id: 'me', status_id: 'open', limit: 100 })).issues.map(i => ({ ...this.item(i, c), done: false })) },
    async one(c, r) {
      const i = (await c.get(`${c.h}/issues/${r}.json`)).issue, s = (await c.get(c.h + '/issue_statuses.json')).issue_statuses.find(s => s.id === i.status?.id)
      return { ...this.item(i, c), done: !!s?.is_closed }
    },
    async set(c, r, ch) {
      const issue = { ...ch.title && { subject: ch.title }, ...ch.due !== undefined && { due_date: ch.due || '' } }
      if (ch.done !== undefined) issue.status_id = (await c.get(c.h + '/issue_statuses.json')).issue_statuses.find(s => !!s.is_closed === ch.done)?.id
      await c.send('PUT', `${c.h}/issues/${r}.json`, { issue })
    },
    at: (l, c) => { const p = path(l, c.h); return p?.[0] === 'issues' ? num(p[1]) : null },
    log: (c, r, m, title) => c.send('POST', c.h + '/time_entries.json', { time_entry: { issue_id: +r, hours: Math.round(m / 60 * 100) / 100, comments: title } }) },
  'OpenProject': {
    fields: [HOST], key: 'API key', head: v => basic('apikey', v.key), can: ALL,
    item: (i, c) => ({ title: i.subject, url: `${c.h}/work_packages/${i.id}`, due: day(i.dueDate), done: false, ref: String(i.id) }),
    async list(c) { return (await c.get(c.h + '/api/v3/work_packages', { pageSize: 100, filters: '[{"assignee":{"operator":"=","values":["me"]}},{"status":{"operator":"o","values":[]}}]' }))._embedded.elements.map(i => this.item(i, c)) },
    async one(c, r) { const i = await c.get(`${c.h}/api/v3/work_packages/${r}`); return { ...this.item(i, c), done: !!i._embedded?.status?.isClosed } },
    async set(c, r, ch) {
      const u = `${c.h}/api/v3/work_packages/${r}`, b = { lockVersion: (await c.get(u)).lockVersion, ...ch.title && { subject: ch.title }, ...ch.due !== undefined && { dueDate: ch.due } }
      if (ch.done !== undefined) b._links = { status: { href: (await c.get(c.h + '/api/v3/statuses'))._embedded.elements.find(s => ch.done ? s.isClosed : s.isDefault)?._links.self.href } }
      await c.send('PATCH', u, b)
    },
    at: (l, c) => { const p = path(l, c.h), i = p?.indexOf('work_packages'); return i >= 0 ? num(p[i + 1]) : null },
    log: (c, r, m, title, now) => c.send('POST', c.h + '/api/v3/time_entries', { _links: { workPackage: { href: '/api/v3/work_packages/' + r } }, hours: `PT${m}M`, spentOn: localDay(now), comment: { raw: title } }) },
  'Azure DevOps': {
    fields: [['user', 'Organization'], ['id', 'Project']], key: 'Personal access token', head: v => basic('', v.key), can: ALL,
    U: c => `https://dev.azure.com/${enc(c.v.user)}/${enc(c.v.id)}`, F: 'System.Title,System.State,System.WorkItemType,Microsoft.VSTS.Scheduling.DueDate',
    item(i, c) { const f = i.fields || {}; return { title: f['System.Title'], url: `${this.U(c)}/_workitems/edit/${i.id}`, due: day(f['Microsoft.VSTS.Scheduling.DueDate']), done: /^(Closed|Done|Removed|Resolved|Completed)$/.test(f['System.State']), ref: String(i.id) } },
    async list(c) {
      const ids = (await c.send('POST', this.U(c) + '/_apis/wit/wiql?api-version=7.0', { query: "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project AND [System.AssignedTo] = @me AND [System.State] NOT IN ('Closed','Done','Removed','Resolved') ORDER BY [System.ChangedDate] DESC" })).workItems.slice(0, 100).map(i => i.id)
      return ids.length ? (await c.get(this.U(c) + '/_apis/wit/workitems', { ids: ids.join(), fields: this.F, 'api-version': '7.0' })).value.map(i => this.item(i, c)) : []
    },
    async one(c, r) { return this.item(await c.get(`${this.U(c)}/_apis/wit/workitems/${r}`, { fields: this.F, 'api-version': '7.0' }), c) },
    patch(c, r, o) { return c.send('PATCH', `${this.U(c)}/_apis/wit/workitems/${r}?api-version=7.0`, Object.entries(o).map(([k, value]) => value == null ? { op: 'remove', path: '/fields/' + k } : { op: 'add', path: '/fields/' + k, value }), 'application/json-patch+json') },
    async set(c, r, ch) {
      const o = { ...ch.title && { 'System.Title': ch.title }, ...ch.due !== undefined && { 'Microsoft.VSTS.Scheduling.DueDate': ch.due } }
      if (ch.done !== undefined) {
        const type = (await c.get(`${this.U(c)}/_apis/wit/workitems/${r}`, { fields: this.F, 'api-version': '7.0' })).fields['System.WorkItemType']
        o['System.State'] = (await c.get(`${this.U(c)}/_apis/wit/workitemtypes/${enc(type)}/states`, { 'api-version': '7.0' })).value.find(s => s.category === (ch.done ? 'Completed' : 'Proposed'))?.name
      }
      await this.patch(c, r, o)
    },
    async log(c, r, m) { const k = 'Microsoft.VSTS.Scheduling.CompletedWork', f = (await c.get(`${this.U(c)}/_apis/wit/workitems/${r}`, { fields: k, 'api-version': '7.0' })).fields || {}; await this.patch(c, r, { [k]: Math.round(((f[k] || 0) + m / 60) * 100) / 100 }) } },
  'Nextcloud Deck': {
    fields: [HOST, ['user', 'Username'], ['id', 'Board ID']], key: 'App password', head: v => ({ ...basic(v.user, v.key), 'ocs-apirequest': 'true' }), can: ALL,
    item: (i, c) => ({ title: i.title, url: `${c.h}/index.php/apps/deck/board/${c.v.id}/card/${i.id}`, due: day(i.duedate), notes: i.description, done: !!i.done || !!i.archived, ref: `${c.h}/index.php/apps/deck/api/v1.0/boards/${enc(c.v.id)}/stacks/${i.stackId}/cards/${i.id}` }),
    async list(c) { return (await c.get(`${c.h}/index.php/apps/deck/api/v1.0/boards/${enc(c.v.id)}/stacks`)).flatMap(s => (s.cards || []).map(i => this.item({ stackId: s.id, ...i }, c))).filter(i => !i.done) },
    async one(c, r) { return this.item(await c.get(r), c) },
    async set(c, r, ch, now) {
      const i = await c.get(r)
      await c.send('PUT', r, { title: ch.title || i.title, type: i.type, owner: i.owner?.uid || i.owner, order: i.order, description: i.description, duedate: ch.due === undefined ? i.duedate : ch.due && ch.due + 'T00:00:00+00:00', done: ch.done === undefined ? i.done : ch.done ? new Date(now).toISOString() : null })
    },
    log: (c, r, m) => c.send('POST', `${c.h}/ocs/v2.php/apps/deck/api/v1.0/cards/${r.split('/').at(-1)}/comments`, { message: worked(m) }) },
  'Fathom': {
    key: 'API key', head: v => ({ 'x-api-key': v.key }), can: [], // Fathom's API can't change action items
    async list(c) { return (await c.get('https://api.fathom.ai/external/v1/meetings', { include_action_items: true })).items.flatMap(m => (m.action_items || []).filter(a => !a.completed).map(a => ({ title: a.description, url: a.recording_playback_url || `${m.url}#${a.description}`, notes: 'From ' + m.title }))) } },
  'Google Tasks': {
    key: 'Google sign-in', signIn: 'google', head: v => bearer(v.key), can: ALL, U: 'https://tasks.googleapis.com/tasks/v1',
    item: (i, l) => ({ title: i.title, url: i.webViewLink || i.selfLink, due: day(i.due), notes: i.notes, done: i.status === 'completed' || !!i.deleted, ref: `${S['Google Tasks'].U}/lists/${enc(l)}/tasks/${enc(i.id)}` }),
    async list(c) {
      const out = []
      for (const l of (await c.get(this.U + '/users/@me/lists')).items || []) out.push(...((await c.get(`${this.U}/lists/${enc(l.id)}/tasks`, { showCompleted: false, maxResults: 100 })).items || []).map(i => this.item(i, l.id)))
      return out
    },
    async one(c, r) { return { ...this.item(await c.get(r), ''), ref: r } },
    set: (c, r, ch) => c.send('PATCH', r, { ...ch.title && { title: ch.title }, ...ch.due !== undefined && { due: ch.due && ch.due + 'T00:00:00.000Z' }, ...ch.done !== undefined && { status: ch.done ? 'completed' : 'needsAction', ...!ch.done && { completed: null } } }) },
  'Microsoft To Do': {
    fields: [['user', 'Application (client) ID']], key: 'Microsoft sign-in', signIn: 'microsoft', head: v => bearer(v.access), can: ALL,
    item: (i, l) => ({ title: i.title, url: `https://to-do.office.com/tasks/id/${i.id}/details`, due: day(i.dueDateTime?.dateTime), notes: i.body?.content, done: i.status === 'completed', ref: `${GRAPH}/me/todo/lists/${l}/tasks/${i.id}` }),
    async list(c) {
      const out = []
      for (const l of (await c.get(GRAPH + '/me/todo/lists')).value) out.push(...(await c.get(`${GRAPH}/me/todo/lists/${l.id}/tasks`, { $filter: "status ne 'completed'", $top: 100 })).value.map(i => this.item(i, l.id)))
      return out
    },
    async one(c, r) { return { ...this.item(await c.get(r), ''), ref: r } },
    set: (c, r, ch) => c.send('PATCH', r, { ...ch.title && { title: ch.title }, ...ch.due !== undefined && { dueDateTime: ch.due && { dateTime: ch.due + 'T00:00:00', timeZone: 'UTC' } }, ...ch.done !== undefined && { status: ch.done ? 'completed' : 'notStarted' } }) },
  'Microsoft Planner': {
    fields: [['user', 'Application (client) ID']], key: 'Microsoft sign-in', signIn: 'microsoft', head: v => bearer(v.access), can: ALL,
    item: i => ({ title: i.title, url: `https://tasks.office.com/Home/Task/${i.id}`, due: day(i.dueDateTime), done: i.percentComplete === 100, ref: `${GRAPH}/planner/tasks/${i.id}` }),
    async list(c) { return (await c.get(GRAPH + '/me/planner/tasks')).value.map(this.item).filter(i => !i.done) },
    async one(c, r) { return this.item(await c.get(r)) },
    async set(c, r, ch) { // Planner refuses a change that doesn't name the version it is based on
      const etag = (await c.get(r))['@odata.etag']
      await c.send('PATCH', r, { ...ch.title && { title: ch.title }, ...ch.due !== undefined && { dueDateTime: ch.due && ch.due + 'T10:00:00Z' }, ...ch.done !== undefined && { percentComplete: ch.done ? 100 : 0 } }, undefined, { 'if-match': etag })
    } },
  'Slack': { // a message you react to with the chosen emoji becomes a task; finishing it takes the emoji off again
    fields: [['id', 'Emoji to look for', 'pushpin']], key: 'User token', head: v => bearer(v.key), can: ['done'], E: c => (c.v.id || 'pushpin').replace(/:/g, ''),
    clean: s => String(s || '').replace(/<[^|>]+\|([^>]+)>/g, '$1').replace(/<([^>]+)>/g, '$1').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&').trim(),
    item(m, ch) {
      const text = this.clean(m.text), first = text.split('\n')[0]
      return { title: first.length > 120 ? first.slice(0, 119) + '…' : first, notes: text === first && first.length <= 120 ? '' : text, url: m.permalink || `https://slack.com/archives/${ch}/p${m.ts.replace('.', '')}`, done: false, ref: JSON.stringify([ch, m.ts]) }
    },
    async list(c) { return (await c.get('https://slack.com/api/reactions.list', { limit: 200, full: true })).items.filter(i => i.type === 'message' && i.message.reactions?.some(r => r.name === this.E(c))).map(i => this.item(i.message, i.channel)) },
    async one(c, r) { const [channel, timestamp] = JSON.parse(r), m = (await c.get('https://slack.com/api/reactions.get', { channel, timestamp, full: true })).message; return { ...this.item(m, channel), done: !m.reactions?.some(x => x.name === this.E(c)) } },
    set(c, r, ch) { const [channel, timestamp] = JSON.parse(r); return c.send('POST', `https://slack.com/api/reactions.${ch.done ? 'remove' : 'add'}`, { channel, timestamp, name: this.E(c) }) } },
}
const FIXED = ['https://api.github.com', 'https://api.linear.app', 'https://api.trello.com', 'https://api.clickup.com', 'https://app.asana.com', 'https://api.notion.com', 'https://dev.azure.com', 'https://api.fathom.ai', 'https://tasks.googleapis.com', 'https://graph.microsoft.com', 'https://slack.com']
const GONE = () => Object.assign(Error('That item is gone.'), { gone: true })

/** What Settings asks for: [{ name, key, fields: [[id, label, default?]], signIn, twoWay, logs }]. */
export const services = Object.entries(S).map(([name, s]) => ({ name, key: s.key, fields: s.fields || [], signIn: s.signIn || null, twoWay: s.can.length > 0, logs: !!s.log }))

function client(kind, v, http) {
  const s = S[kind], c = { v, h: host(v.host) }
  const call = async (method, url, body, type = 'application/json', extra) => {
    if (!/^https:\/\/[^/]/.test(url)) throw Error("That address isn't a valid https address.")
    if (![c.h, ...FIXED].some(b => url.startsWith(b + '/')) && !(url + '?').startsWith('https://api.monday.com/v2?')) throw Error(`That link isn't on ${kind}'s address.`) // a key only ever goes to its own service
    const r = await http({ method, url, headers: { accept: 'application/json', 'user-agent': 'Bearing', ...s.head(v), ...body !== undefined && { 'content-type': type }, ...extra }, body: body === undefined ? undefined : JSON.stringify(body) })
    if (r.status === 404 || r.status === 410) throw GONE()
    if (r.status === 401 || r.status === 403) throw Error(`${kind} refused the key. Check it and what it may read and change.`)
    if (r.status < 200 || r.status > 299) throw Error(`${kind} answered with error ${r.status}.`)
    let j = {}; if (r.text) try { j = JSON.parse(r.text) } catch { throw Error(`${kind} sent an answer Bearing can't read. Check the address.`) }
    if (j.ok === false) { if (/^(message_not_found|channel_not_found)$/.test(j.error)) throw GONE(); if (!/^(no_reaction|already_reacted)$/.test(j.error)) throw Error(`${kind} said: ${j.error}`) }
    if (j.errors?.length && !j.data) throw Error(`${kind} said: ${j.errors[0].message}`)
    return j
  }
  c.get = (url, q) => call('GET', q ? `${url}?${form(q)}` : url)
  c.send = call
  c.ql = async (url, query, variables) => (await call('POST', url, { query, variables })).data
  return c
}

// Microsoft: a code typed at microsoft.com/devicelogin, so it works the same in every app and needs no secret.
const post = async (http, url, o) => JSON.parse((await http({ method: 'POST', url, headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: form(o) })).text)
const SCOPE = 'offline_access Tasks.ReadWrite'
/** → { code, url, device, wait } to show and then pass to microsoftDone. */
export async function microsoftStart(http, id) {
  const j = await post(http, MSLOGIN + '/devicecode', { client_id: id, scope: SCOPE })
  if (!j.device_code) throw Error('Microsoft said: ' + (j.error_description || j.error || 'no answer').split('\n')[0])
  return { code: j.user_code, url: j.verification_uri, device: j.device_code, wait: j.interval || 5 }
}
/** → the key to keep, or null while the person hasn't finished signing in. */
export async function microsoftDone(http, id, device) {
  const j = await post(http, MSLOGIN + '/token', { grant_type: 'urn:ietf:params:oauth:grant-type:device_code', client_id: id, device_code: device })
  if (j.refresh_token) return j.refresh_token
  if (/^(authorization_pending|slow_down)$/.test(j.error)) return null
  throw Error('Microsoft said: ' + (j.error_description || j.error || 'no answer').split('\n')[0])
}
async function ready(kind, v, http) { // Microsoft keys are swapped for a one-hour token, and the key itself is renewed each time
  if (S[kind].signIn !== 'microsoft') return v
  const j = await post(http, MSLOGIN + '/token', { grant_type: 'refresh_token', client_id: v.user, refresh_token: v.key, scope: SCOPE })
  if (!j.access_token) throw Error('Microsoft sign-in expired. Sign in again.')
  return { ...v, key: j.refresh_token || v.key, access: j.access_token }
}

/** The same link gives the same id on every device, so two devices importing at once can't make two tasks. */
export function idFor(url) {
  let out = ''
  for (let s = 1; s < 5; s++) { let h = 0x811c9dc5 ^ (s * 0x9e3779b1); for (let i = 0; i < url.length; i++) h = Math.imul(h ^ url.charCodeAt(i), 0x01000193) + s | 0; h ^= h >>> 15; h = Math.imul(h, 0x85ebca6b); h ^= h >>> 13; out += (h >>> 0).toString(16).padStart(8, '0') }
  return `${out.slice(0, 8)}-${out.slice(8, 12)}-5${out.slice(13, 16)}-8${out.slice(17, 20)}-${out.slice(20, 32)}`.toUpperCase()
}

/** Has this task changed here since it last matched its source? */
export const dirty = t => !!t.origin && S[t.origin.kind]?.can.some(f => (t[f] ?? null) !== (t.origin[f] ?? null))

/**
 * One round for one service. tasks: [{ id, title, due: 'YYYY-MM-DD' | null, done, links, origin }], dropped: links deleted here.
 * → { add: [{ id, title, due, notes, url, origin }], change: [{ id, title?, due?, done?, origin }], v, open, problem }
 * For each field, whichever side changed since `origin` wins; if both did, Bearing wins. With v.back === 'off' nothing is written there.
 */
export async function sync(kind, v, http, tasks, dropped = [], now = Date.now()) {
  const s = S[kind]; v = await ready(kind, v, http)
  const c = client(kind, v, http), items = (await s.list(c)).filter(i => i.title && i.url), by = new Map(items.map(i => [i.url, i]))
  const add = [], change = [], have = new Set(dropped); let problem = null
  for (const t of tasks) {
    for (const l of t.links || []) have.add(l)
    const o = t.origin?.kind === kind ? t.origin : null, url = o?.url || (t.origin ? null : (t.links || []).find(l => by.has(l)))
    if (!url || !s.can.length || o && o.done && t.done) continue
    try {
      const r = by.get(url) || await s.one(c, o.ref), old = o || { title: r.title, due: r.due ?? null, done: !!r.done }, up = {}, down = {}, next = { kind, url, ref: r.ref, title: old.title, due: old.due ?? null, done: !!old.done }
      for (const f of s.can) {
        const mine = f === 'done' ? !!t.done : t[f] ?? null, theirs = f === 'done' ? !!r.done : r[f] ?? null, was = next[f]
        if (mine === theirs) next[f] = mine
        else if (mine !== was) { if (v.back !== 'off') up[f] = mine }
        else { down[f] = theirs; next[f] = theirs }
      }
      if (Object.keys(up).length) { await s.set(c, r.ref, up, now); Object.assign(next, up) }
      if (!o || Object.keys(down).length || JSON.stringify(next) !== JSON.stringify({ kind, url, ref: o.ref, title: o.title, due: o.due ?? null, done: !!o.done })) change.push({ id: t.id, ...down, origin: next })
    } catch (e) { if (e.gone && o) change.push({ id: t.id, origin: null }); else problem = e.message } // deleted there: keep the task here, just unlinked
  }
  for (const i of items) if (!have.has(i.url)) { have.add(i.url); add.push({ id: idFor(i.url), title: i.title, due: i.due ?? null, notes: i.notes || '', url: i.url, origin: { kind, url: i.url, ref: i.ref || '', title: i.title, due: i.due ?? null, done: false } }) }
  delete v.access
  return { add, change, v, open: items.length, problem }
}

/** Which connected service can take this task's time: { kind, ref } or null. keys: { kind: v }. */
export function logTarget(t, keys) {
  if (t.origin && keys[t.origin.kind] && S[t.origin.kind]?.log) return { kind: t.origin.kind, ref: t.origin.ref }
  for (const [kind, v] of Object.entries(keys)) for (const l of t.links || []) { const ref = S[kind]?.at?.(l, { v, h: host(v.host) }); if (ref) return { kind, ref } }
  return null
}
/** Sends whole minutes of focus time to the task's source. */
export async function sendTime(kind, v, http, ref, seconds, title, now = Date.now()) { await S[kind].log(client(kind, await ready(kind, v, http), http), ref, Math.max(1, Math.floor(seconds / 60)), title, now) }
