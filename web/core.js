// Shared by the web app and the hosted MCP server (api/mcp.js). Works on the same AppData JSON the
// Mac and iPhone apps sync to Firestore, so every non-optional Swift field must be written.
export const uuid = () => crypto.randomUUID().toUpperCase()
export const iso = d => new Date(d).toISOString().replace(/\.\d{3}/, '')
export const dayKey = (d = new Date()) => { const x = new Date(d); return `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, '0')}-${String(x.getDate()).padStart(2, '0')}` }
export const parseDay = s => { if (!s) return null; const m = /^(\d{4})-(\d\d)-(\d\d)$/.exec(s); if (!m) throw new Error(`Use YYYY-MM-DD, not ${s}`); return new Date(+m[1], m[2] - 1, +m[3]) }
const low = s => (s || '').toLowerCase()

export const SCOPES = [
  { key: 'read', title: 'Read', detail: 'Tasks, goals, classes, schedule, journal, focus stats, search', fallback: 'allow' },
  { key: 'write', title: 'Write', detail: 'Add tasks, classes, projects, time blocks and journal notes', fallback: 'ask' },
  { key: 'edit', title: 'Edit', detail: 'Change or complete tasks, rename classes, update goals', fallback: 'ask' },
  { key: 'delete', title: 'Delete', detail: 'Remove tasks, classes, projects and time blocks', fallback: 'ask' },
]
export const mode = (d, s) => d.prefs?.agentAccess?.[s] || SCOPES.find(x => x.key === s)?.fallback || 'off'

export function fill(d) { // missing arrays from very old data
  for (const k of ['goals', 'tasks', 'blocks', 'sessions', 'journal', 'outbox']) d[k] ||= []
  d.areas ||= []; d.prefs ||= {}; return d
}
export const goals = d => d.goals.filter(g => !g.archived)
export const area = (d, n) => { const a = d.areas.find(a => low(a.name) === low(n)); if (!a) throw new Error(`No class or project named ${n}`); return a }
export const goal = (d, n) => { const g = goals(d).find(g => low(g.title) === low(n)); if (!g) throw new Error(`No goal named ${n}`); return g }
/** By id, or by the first 8 characters of one, which is all the coach sees. */
export const byId = (l, id) => { const k = String(id || '').toUpperCase(), m = k.length < 8 ? [] : l.filter(x => x.id.startsWith(k)); return l.find(x => x.id === k) || (m.length === 1 ? m[0] : undefined) }
export const task = (d, id) => { const t = byId(d.tasks, id); if (!t) throw new Error('No task with that id'); return t }
const labels = (d, t) => d.prefs.labelSync === false ? [] : [d.areas.find(a => a.id === t.areaID)?.name, t.sub].filter(Boolean)
function link(d, t) {
  const a = d.areas.find(a => a.id === t.areaID)
  if (!t.goalID && a?.goal) t.goalID = a.goal
  if (!t.areaID && t.goalID) { const b = d.areas.find(a => a.goal === t.goalID); if (b) t.areaID = b.id }
}
const cmd = (d, type, args, extra = {}) => d.todoistToken && d.outbox.push({ uuid: uuid(), type, args, ...extra })
export const relabel = (d, a) => d.tasks.filter(t => t.areaID === a.id && t.todoistID).forEach(t => cmd(d, 'item_update', { id: t.todoistID, labels: labels(d, t) }))

export function addTask(d, { title, goalID, areaID, sub, due, dueText, notes = '', priority = 1 }) {
  const t = { id: uuid(), title, notes, project: '', priority, done: false }
  if (goalID) t.goalID = goalID; if (areaID) t.areaID = areaID; if (sub) t.sub = sub; if (due) t.due = iso(due)
  link(d, t)
  if (d.todoistToken) {
    t.todoistID = uuid(); const a = { content: title }, l = labels(d, t)
    if (l.length) a.labels = l; if (due) a.due = { date: dueText || dayKey(due) }
    cmd(d, 'item_add', a, { tempID: t.todoistID, taskID: t.id })
  }
  d.tasks.push(t); return t
}
export function updateTask(d, t, ch) {
  const a = { id: t.todoistID }
  if (ch.title != null && ch.title !== t.title) a.content = t.title = ch.title
  if (ch.notes != null && ch.notes !== t.notes) a.description = t.notes = ch.notes
  if (ch.priority != null && ch.priority !== t.priority) a.priority = t.priority = ch.priority
  if (ch.due !== undefined) { if (ch.due) { t.due = iso(ch.due); a.due = { date: ch.dueText || dayKey(ch.due) } } else { delete t.due; a.due = null } }
  if (ch.goalID !== undefined) ch.goalID ? t.goalID = ch.goalID : delete t.goalID
  if (ch.areaID !== undefined) ch.areaID ? t.areaID = ch.areaID : delete t.areaID
  if (ch.sub !== undefined) ch.sub ? t.sub = ch.sub : delete t.sub
  for (const k of ['subtasks', 'estimate', 'tags', 'reminders', 'nag', 'column', 'resources', 'starts', 'place']) if (ch[k] !== undefined) { const v = ch[k]; v && (!Array.isArray(v) || v.length) ? t[k] = v : delete t[k] }
  link(d, t)
  if (ch.areaID !== undefined || ch.sub !== undefined) a.labels = labels(d, t)
  if (t.todoistID && Object.keys(a).length > 1) cmd(d, 'item_update', a)
  return t
}
export function setDone(d, t, done = !t.done) { t.done = done; done ? t.doneAt = iso(new Date()) : delete t.doneAt; if (t.todoistID) cmd(d, done ? 'item_close' : 'item_uncomplete', { id: t.todoistID }) }
/** Links of imported tasks deleted here, so the next import doesn't bring them back. */
export function deleteTask(d, t) { d.tasks = d.tasks.filter(x => x !== t); if (t.origin) d.dropped = [...new Set([...(d.dropped || []), t.origin.url])].slice(-1000); if (t.todoistID) cmd(d, 'item_delete', { id: t.todoistID }) }
export function addBlock(d, { title, start, minutes, goalID, taskID }) {
  const b = { id: uuid(), title, start: iso(start), end: iso(+new Date(start) + minutes * 60000) }
  if (goalID) b.goalID = goalID; if (taskID) b.taskID = taskID
  d.blocks.push(b); return b
}
/** [open, close] hours for a day: the project's own, then that weekday's, then the usual ones. [0, 0] is a day off. */
export const hours = (d, day, areaID) => d.areas?.find(a => a.id === areaID)?.hours || d.prefs.hours?.[new Date(day).getDay()] || [d.prefs.dayStart ?? 9, d.prefs.dayEnd ?? 19]
/** Free stretches [from, to] in ms inside working hours, keeping `prefs.buffer` minutes around every block. */
export function* gaps(d, from = new Date(), areaID, days = 14) {
  const day = new Date(from), buf = (d.prefs.buffer || 0) * 60000; day.setHours(0, 0, 0, 0)
  for (let i = 0; i < days; i++, day.setDate(day.getDate() + 1)) {
    const [h0, h1] = hours(d, day, areaID), s = new Date(day).setHours(h0), e = new Date(day).setHours(h1)
    let t = Math.max(s, Math.ceil(+from / 900000) * 900000)
    const busy = d.blocks.map(b => [+new Date(b.start) - buf, +new Date(b.end) + buf]).filter(([a, b]) => b > s && a < e).sort((x, y) => x[0] - y[0])
    for (const [a, b] of busy) { if (a > t) yield [t, Math.min(a, e)]; t = Math.max(t, b) }
    if (e > t) yield [t, e]
  }
}
export function nextFree(d, minutes, from = new Date(), areaID) {
  for (const [a, b] of gaps(d, from, areaID)) if (b - a >= minutes * 60000) return new Date(a)
  return null
}
const mins = b => (new Date(b.end) - new Date(b.start)) / 60000
/** Books what is left of a task's planned time into the next free gaps, in pieces of at least 30 minutes. */
export function splitTask(d, t, from = new Date()) {
  let left = (t.estimate || d.prefs.blockMinutes || 60) - d.blocks.filter(b => b.taskID === t.id && new Date(b.end) > from).reduce((a, b) => a + mins(b), 0)
  const made = []
  for (const [a, b] of [...gaps(d, from, t.areaID)]) {
    if (left <= 0) break
    const room = Math.floor((b - a) / 60000); if (room < Math.min(30, left)) continue
    let m = Math.min(room, left); if (left - m > 0 && left - m < 30 && m >= 60) m -= 30 // no crumbs at the end
    made.push(addBlock(d, { title: t.title, start: a, minutes: m, goalID: t.goalID, taskID: t.id })); left -= m
  }
  return made
}
/** Moves today's later task blocks off whatever they clash with. `pull` also slides them earlier. Calendar events stay put. */
export function reflow(d, { now = new Date(), pull = false } = {}) {
  const k = dayKey(now), free = b => b.taskID && !b.eventID && new Date(b.start) > now && dayKey(b.start) === k
  const moving = d.blocks.filter(free).sort((a, b) => new Date(a.start) - new Date(b.start)), set = d.blocks.filter(b => !free(b)); let n = 0, after = +now
  for (const b of moving) {
    const s = +new Date(b.start), e = +new Date(b.end), hit = set.some(x => +new Date(x.start) < e && +new Date(x.end) > s)
    const to = (hit || pull) && nextFree({ ...d, blocks: set }, mins(b), new Date(pull ? after : s), d.tasks.find(t => t.id === b.taskID)?.areaID)
    if (to && +to !== s && (hit || +to < s) && (hit || dayKey(to) === k)) { b.start = iso(to); b.end = iso(+to + e - s); n++ }
    set.push(b); after = +new Date(b.end)
  }
  return n
}
/** A task finished before its block ended: close the block now and slide the rest of the day up. */
export function finishEarly(d, t, now = new Date()) {
  const b = d.blocks.find(b => b.taskID === t.id && new Date(b.start) < now && new Date(b.end) > now); if (!b) return 0
  b.end = iso(now); return reflow(d, { now, pull: true })
}
const words = s => new Set(low(s).match(/[\p{L}\p{N}]{3,}/gu) || [])
/** Median minutes that similar finished tasks took (focus time, else planned time), or null. */
export function suggestMinutes(d, title, areaID) {
  const w = words(title), got = []
  for (const t of d.tasks) {
    if (!t.done) continue
    const hit = [...words(t.title)].filter(x => w.has(x)).length; if (!hit) continue
    const m = d.sessions.filter(s => s.taskID === t.id).reduce((a, s) => a + s.seconds / 60, 0) || t.estimate
    if (m >= 1) got.push([hit + (areaID && t.areaID === areaID ? .5 : 0), m])
  }
  const m = got.sort((a, b) => b[0] - a[0]).slice(0, 5).map(x => x[1]).sort((a, b) => a - b)
  return m.length ? Math.max(5, Math.round(m[m.length >> 1] / 5) * 5) : null
}
/** Minutes planned for a day (blocks, plus planned time of tasks due that have no block yet) against its limit. */
export function workload(d, day = new Date()) {
  const k = dayKey(day), on = d.blocks.filter(b => dayKey(b.start) === k), [a, b] = hours(d, day)
  const planned = on.reduce((a, b) => a + mins(b), 0) + d.tasks.filter(t => !t.done && t.estimate && t.due && dayKey(t.due) === k && !on.some(b => b.taskID === t.id)).reduce((a, t) => a + t.estimate, 0)
  const limit = d.prefs.capacity || (b - a) * 60; return { planned: Math.round(planned), limit, over: planned > limit }
}
/** Smart filter: every word must match. #tag  p1–p4  today  overdue  week  nodate  <30m  plain text. */
export function matches(t, q, now = new Date()) {
  const k = dayKey(now), due = t.due && dayKey(t.due), wk = dayKey(new Date(+now + 6 * 864e5))
  return low(q).split(/\s+/).filter(Boolean).every(w => {
    if (w[0] === '#') return (t.tags || []).some(x => low(x) === w.slice(1))
    if (/^p[1-4]$/.test(w)) return (t.priority || 1) === 5 - w[1]
    if (w === 'today') return due === k
    if (w === 'overdue') return !!due && due < k
    if (w === 'week') return !!due && due >= k && due <= wk
    if (w === 'nodate') return !due
    const m = /^<(\d+)m$/.exec(w); if (m) return t.estimate > 0 && t.estimate < +m[1]
    return low(t.title + ' ' + (t.notes || '')).includes(w)
  })
}
/** Eisenhower square: 0 do first, 1 schedule, 2 delegate, 3 drop. Important is P1 or P2; urgent is due by tomorrow. */
export const quadrant = (t, now = new Date()) => (t.priority >= 3 ? 0 : 2) + (t.due && dayKey(t.due) <= dayKey(new Date(+now + 864e5)) ? 0 : 1)
/** Days in a row a habit was done, up to today (or yesterday if today isn't ticked yet). */
export function streak(days, now = new Date()) {
  const has = new Set(days), x = new Date(now); x.setHours(12, 0, 0, 0); if (!has.has(dayKey(x))) x.setDate(x.getDate() - 1)
  let n = 0; while (has.has(dayKey(x))) { n++; x.setDate(x.getDate() - 1) } return n
}
/** Focus sessions as CSV. Text that a spreadsheet would run as a formula is quoted off. */
export function timesheet(d, since = new Date(0)) {
  const c = s => { s = String(s ?? ''); if (/^[=+\-@\t\r]/.test(s)) s = "'" + s; return /[",\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s }
  return [['Date', 'Start', 'Minutes', 'Title', 'Class or project', 'Goal'], ...d.sessions.filter(s => new Date(s.start) >= since).sort((a, b) => new Date(a.start) - new Date(b.start)).map(s =>
    [dayKey(s.start), new Date(s.start).toTimeString().slice(0, 5), Math.round(s.seconds / 60), s.title, areaName(d, d.tasks.find(t => t.id === s.taskID)?.areaID), goalTitle(d, s.goalID)])].map(r => r.map(c).join(',')).join('\n')
}
export const focused = (d, gid, since) => d.sessions.filter(s => s.goalID === gid && new Date(s.start) >= since).reduce((a, s) => a + s.seconds, 0)
export const quality = s => { if (!(s.seconds > 0)) return 0; return Math.max(0, Math.round(s.seconds / (s.seconds + s.pausedSeconds) * 100) - s.distractions * 5) }
export function writeJournal(d, k, text, replace) {
  const e = d.journal.find(j => j.id === k)
  if (e) e.text = replace ? text : [e.text, text].filter(Boolean).join('\n\n'); else d.journal.push({ id: k, prompt: '', text })
}
export const areaName = (d, id) => d.areas.find(a => a.id === id)?.name
export const goalTitle = (d, id) => d.goals.find(g => g.id === id)?.title

// One Thing, weekly review and life check: the same shapes as Rituals.swift.
export const LIFE = ['Work', 'Money', 'Learning', 'Body', 'Mind', 'Rest', 'Partner', 'Family', 'Friends', 'Joy']
export const oneThing = (d, k = dayKey()) => d.oneThing?.day === k ? d.oneThing : null
export const latest = l => (l || []).reduce((a, b) => !a || b.id > a.id ? b : a, null)
export const lowest = s => LIFE.filter(a => s[a] !== undefined && s[a] < 8).sort((a, b) => s[a] - s[b]).slice(0, 3)
const openTask = (d, title) => d.tasks.find(t => !t.done && low(t.title) === low(title))
const clean = l => (l || []).map(x => String(x).trim()).filter(Boolean)
/** `at` carries the caller's day, its midnight and a free-slot finder when the server's clock isn't theirs. */
export function setOneThing(d, raw, { day = dayKey(), midnight = parseDay(day), free = m => nextFree(d, m), dueText } = {}) {
  const title = String(raw || '').trim(); if (!title) throw new Error('Say what it is first.')
  const old = oneThing(d, day); if (old?.title === title) return old
  if (old?.blockID) d.blocks = d.blocks.filter(b => b.id !== old.blockID || new Date(b.start) <= new Date())
  const t = openTask(d, title) || addTask(d, { title, due: midnight, dueText }), m = d.prefs.blockMinutes || 60, end = +midnight + 864e5
  let b = d.blocks.find(b => b.taskID === t.id && new Date(b.end) > new Date() && +new Date(b.start) < end)
  if (!b) { const s = free(m); if (s && +s < end) b = addBlock(d, { title, start: s, minutes: m, goalID: t.goalID, taskID: t.id }) }
  return d.oneThing = { day, title, taskID: t.id, ...(b && { blockID: b.id }) }
}
export function finishOneThing(d, done = true, day) {
  const o = oneThing(d, day), t = o && d.tasks.find(t => t.id === o.taskID); if (!o) return
  o.done = done; if (t && t.done !== done) setDone(d, t, done)
}
export function saveReview(d, { wins, improve, top }, { day = dayKey(), midnight = parseDay(day), free = (m, from) => nextFree(d, m, from), hold = true } = {}) {
  const r = { id: day, wins: clean(wins), improve: clean(improve), top: clean(top).slice(0, 3) }, before = d.weekReviews?.find(x => x.id === day)?.top || []
  d.weekReviews = [...(d.weekReviews || []).filter(x => x.id !== day), r]
  if (hold) r.top.forEach((title, i) => {
    if (before.includes(title)) return
    const from = new Date(+midnight + (i + 1) * 864e5), t = openTask(d, title) || addTask(d, { title, due: from, dueText: dayKey(new Date(+parseDay(day) + (i + 1) * 864e5 + 432e5)) }), m = d.prefs.blockMinutes || 60, s = free(m, from)
    if (s) addBlock(d, { title, start: s, minutes: m, goalID: t.goalID, taskID: t.id })
  })
  return r
}
export function saveLife(d, scores, day = dayKey()) {
  const s = Object.fromEntries(Object.entries(scores || {}).filter(([k, v]) => LIFE.includes(k) && Number.isFinite(+v)).map(([k, v]) => [k, Math.min(10, Math.max(0, Math.round(+v)))]))
  if (!Object.keys(s).length) throw new Error(`Use areas: ${LIFE.join(', ')}`)
  const old = d.lifeChecks?.find(x => x.id === day), c = { id: day, scores: { ...old?.scores, ...s } }
  d.lifeChecks = [...(d.lifeChecks || []).filter(x => x.id !== day), c]; return c
}
export function rituals(d, day) {
  const o = oneThing(d, day), r = latest(d.weekReviews), c = latest(d.lifeChecks)
  return { ...(o && { one_thing: { title: o.title, done: !!o.done || !!d.tasks.find(t => t.id === o.taskID)?.done } }), ...(r && { week_review: { date: r.id, wins: r.wins, improve: r.improve, top: r.top } }),
    ...(c && { life_check: { date: c.id, scores: c.scores, lowest: lowest(c.scores) } }) }
}

// ---- Time zones ----
/** Minutes a zone is ahead of UTC at a moment. */
export function zoneOffset(zone, at = Date.now()) {
  const p = Object.fromEntries(new Intl.DateTimeFormat('en-US', { timeZone: zone, hourCycle: 'h23', year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric' }).formatToParts(at).map(x => [x.type, +x.value]))
  return Math.round((Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute) - at) / 60000)
}
/** The moment a clock in that zone shows this date and time (as Date.UTC milliseconds). */
export const inZone = (wall, zone) => { const a = wall - zoneOffset(zone, wall) * 60000; return new Date(wall - zoneOffset(zone, a) * 60000) }
const ZONES = { et: 'America/New_York', est: 'America/New_York', edt: 'America/New_York', ct: 'America/Chicago', cst: 'America/Chicago', cdt: 'America/Chicago', mst: 'America/Denver', mdt: 'America/Denver', pt: 'America/Los_Angeles', pst: 'America/Los_Angeles', pdt: 'America/Los_Angeles',
  utc: 'UTC', gmt: 'UTC', bst: 'Europe/London', cet: 'Europe/Paris', cest: 'Europe/Paris', ist: 'Asia/Kolkata', india: 'Asia/Kolkata', kolkata: 'Asia/Kolkata', mumbai: 'Asia/Kolkata', delhi: 'Asia/Kolkata', jst: 'Asia/Tokyo', sgt: 'Asia/Singapore', aest: 'Australia/Sydney', 'san francisco': 'America/Los_Angeles', beijing: 'Asia/Shanghai' }
/** "Call Ana 3pm London" → its title and the moment, on that day in London; null when it doesn't end that way. */
export function zoned(text, day = new Date()) {
  const m = /^(.+?)\s+(?:at\s+)?(\d{1,2})(?::([0-5]\d))?\s*(am|pm)?\s+(?:in\s+)?([a-z][a-z .'-]{1,24})$/i.exec(text.trim()); if (!m || (!m[3] && !m[4])) return null
  let h = +m[2]; if (m[4] ? h < 1 || h > 12 : h > 23) return null; if (m[4]) h = h % 12 + (/pm/i.test(m[4]) ? 12 : 0)
  const n = low(m[5]), zone = ZONES[n] || (Intl.supportedValuesOf?.('timeZone') || []).find(z => low(z.split('/').pop().replace(/_/g, ' ')) === n); if (!zone) return null
  return { title: m[1], zone, start: inZone(Date.UTC(day.getFullYear(), day.getMonth(), day.getDate(), h, +(m[3] || 0)), zone) }
}
/** Moves unfinished future blocks so they show the same clock time in the new zone. */
export function shiftZone(d, from, to, now = Date.now()) {
  for (const b of d.blocks) if (!b.done && +new Date(b.start) > now) for (const k of ['start', 'end']) { const x = +new Date(b[k]); b[k] = iso(inZone(x + zoneOffset(from, x) * 60000, to)) }
}
