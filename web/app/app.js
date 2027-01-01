// Bearing on the web: the Mac app's layout and features, minus what a browser can't do (local models, voice,
// site blocking, Calendar and Todoist calls). Reads and writes the same synced document through /api/data;
// the coach runs on Claude through /api/ai.
import { render, useState, useEffect, useRef } from './vendor/preact.js'
import { fill, html, t as tr, lang, setLang, LANGS, confirm, prompt } from './lang.js'
import * as C from '../core.js'
import { THEMES } from './themes.js'
import { Views, Meta, tick, upcoming } from './more.js'
import { Place, watchPlaces } from './places.js'
import { system, parts, svg, act, actions, lines, BRIEF, PROVIDERS, own, refusal } from './coach.js'
import { guide, run, talk } from '../tools.js'
import { Connections, toLog, sendLog } from './connect.js'
export { auth, notify, data, save, toast, BASE, tint, ls, go, addDays, sameDay, complete, TaskEditor }

const MODES = [['Day', 'Day'], ['Week', 'Week'], ['Month', 'Month'], ['Views', 'Views'], ['Focus', 'Focus'], ['Projects', 'Projects'], ['Goals', 'Goals'], ['Coach', 'Coach'], ['Journal', 'Journal'], ['Insights', 'Stats']]
const PAL = ['#38BDF8', '#EF4444', '#14B8A6', '#E5409F', '#3FAE86', '#84CC16', '#F59E0B', '#64748B']
const PALN = ['Sky', 'Coral', 'Teal', 'Pink', 'Green', 'Lime', 'Amber', 'Slate']
const clock = d => new Date(d).toLocaleTimeString(lang(), { hour: '2-digit', minute: '2-digit', hour12: false })
const dayName = d => new Date(d).toLocaleDateString(lang(), { weekday: 'long', month: 'short', day: 'numeric' })
const sameDay = (a, b) => C.dayKey(a) === C.dayKey(b)
const addDays = (d, n) => { const x = new Date(d); x.setDate(x.getDate() + n); return x }
const dur = s => { const m = Math.round(s / 60); return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m` }
// A running session, for the browser extension: its script on this page reads localStorage, and the desktop app serves it on 127.0.0.1.
function beacon(v) {
  const until = v && !v.pausedAt ? v.start + v.minutes * 60000 + v.paused * 1000 : 0, s = { until, sites: data?.prefs?.blockSites || [] }
  if (localStorage.getItem('beacon') === JSON.stringify(s) && beacon.sent) return
  beacon.sent = true; localStorage.setItem('beacon', JSON.stringify(s)); dispatchEvent(new Event('bearing-focus')); globalThis.__TAURI__?.core.invoke('focus', s).catch(() => {})
}
const ls = (k, v) => { try { if (v === undefined) return JSON.parse(localStorage.getItem(k)); localStorage.setItem(k, JSON.stringify(v))
  if (k === 'focus') beacon(v)
  if (k === 'focus') globalThis.BearingAndroid?.timer(v && !v.pausedAt ? String(v.start + v.minutes * 60000 + v.paused * 1000) : '0', v?.title || '') } catch { return null } }
// The Mac app opens /#t=<web token>; the token lives in this browser only (a URL fragment never reaches a server).
if (location.hash.startsWith('#t=')) { ls('token', location.hash.slice(3)); history.replaceState(null, '', location.pathname) }

// ---- Sync ----
const BASE = location.protocol.startsWith('http') ? '' : 'https://bearing-planner.vercel.app'
let user, data, rev, rerender = () => {}, busy = 0
const auth = () => ({ authorization: `Bearer ${ls('token')}`, 'content-type': 'application/json' })
const api = (method, body) => fetch(BASE + '/api/data', { method, headers: auth(), body: body && JSON.stringify(body) })
  .then(async r => { const j = await r.json(); if (r.status === 401) { ls('token', null); user = null } else if (j.data) { user = { email: j.email || user?.email }; data = C.fill(j.data); rev = j.updateTime }
    else if (!r.ok) data = { error: j.error }; rerender(); return r.status })
const pull = () => ls('token') && !busy && !document.hidden && api('GET').catch(() => {})
let queue = Promise.resolve()
function save(fn) { // show the change now; send saves one at a time, replaying the change if the server copy moved on
  const base = data, old = JSON.stringify(data.blocks); fn(data); if (fn !== undoing && JSON.stringify(data.blocks) !== old) undos = [...undos, [JSON.parse(old), JSON.parse(JSON.stringify(data.blocks))]].slice(-20)
  rerender(); busy++
  queue = queue.then(async () => {
    if (data !== base) fn(data)
    if (await api('PUT', { data, updateTime: rev }) === 409) { fn(data); await api('PUT', { data, updateTime: rev }) }
  }).catch(e => toast(`Not saved: ${e.message}`)).finally(() => busy--)
}
// Undo for the schedule: put back only the blocks that change touched, so edits synced from elsewhere stay.
let undos = [], undoing
function undo() {
  const u = undos.pop(); if (!u) return toast('Nothing to undo')
  const [was, now] = u, same = (a, b) => JSON.stringify(a) === JSON.stringify(b), by = (l, id) => l.find(b => b.id === id)
  const ids = [...new Set([...was, ...now].map(b => b.id))].filter(id => !same(by(was, id), by(now, id)))
  save(undoing = d => { d.blocks = [...d.blocks.filter(b => !ids.includes(b.id)), ...was.filter(b => ids.includes(b.id))] }); toast('Schedule change undone')
}
addEventListener('keydown', e => { if ((e.metaKey || e.ctrlKey) && !e.shiftKey && e.key === 'z' && !e.target.closest?.('input,textarea,select')) { e.preventDefault(); undo() } })
/** Every change to the plan goes through here, so clashes sort themselves out when that is switched on. */
const plan = fn => save(d => { fn(d); if (d.prefs.autoMove) C.reflow(d) })
const complete = id => save(d => { const t = C.task(d, id); C.setDone(d, t); if (t.done && d.prefs.autoMove) C.finishEarly(d, t) })
// ponytail: every request is a Vercel function call, so pull only when the tab comes back and every 5 minutes while
// it is in front; switch to Firestore listeners if Google sign-in is ever enabled.
let last = Date.now(); const maybePull = (min = 60000) => Date.now() - last > min && (last = Date.now(), pull())
setInterval(() => maybePull(300000), 60000); addEventListener('focus', () => maybePull()); document.addEventListener('visibilitychange', () => maybePull())
const signOut = () => { ls('token', null); ls('ai', null); user = data = null; rerender() }
let toastT; function toast(t) { t = tr(t); const el = document.querySelector('.toast') || document.body.appendChild(Object.assign(document.createElement('div'), { className: 'toast' })); el.textContent = t; el.hidden = false; clearTimeout(toastT); toastT = setTimeout(() => el.hidden = true, 3000) }

// ---- Colors: same rules as the Mac app ----
const areaTint = a => a.hex || PAL[Math.abs(a.color ?? parseInt(a.id.slice(0, 2), 16)) % 8]
const goalTint = g => PAL[Math.abs(g.color || 0) % 8]
function tint(goalID, taskID) {
  const g = data.goals.find(x => x.id === goalID); if (g) return goalTint(g)
  const t = data.tasks.find(x => x.id === taskID), a = t && data.areas.find(x => x.id === t.areaID)
  return a ? areaTint(a) : '#A1A1AA'
}
const areas = () => data.areas.filter(a => !a.archived && !a.done)
const aicon = a => a ? a.icon || (a.isClass ? '◆' : '■') : '○'
let jump = null
const go = d => { jump = d; location.hash = 'Day' }
const editArea = (id, f) => save(d => f(d.areas.find(a => a.id === id)))

// ---- AI: Claude through /api/ai or the person's own key, with the same context and memory the Mac app uses ----
/** The service picked in Settings, with its key and model. Kept on this device (localStorage), never in the synced document. */
const mine = () => { const a = ls('ai'); return PROVIDERS[a?.on] ? { id: a.on, key: '', ...a[a.on] } : null }
const call = (o, ...x) => fetch(...own(o, ...x)).catch(() => { throw new Error(fill("Couldn't reach {0}. Check your connection, then try again.", PROVIDERS[o.id][0])) })
async function ai(messages, onTok, aiSessionId) {
  const o = mine()
  if (o && !(o.key && o.model)) throw new Error(tr('Add your API key and choose a model in Settings, under Coach.'))
  const r = o ? await call(o, messages, !!onTok) : await fetch(BASE + '/api/ai', { method: 'POST', headers: auth(), body: JSON.stringify({ model: data.prefs.models?.bearing || 'anthropic/claude-sonnet-5.5', messages, stream: !!onTok, max_tokens: 2048, ...(aiSessionId && { aiSessionId }) }) })
  if (!r.ok) { const j = await r.json().catch(() => ({})); throw new Error(o ? refusal(j, o, r.status) : j.error?.message || j.error || `The coach is unavailable (${r.status}).`) }
  if (!onTok) return (await r.json()).choices?.[0]?.message?.content || ''
  const rd = r.body.getReader(), dec = new TextDecoder(); let buf = '', all = ''
  for (;;) {
    const { value, done } = await rd.read(); if (done) break
    buf += dec.decode(value, { stream: true }); const lines = buf.split('\n'); buf = lines.pop()
    for (const l of lines) { if (!l.startsWith('data: ') || l === 'data: [DONE]') continue
      try { const t = JSON.parse(l.slice(6)).choices?.[0]?.delta?.content; if (t) { all += t; onTok(t) } } catch {} }
  }
  return all
}
const json = s => { try { return JSON.parse(s.slice(s.indexOf('{'), s.lastIndexOf('}') + 1)) } catch { return null } }
function split(text) {
  const shown = text.replace(/<(remember|visual|look)>[\s\S]*?(<\/\1>|$)/g, '').replace(/<actions>[\s\S]*?(<\/actions>|$)/, '').trim()
  return [shown, actions(text)]
}
function learn(text) {
  const f = [...text.matchAll(/<remember>([^<]+)<\/remember>/g)].map(m => m[1].trim()).filter(Boolean)
  if (f.length) save(d => { const m = d.memory || []; for (const x of f) if (!m.some(y => y.toLowerCase() === x.toLowerCase())) m.push(x); d.memory = m.slice(-80) })
}
const HERE = { tz: Intl.DateTimeFormat().resolvedOptions().timeZone }
const perform = (d, x) => act(d, x, C, (day, time) => { const s = C.parseDay(day || C.dayKey()), [h, m] = time.split(':').map(Number); s.setHours(h, m); return s })

// ---- Notifications while a tab is open ----
const sw = null
async function notify(title, body) {
  if (ls('notify') === false || globalThis.Notification?.permission !== 'granted') return
  const r = await sw?.catch(() => null); r ? r.showNotification(title, { body, icon: '../icon.png', tag: title }) : new Notification(title, { body, icon: '../icon.png' })
}
setInterval(() => {
  if (!data?.blocks) return
  watchPlaces()
  const now = Date.now(), seen = ls('seen') || {}
  for (const b of data.blocks) { const s = +new Date(b.start); if (s > now - 60000 && s <= now + 60000 && !seen[b.id]) { seen[b.id] = 1; notify(`Starting: ${b.title}`, `${clock(b.start)} – ${clock(b.end)}`) } }
  for (const t of data.tasks) { if (t.done || !t.reminders) continue // a ringing reminder repeats each minute for half an hour, until the task is done or opened
    for (const r of t.reminders) { const ago = now - new Date(r), n = Math.floor(ago / 60000), key = `${t.id}${r}${n}`
      if (ago >= 0 && ago < (t.nag && !seen['hush' + t.id + r] ? 1800000 : 60000) && !seen[key]) { seen[key] = 1; notify(t.title, tr(t.nag ? 'Reminder: open the task or finish it to stop' : 'Reminder')) } } }
  const every = data.prefs.breakEvery, run = ls('focus'); if (every && run && !run.pausedAt) { const n = Math.floor(((now - run.start) / 1000 - run.paused) / 60 / every); if (n > 0 && !seen[`br${run.start}${n}`]) { seen[`br${run.start}${n}`] = 1; notify(tr('Time for a short break'), `${n * every} minutes of focus so far`) } }
  const f = ls('focus'); if (f && !f.pausedAt && !f.told && now >= f.start + f.minutes * 60000 + f.paused * 1000) { f.told = 1; ls('focus', f); notify(tr('Focus session done'), f.title) }
  ls('seen', Object.fromEntries(Object.entries(seen).slice(-200)))
}, 20000)

// ---- Themes: light, dark or the system's, with any accent color ----
const night = matchMedia('(prefers-color-scheme: dark)'), isDark = () => data?.prefs?.appearance ? data.prefs.appearance === 'dark' : night.matches
night.addEventListener('change', () => { look(); rerender() })
function look() {
  setLang(data?.prefs?.lang)
  const p = data?.prefs || {}, r = document.documentElement; p.appearance ? r.dataset.look = p.appearance : delete r.dataset.look
  p.accent ? r.style.setProperty('--accent', p.accent) : r.style.removeProperty('--accent'); r.toggleAttribute('data-accent', !!p.accent)
  const t = p.theme?.[isDark() ? 'dark' : 'light']; r.toggleAttribute('data-theme', !!t)
  for (const k of ['bg', 'card', 'ink']) t ? r.style.setProperty('--t-' + k, t[k]) : r.style.removeProperty('--t-' + k)
}

// ---- Shell ----
/** Someone who has travelled can keep their plan at the same clock times. The zone the plan was made in syncs, so only one device moves it. */
let asked
function travel() {
  const here = Intl.DateTimeFormat().resolvedOptions().timeZone, home = data?.prefs?.homeZone; if (!data?.prefs || data.error || asked || home === here) return
  asked = 1; if (!home) return save(d => { d.prefs.homeZone = here })
  if (C.zoneOffset(home) === C.zoneOffset(here) || ls('stay') === home + here) return
  const n = data.blocks.filter(b => !b.done && new Date(b.start) > Date.now()).length
  if (n && !confirm(`${home.replace(/_/g, ' ')} → ${here.replace(/_/g, ' ')}\n${tr('Your time zone changed. Keep upcoming blocks at the same clock times?')}`)) return ls('stay', home + here)
  save(d => { if (d.prefs.homeZone === home) { C.shiftZone(d, home, here); d.prefs.homeZone = here } })
}
function App() {
  const [, tick] = useState(0), [page, setPage] = useState(location.hash.slice(1) || 'Day')
  rerender = () => { look(); beacon(ls('focus')); tick(n => n + 1); setTimeout(travel) }
  useEffect(() => { ls('token') ? api('GET').catch(e => { data = { error: e.message }; rerender() }) : (user = null, rerender()) }, [])
  useEffect(() => { const f = () => location.hash.startsWith('#t=') ? (ls('token', location.hash.slice(3)), location.replace(location.pathname)) : setPage(location.hash.slice(1) || 'Day'); addEventListener('hashchange', f); return () => removeEventListener('hashchange', f) }, [])
  if (user === undefined && ls('token')) return null
  if (!user) return html`<div class="login"><div><img src="../icon.png" alt=""/><h1>Bearing</h1><p class="sub">Plan, focus and reflect with an AI coach. Synced with the Mac and iPhone apps.</p>
    <p class="sub" style="margin-top:16px">On your Mac or iPhone, open <b>Settings › Agents › Windows and the web</b> and choose <b>Copy Sign-In Key</b>. Paste it here.</p>
    <form class="row" style="margin-top:16px" onSubmit=${e => { e.preventDefault(); const k = e.target.k.value.trim(); if (/^bk_[A-Za-z0-9_-]+_[a-f0-9]{64}$/.test(k)) { ls('token', k); api('GET').catch(() => {}) } else toast('That key looks incomplete.') }}>
      <input name="k" placeholder="bk_…" autocomplete="off"/><button class="primary">Sign in</button></form></div></div>`
  if (!data || data.error) return html`<div class="login"><div><h1>${data?.error ? tr('Can\'t open your data') : tr('Loading…')}</h1><p class="sub">${data?.error || ''}</p>${data?.error && html`<button onClick=${signOut}>Sign out</button>`}</div></div>`
  // Links from the Android app: shared text becomes a task (in the fragment, so it never reaches a server log), and shortcuts start the timer.
  if (page.startsWith('add=')) { const t = decodeURIComponent(page.slice(4)).trim().slice(0, 500); setTimeout(() => { if (!location.hash.startsWith('#add=')) return; location.hash = 'Day'; if (t) { save(d => C.addTask(d, { title: t })); toast('Added to your tasks') } }) }
  if (page === 'five') setTimeout(() => { const o = C.oneThing(data); ls('focus') ? location.hash = 'Focus' : startFocus({ minutes: 5, warm: true, title: o?.title || 'Focus', goalID: '' }) })
  const P = { Day, Week, Month, Views, Focus, Projects, Goals, Coach, Journal, Insights, Settings }[page] || Day
  const k = C.dayKey(), due = data.tasks.filter(t => !t.done && t.due && C.dayKey(t.due) <= k).length
  return html`<div class="top"><div class="logo"><img src="../icon.png" alt=""/>Bearing</div>
    <nav class="modes">${MODES.map(([id, l]) => html`<a href=${'#' + id} class=${id === page ? 'on' : ''}>${tr(l)}</a>`)}</nav>
    <div class="right">${due > 0 && html`<span class="chip" style="--c:${PAL[1]}" title="Due today or overdue">${due} ${tr('due')}</span>`}
      <a href="#Settings" class="avatar" title=${user.email}>${user.email.slice(0, 2).toUpperCase()}</a></div></div><${P}/>`
}

// ---- Day: tasks panel, Planned/Actual calendar, day panel ----
function Day() {
  const [day, setDay] = useState(() => { const j = jump || new Date(); jump = null; return j }), [plan, setPlan] = useState(null)
  return html`<div class="day"><${TasksPanel}/><${Calendar} day=${day} setDay=${setDay} onPlan=${() => setPlan({})}/><${DayPanel} day=${day} onPlan=${() => setPlan({})}/>
    ${plan && html`<${PlanModal} close=${() => setPlan(null)}/>`}</div>`
}
function TasksPanel() {
  const [done, setDone] = useState(false), [q, setQ] = useState(''), saved = (data.views || []).filter(v => v.filter), tags = [...new Set(data.tasks.filter(t => !t.done).flatMap(t => t.tags || []))].sort()
  const open = t => (done || !t.done) && C.matches(t, q)
  const keep = () => { const name = prompt('Name this filter', q)?.trim(); const v = { id: C.uuid(), name, icon: 'line.3.horizontal.decrease.circle', group: 'None', sort: 'Due date', showDone: false, filter: q.trim() }; if (name) save(d => { d.views = [...(d.views || []), v] }) }
  const list = [...areas().map(a => ({ a, c: areaTint(a), tasks: data.tasks.filter(t => t.areaID === a.id && open(t)) })),
    { a: null, c: '#A1A1AA', tasks: data.tasks.filter(t => open(t) && !areas().some(a => a.id === t.areaID)) }]
  return html`<div class="panel"><div class="ptitle"><span class="grow">All tasks</span><label class="small mute row" style="gap:6px"><input type="checkbox" class="switch" checked=${done} onChange=${() => setDone(!done)}/>Done</label></div>
    <div class="row" style="gap:6px;margin:8px 0"><input class="grow" type="search" aria-label="Filter tasks" placeholder="Filter: #tag p1 today <30m" title="Words must all match: #tag, p1 to p4, today, overdue, week, nodate, <30m, or any text" value=${q} onInput=${e => setQ(e.target.value)}/>${q.trim() && !saved.some(v => v.filter === q.trim()) && html`<button class="ghost" onClick=${keep}>Save</button>`}</div>
    ${saved.length + tags.length > 0 && html`<div class="row wrap" style="gap:6px;margin-bottom:8px">${saved.map(v => html`<span class="chip" style="--c:var(--brand)"><button style="opacity:1" onClick=${() => setQ(q === v.filter ? '' : v.filter)}>${v.name}</button><button aria-label=${`Delete ${v.name}`} onClick=${() => confirm(`Delete the filter "${v.name}"?`) && save(d => { d.views = d.views.filter(x => x.id !== v.id) })}>×</button></span>`)}
      ${tags.map(x => html`<button class="tag" onClick=${() => setQ(q === '#' + x ? '' : '#' + x)}>#${x}</button>`)}</div>`}
    ${(q ? list.filter(g => g.tasks.length) : list).map(({ a, c, tasks }) => html`<div class="group" style="--c:${c}">
      <div class="ghead"><span class="gicon">${aicon(a)}</span>${a?.name || tr('Unsorted')}</div>
      ${tasks.filter(t => !t.sub).map(t => html`<${TaskRow} t=${t} key=${t.id}/>`)}
      <${AddRow} areaID=${a?.id}/>
      ${(a?.subs || []).map(s => html`<div class="ghead" style="padding-left:24px;font-size:15px"><span class="gicon" style="width:28px;height:28px">▪</span>${s}</div>
        ${tasks.filter(t => t.sub === s).map(t => html`<${TaskRow} t=${t} sub key=${t.id}/>`)}<${AddRow} areaID=${a.id} sub=${s}/>`)}</div>`)}
    <div class="row small" style="margin-top:12px"><a class="mute" href="#Projects">Manage classes and projects</a></div></div>`
}
function TaskRow({ t, sub }) {
  const [edit, setEdit] = useState(false)
  return html`<div class=${'task' + (sub ? ' sub' : '') + (t.done ? ' done' : '')} draggable="true" onDragStart=${e => e.dataTransfer.setData('text/task', t.id)}>
    <button class=${'check' + (t.done ? ' on' : '')} aria-label="Complete" onClick=${() => complete(t.id)}>${t.done ? '✓' : ''}</button>
    <div class="t" onClick=${() => setEdit(true)} style="cursor:pointer">${t.title}
      <${Meta} t=${t} extra=${C.goalTitle(data, t.goalID)}/></div>
    ${edit && html`<${TaskEditor} t=${t} close=${() => setEdit(false)}/>`}</div>`
}
function TaskEditor({ t, close }) {
  const ch = (k, v) => save(d => C.updateTask(d, C.task(d, t.id), { [k]: v })), a = data.areas.find(x => x.id === t.areaID)
  const block = () => { const m = t.estimate || data.prefs.blockMinutes || 60, s = C.nextFree(data, m, new Date(), t.areaID); if (!s) return toast('No free slot that long in the next two weeks. Try Split.'); plan(d => C.addBlock(d, { title: t.title, start: s, minutes: m, goalID: t.goalID, taskID: t.id })); toast(`Blocked ${dayName(s)} ${clock(s)}`); close() }
  const split = () => { const now = new Date(), n = C.splitTask(structuredClone(data), t, now).length; if (!n) return toast('Its planned time is already booked, or nothing is free'); save(d => { C.splitTask(d, C.task(d, t.id), now) }); toast(`Booked in ${n} piece${n === 1 ? '' : 's'}`); close() }
  const guess = !t.estimate && C.suggestMinutes(data, t.title, t.areaID), subs = t.subtasks || [], rem = t.reminders || [], local = d => `${C.dayKey(d)}T${clock(d)}`
  useEffect(() => { const s = ls('seen') || {}; for (const r of rem) if (new Date(r) <= new Date()) s['hush' + t.id + r] = 1; ls('seen', s) }, [])
  const list = (k, l) => ch(k, l), [sending, setSending] = useState(false), log = toLog(t)
  return html`<div class="modal" onClick=${e => e.target === e.currentTarget && close()}><div>
    <input class="plain" style="font-size:20px;font-weight:700" value=${t.title} onChange=${e => ch('title', e.target.value)}/>
    <div class="field"><span>Due</span><input type="date" value=${t.due ? C.dayKey(t.due) : ''} onChange=${e => ch('due', C.parseDay(e.target.value))}/></div>
    <div class="field"><span>Starts</span><input type="date" value=${t.starts ? C.dayKey(t.starts) : ''} onChange=${e => ch('starts', e.target.value ? C.iso(C.parseDay(e.target.value)) : null)}/></div>
    <div class="field"><span>Planned time (minutes)${guess && html` <button class="tag" onClick=${() => ch('estimate', guess)}>Similar tasks took ${guess}m</button>`}</span><input type="number" min="5" max="6000" step="5" value=${t.estimate || ''} onChange=${e => ch('estimate', Math.max(0, Math.round(+e.target.value)) || null)}/></div>
    <div class="field"><span>Tags</span><input placeholder="deep, errands" value=${(t.tags || []).join(', ')} onChange=${e => ch('tags', [...new Set(e.target.value.split(/[,\s]+/).map(x => x.replace(/^#+/, '')).filter(Boolean))])}/></div>
    <div class="field" style="align-items:flex-start"><span>Reminders<div class="small mute">On the web these need Bearing open in a tab</div></span><div style="text-align:right">${rem.map(r => html`<div class="small">${day2(r)} <button class="ghost" style="padding:0 6px" aria-label="Remove reminder" onClick=${() => list('reminders', rem.filter(x => x !== r))}>×</button></div>`)}
      <input type="datetime-local" aria-label="Add a reminder" min=${local(new Date())} onChange=${e => { if (!e.target.value) return; const r = C.iso(e.target.value); e.target.value = ''; if (!rem.includes(r)) list('reminders', [...rem, r].sort()) }}/></div></div>
    <${Place} t=${t}/>
    ${rem.length > 0 && html`<div class="field"><span>Keep ringing until I open or finish it</span><input type="checkbox" class="switch" checked=${!!t.nag} onChange=${e => ch('nag', e.target.checked)}/></div>`}
    <div class="field"><span>Class or project</span><select value=${t.areaID || ''} onChange=${e => save(d => C.updateTask(d, C.task(d, t.id), { areaID: e.target.value || null, sub: null }))}><option value="">None</option>${areas().map(x => html`<option value=${x.id}>${x.name}</option>`)}</select></div>
    ${a?.subs?.length > 0 && html`<div class="field"><span>Sub-project</span><select value=${t.sub || ''} onChange=${e => ch('sub', e.target.value || null)}><option value="">None</option>${a.subs.map(s => html`<option>${s}</option>`)}</select></div>`}
    <div class="field"><span>Goal</span><select value=${t.goalID || ''} onChange=${e => ch('goalID', e.target.value || null)}><option value="">None</option>${C.goals(data).map(g => html`<option value=${g.id}>${g.title}</option>`)}</select></div>
    <div class="field"><span>Priority</span><select value=${t.priority} onChange=${e => ch('priority', +e.target.value)}>${[4, 3, 2, 1].map(p => html`<option value=${p}>${p === 1 ? tr('Normal') : 'P' + (5 - p)}</option>`)}</select></div>
    <div style="margin-top:12px">${subs.map(x => html`<div class="row" style="padding:3px 0"><button class=${'check' + (x.done ? ' on' : '')} aria-label=${`Complete ${x.title}`} onClick=${() => list('subtasks', subs.map(y => y.id === x.id ? { ...y, done: !y.done } : y))}>${x.done ? '✓' : ''}</button><span class="grow" style=${x.done ? 'opacity:.5;text-decoration:line-through' : ''}>${x.title}</span><button class="ghost" style="padding:0 8px" aria-label=${`Delete ${x.title}`} onClick=${() => list('subtasks', subs.filter(y => y.id !== x.id))}>×</button></div>`)}
      <form onSubmit=${e => { e.preventDefault(); const v = e.target.s.value.trim(); if (v) list('subtasks', [...subs, { id: C.uuid(), title: v, done: false }]); e.target.reset() }}><input name="s" placeholder="+ Add a sub-task" autocomplete="off"/></form></div>
    <textarea style="margin-top:12px;min-height:80px" placeholder="Notes" onChange=${e => ch('notes', e.target.value)}>${t.notes}</textarea>
    ${t.resources?.map(r => html`<div class="row small">${/^https?:/i.test(r) ? html`<a class="grow" href=${r} target="_blank" rel="noopener">${r}</a>` : html`<span class="grow mute" title="A file on your Mac">${r}</span>`}<button class="ghost" style="padding:0 8px" aria-label="Remove link" onClick=${() => ch('resources', t.resources.filter(x => x !== r))}>×</button></div>`)}
    <form onSubmit=${e => { e.preventDefault(); const v = e.target.l.value.trim(); if (v) ch('resources', [...new Set([...(t.resources || []), v])]); e.target.reset() }}><input name="l" type="url" placeholder="+ Attach a link (image, file or page)" autocomplete="off"/></form>
    ${log && html`<button disabled=${sending} onClick=${() => { setSending(true); sendLog(t, log).then(() => toast(fill('Sent to {0}', log.kind)), e => toast(e.message)).then(() => setSending(false)) }}>${sending ? tr('Sending…') : fill('Log {0} to {1}', dur(log.seconds), log.kind)}</button>`}
    <div class="row" style="margin-top:18px"><button onClick=${block}>Block time</button><button onClick=${split} title="Spread the planned time over free gaps">Split</button><button class="ghost" onClick=${() => { if (confirm(`Delete "${t.title}"?`)) { save(d => C.deleteTask(d, C.task(d, t.id))); close() } }}>Delete</button><span class="grow"/><button class="primary" onClick=${close}>Done</button></div></div></div>`
}
const day2 = r => `${new Date(r).toLocaleDateString(lang(), { month: 'short', day: 'numeric' })} ${clock(r)}`
function AddRow({ areaID, sub }) {
  const [v, setV] = useState('')
  return html`<form class=${'addrow' + (sub ? ' sub' : '')} style=${sub ? 'padding-left:72px' : ''} onSubmit=${e => { e.preventDefault(); if (v.trim()) save(d => C.addTask(d, { title: v.trim(), areaID, sub })); setV('') }}>
    <input placeholder="+ Add task…" value=${v} onInput=${e => setV(e.target.value)}/></form>`
}
const HPX = 64
function Calendar({ day, setDay, onPlan }) {
  const ref = useRef(), [, t] = useState(0), [over, setOver] = useState(false)
  useEffect(() => { const i = setInterval(() => t(n => n + 1), 60000); return () => clearInterval(i) }, [])
  const p = data.prefs, h0 = Math.max(0, (p.dayStart ?? 8) - 1), h1 = Math.min(24, (p.dayEnd ?? 20) + 2), base = new Date(day); base.setHours(h0, 0, 0, 0)
  const y = d => (new Date(d) - base) / 3600000 * HPX, isToday = sameDay(day, new Date())
  useEffect(() => { if (ref.current) ref.current.scrollTop = isToday ? Math.max(0, y(new Date()) - 160) : 0 }, [C.dayKey(day)])
  const blocks = data.blocks.filter(b => sameDay(b.start, day)), sess = data.sessions.filter(s => sameDay(s.start, day))
  const at = e => { const r = e.currentTarget.getBoundingClientRect(), m = Math.floor((e.clientY - r.top) / HPX * 4) / 4; const s = new Date(base); s.setMinutes(m * 60); return s }
  const add = e => { const s = at(e), v = prompt(`${tr('New block at')} ${clock(s)}\n${tr('End with a time and place, like 3pm London, to use that time instead')}`), z = v && C.zoned(v, s); if (v?.trim()) plan(d => C.addBlock(d, { title: z?.title || v.trim(), start: z?.start || s, minutes: p.blockMinutes || 60 })) }
  const drop = e => { e.preventDefault(); setOver(false); const id = e.dataTransfer.getData('text/task'), tk = data.tasks.find(x => x.id === id); if (tk) { const s = at(e); plan(d => C.addBlock(d, { title: tk.title, start: s, minutes: tk.estimate || p.blockMinutes || 60, goalID: tk.goalID, taskID: tk.id })) } }
  const editBlock = (e, b) => { e.stopPropagation(); const v = prompt('Rename the block, or clear the name to delete it', b.title); if (v === null) return; save(d => { if (!v.trim()) d.blocks = d.blocks.filter(x => x.id !== b.id); else d.blocks.find(x => x.id === b.id).title = v.trim() }) }
  const zone = p.zone, there = d => { try { return new Date(d).toLocaleTimeString(lang(), { timeZone: zone, hour: '2-digit', minute: '2-digit', hour12: false }) } catch { return '' } }
  return html`<div class="panel cal"><div class="calhead"><button class="ghost" onClick=${() => setDay(addDays(day, -1))} aria-label="Previous day">‹</button>
    <button class="ghost" onClick=${() => setDay(addDays(day, 1))} aria-label="Next day">›</button><button disabled=${isToday} onClick=${() => setDay(new Date())}>Today</button>
    <div class="grow" style="text-align:center;font-weight:700;font-size:18px">${day.toLocaleDateString(lang(), { weekday: 'short' })}<span class="dnum" style=${isToday ? '' : 'background:var(--hover);color:var(--ink)'}>${day.getDate()}</span></div>
    ${undos.length > 0 && html`<button class="ghost" title="Undo the last schedule change (⌘Z)" onClick=${undo}>Undo</button>`}<button class="primary" onClick=${onPlan}>Plan with Coach</button></div>
    <div class="cols"><span/><span>Planned</span><span>Actual</span></div>
    <div class="grid" ref=${ref}><div class="hours" style=${`height:${(h1 - h0) * HPX}px`}>
      ${[...Array(h1 - h0)].map((_, i) => html`<div class="hl" style=${`top:${i * HPX}px`}/><span class="hlab" style=${`top:${i * HPX}px`}>${String(h0 + i).padStart(2, '0')}:00${zone && html`<br/><span style="color:var(--faint)">${there(+base + i * 3600000)}</span>`}</span>`)}
      <div class=${'lane plan' + (over ? ' over' : '')} style="height:100%" onClick=${add} onDragOver=${e => { e.preventDefault(); setOver(true) }} onDragLeave=${() => setOver(false)} onDrop=${drop}>
        ${blocks.map(b => html`<div class=${'blk' + (b.done ? ' done' : '')} style=${`--c:${tint(b.goalID, b.taskID)};top:${y(b.start)}px;height:${Math.max(24, y(b.end) - y(b.start) - 2)}px`} onClick=${e => editBlock(e, b)}><b>${b.title}</b>${clock(b.start)} – ${clock(b.end)}</div>`)}</div>
      <div class="lane act" style="height:100%">${sess.map(s => { const e = +new Date(s.start) + (s.seconds + s.pausedSeconds) * 1000
        return html`<div class="blk" style=${`--c:${tint(s.goalID, s.taskID)};top:${y(s.start)}px;height:${Math.max(24, y(e) - y(s.start) - 2)}px`}><b>${s.title || 'Focus'} <span style="float:right">${C.quality(s)}%</span></b>${clock(s.start)} – ${clock(e)}</div>` })}
        ${(data.checkIns || []).filter(s => sameDay(s.start, day)).map(s => { const e = +new Date(s.start) + s.seconds * 1000
          return html`<div class="blk" title=${`${s.title}, ${clock(s.start)} – ${clock(e)}`} style=${`--c:${s.goalID ? tint(s.goalID) : '#94a3b8'};top:${y(s.start)}px;height:${Math.max(16, y(e) - y(s.start) - 2)}px;overflow:hidden;padding-top:0;padding-bottom:0`}><b>${s.title}</b></div>` })}</div>
      ${isToday && html`<div class="now" style=${`top:${y(new Date())}px`}><span>${clock(new Date())}</span></div>`}</div></div></div>`
}
function DayPanel({ day, onPlan }) {
  const k = C.dayKey(day), focused = data.sessions.filter(s => sameDay(s.start, day)).reduce((a, s) => a + s.seconds, 0)
  const planned = data.blocks.filter(b => sameDay(b.start, day)).reduce((a, b) => a + (new Date(b.end) - new Date(b.start)) / 1000, 0)
  const due = data.tasks.filter(t => !t.done && t.due && C.dayKey(t.due) <= k), pct = planned ? Math.min(100, Math.round(focused / planned * 100)) : 0
  const j = data.journal.find(x => x.id === k), steps = [['Plan', planned > 0, onPlan], ['Focus', focused > 0, () => location.hash = 'Focus'], ['Reflect', !!j?.text, () => location.hash = 'Journal']]
  const load = C.workload(data, day), next = upcoming().find(c => c.left >= 0)
  const [sheet, setSheet] = useState(null), review = C.latest(data.weekReviews), life = C.latest(data.lifeChecks)
  return html`<div class="panel first">${sheet === 'review' && html`<${ReviewModal} close=${() => setSheet(null)}/>`}${sheet === 'life' && html`<${LifeModal} close=${() => setSheet(null)}/>`}
    ${k === C.dayKey() && html`<${Brief}/><${OneThing}/>`}<div class="big">${pct}%</div><div class="bar"><i style=${`width:${pct}%`}/></div>
    <p class="sub small">${dur(focused)} focused / ${dur(planned)} planned · ${due.length} due</p>
    ${load.planned > 0 && html`<p class="small" style=${load.over ? 'color:var(--now);font-weight:600' : 'color:var(--mute)'}>${load.over ? fill('Overloaded: {0} of work for a {1} day. Move {2} elsewhere.', dur(load.planned * 60), dur(load.limit * 60), dur((load.planned - load.limit) * 60)) : fill('{0} left before the day is full', dur((load.limit - load.planned) * 60))}</p>`}
    <div class="pills">${steps.map(([l, on, f]) => html`<button class="pill" onClick=${f}><span class=${'dot' + (on ? ' on' : '')}>${on ? '✓' : ''}</span>${tr(l)}</button>`)}</div>
    <div class="pills">${[['Weekly review', review?.id > C.dayKey(addDays(new Date(), -7)), 'review'], ['Life check', life?.id > C.dayKey(addDays(new Date(), -30)), 'life']].map(([l, on, s]) => html`<button class="pill" onClick=${() => setSheet(s)}><span class=${'dot' + (on ? ' on' : '')}>${on ? '✓' : ''}</span>${tr(l)}</button>`)}</div>
    ${data.habits?.length > 0 && html`<div class="pills">${data.habits.map(h => { const on = h.days.includes(k); return html`<button class="pill" aria-pressed=${on} onClick=${() => tick(h, k)}><span class=${'dot' + (on ? ' on' : '')}>${on ? '✓' : ''}</span>${h.name}</button>` })}</div>`}
    ${next && html`<p class="small mute">${next.left ? fill(next.left === 1 ? '1 day to {1}' : '{0} days to {1}', next.left, next.title) : fill('{0} is today', next.title)}</p>`}
    ${due.length > 0 && html`<div class="sect"><h3>Due</h3>${due.map(t => html`<div class="row small" style="padding:4px 0"><button class="check" style=${`--c:${tint(t.goalID, t.id)}`} aria-label="Complete" onClick=${() => complete(t.id)}/>${t.title}</div>`)}</div>`}
    <div class="sect"><h3>Sessions</h3>${data.sessions.filter(s => sameDay(s.start, day)).map(s => html`<div class="row" style="padding:4px 0"><span class="sw" style=${`--c:${tint(s.goalID, s.taskID)};width:8px;height:8px`}/><div class="grow">${s.title || 'Focus'}<div class="small mute">${clock(s.start)} · ${dur(s.seconds)}</div></div><b>${C.quality(s)}%</b></div>`)}
      ${!data.sessions.some(s => sameDay(s.start, day)) && html`<p class="sub small">No focus sessions yet.</p>`}</div>
    <div class="sect"><h3>Notes</h3><textarea key=${k} placeholder="How did the day go?" onChange=${e => save(d => C.writeJournal(d, k, e.target.value, true))}>${j?.text || ''}</textarea></div></div>`
}
// ---- One thing, weekly review, life check ----
const startFocus = f => { ls('focus', { start: Date.now(), minutes: 25, paused: 0, pausedAt: null, distractions: 0, ...f }); location.hash = 'Focus' }
function OneThing() {
  const [v, setV] = useState(''), o = C.oneThing(data), t = o && data.tasks.find(t => t.id === o.taskID), done = o?.done || t?.done, b = o && data.blocks.find(b => b.id === o.blockID)
  const set = e => { e.preventDefault(); if (v.trim()) { save(d => C.setOneThing(d, v)); setV('') } }
  if (!o) return html`<form class="card one" onSubmit=${set}><b>What one thing would make today count?</b><div class="row" style="margin-top:8px"><input list="open-tasks" placeholder="Pick or type it" aria-label="Today's one thing" value=${v} onInput=${e => setV(e.target.value)}/>
    <datalist id="open-tasks">${data.tasks.filter(t => !t.done).slice(0, 40).map(t => html`<option value=${t.title}/>`)}</datalist><button class="primary">Set</button></div></form>`
  return html`<div class="card one"><span class="small mute">Today's one thing${b ? ` · ${clock(b.start)}` : ''}</span><div class="row" style="margin:6px 0 10px"><button class=${'check' + (done ? ' on' : '')} aria-label=${done ? 'Mark not done' : 'Mark done'} style="--c:var(--brand)" onClick=${() => save(d => C.finishOneThing(d, !done))}>${done ? '✓' : ''}</button><b class="grow" style=${done ? 'text-decoration:line-through' : ''}>${o.title}</b></div>
    <div class="row">${!done && !ls('focus') && html`<button onClick=${() => startFocus({ minutes: 5, warm: true, title: o.title, goalID: t?.goalID || '' })}>Start with 5 minutes</button>`}<button class="ghost" onClick=${() => { setV(o.title); save(d => { delete d.oneThing }) }}>Change</button></div></div>`
}
function ReviewModal({ close }) {
  const old = C.latest(data.weekReviews), now = old?.id === C.dayKey() ? old : null, since = addDays(new Date(), -7)
  const [step, setStep] = useState(0), [wins, setWins] = useState([...(now?.wins || ['']), '']), [imp, setImp] = useState([...(now?.improve || []), '']), [top, setTop] = useState([0, 1, 2].map(i => now?.top[i] || '')), [hold, setHold] = useState(true)
  const lines = (label, l, set, hint) => html`<div class="field" style="margin-top:14px"><span>${label}</span><div>${l.map((x, i) => html`<input style="margin-bottom:6px" placeholder=${hint} aria-label=${`${label} ${i + 1}`} value=${x} onInput=${e => set(l.map((y, j) => j === i ? e.target.value : y))}/>`)}<button class="ghost" onClick=${() => set([...l, ''])}>Add another</button></div></div>`
  const done = data.tasks.filter(t => t.done && t.doneAt && new Date(t.doneAt) > since)
  const next = () => step < 2 ? setStep(step + 1) : (save(d => C.saveReview(d, { wins, improve: imp, top }, { hold })), toast('Review saved'), close())
  return html`<div class="modal" onClick=${e => e.target === e.currentTarget && close()}><div role="dialog" aria-label="Weekly review"><h1 style="font-size:24px">${tr(['How did your week go?', 'Are your goals on track?', 'Pick your top three'][step])}</h1>
    <p class="sub small">${[fill('{0} focused, {1} tasks done. Aim for two wins for every thing to improve.', dur(data.sessions.filter(s => new Date(s.start) > since).reduce((a, s) => a + s.seconds, 0)), done.length), tr('Be honest. You can change this any time.'), tr('The three things that matter most in the next week.')][step]}</p>
    ${step === 0 && html`${lines(tr('Wins'), wins, setWins, tr('Something that went well'))}${lines(tr('To improve'), imp, setImp, tr('Something to do differently'))}`}
    ${step === 1 && (C.goals(data).length ? C.goals(data).map(g => html`<div class="row" style="padding:8px 0"><b class="grow">${g.title}</b><select style="width:140px" aria-label=${g.title} value=${g.status || 'none'} onChange=${e => save(d => { d.goals.find(x => x.id === g.id).status = e.target.value })}>${[['none', 'Not reviewed'], ['onTrack', 'On track'], ['adjust', 'Adjust'], ['offTrack', 'Off track']].map(([v, l]) => html`<option value=${v}>${tr(l)}</option>`)}</select></div>`) : html`<p class="sub">No goals yet. Add some on the Goals page.</p>`)}
    ${step === 2 && html`${top.map((x, i) => html`<input style="margin-top:8px" placeholder=${`Priority ${i + 1}`} aria-label=${`Priority ${i + 1}`} value=${x} onInput=${e => setTop(top.map((y, j) => j === i ? e.target.value : y))}/>`)}<label class="row" style="margin-top:12px"><input type="checkbox" style="width:auto" checked=${hold} onChange=${e => setHold(e.target.checked)}/>Hold time for each on my calendar</label>`}
    <div class="row" style="margin-top:18px"><button onClick=${() => step ? setStep(step - 1) : close()}>${step ? tr('Back') : tr('Cancel')}</button><span class="grow"/><button class="primary" onClick=${next}>${step < 2 ? tr('Continue') : tr('Save review')}</button></div></div></div>`
}
function LifeModal({ close }) {
  const [s, setS] = useState(() => Object.fromEntries(C.LIFE.map(a => [a, C.latest(data.lifeChecks)?.scores[a] ?? 5]))), before = C.latest((data.lifeChecks || []).filter(c => c.id < C.dayKey()))?.scores
  const pt = (i, v) => { const a = i / C.LIFE.length * 2 * Math.PI - Math.PI / 2; return `${(110 + Math.cos(a) * 80 * v).toFixed(1)},${(105 + Math.sin(a) * 80 * v).toFixed(1)}` }, shape = f => C.LIFE.map((a, i) => pt(i, f(a))).join(' ')
  return html`<div class="modal" onClick=${e => e.target === e.currentTarget && close()}><div role="dialog" aria-label="Life check"><h1 style="font-size:24px">Life check</h1><p class="sub small">How satisfied are you with each area, from 0 to 10? The lowest ones are worth a little attention next.</p>
    <svg viewBox="0 0 220 210" style="display:block;width:min(320px,100%);margin:0 auto" aria-hidden="true">${[.25, .5, .75, 1].map(v => html`<polygon points=${shape(() => v)} fill="none" stroke="var(--line)"/>`)}${before && html`<polygon points=${shape(a => (before[a] || 0) / 10)} fill="none" stroke="var(--mute)" stroke-dasharray="4 3"/>`}
      <polygon points=${shape(a => s[a] / 10)} fill="color-mix(in srgb, var(--brand) 25%, transparent)" stroke="var(--brand)" stroke-width="2"/>${C.LIFE.map((a, i) => { const [x, y] = pt(i, 1.16).split(','); return html`<text x=${x} y=${+y + 3} font-size="8.5" text-anchor="middle" fill="currentColor">${a}</text>` })}</svg>
    ${C.LIFE.map(a => html`<label class="row" style="padding:3px 0"><span style="width:76px">${a}</span><input type="range" min="0" max="10" class="grow" style="padding:0;accent-color:var(--brand)" value=${s[a]} onInput=${e => setS({ ...s, [a]: +e.target.value })}/><b style="width:22px;text-align:right">${s[a]}</b></label>`)}
    <p class="sub small">${C.lowest(s).length ? `Needs attention: ${C.lowest(s).join(', ')}` : ''}</p>
    <div class="row" style="margin-top:12px"><button onClick=${close}>Cancel</button><span class="grow"/><button class="primary" onClick=${() => { save(d => C.saveLife(d, s)); toast('Life check saved'); close() }}>Save</button></div></div></div>`
}
function PlanModal({ close }) {
  const [st, setSt] = useState({ busy: true })
  useEffect(() => {
    const p = `It's ${clock(new Date())}. Plan my day for today only, from now until evening; nothing before now. Anything due today or tomorrow comes first. Reply with JSON only: {"summary":"one sentence","changes":[{"action":"add|move|remove","title":"...","goal":"exact goal title or null","blockId":"block id for move or remove","day":"${C.dayKey()}","start":"HH:mm","minutes":60,"reason":"short"}]}. Put core goals first and in my best hours. Never overlap existing blocks. 3 to 5 blocks is plenty. Use open tasks as block titles where they fit.`
    ai([{ role: 'system', content: system(data) }, { role: 'user', content: p }]).then(r => setSt({ plan: json(r) || { summary: r, changes: [] } })).catch(e => setSt({ error: e.message }))
  }, [])
  return html`<div class="modal" onClick=${e => e.target === e.currentTarget && close()}><div><h1 style="font-size:24px">Plan with Coach</h1>
    ${st.busy && html`<p class="sub">Your coach is planning the rest of today…</p>`}${st.error && html`<p class="sub">${st.error}</p>`}
    ${st.plan && html`<p>${st.plan.summary}</p>${st.plan.changes.map(c => html`<div class="row" style="padding:8px 0;border-bottom:1px solid var(--line)"><b style="width:64px">${c.start || ''}</b><div class="grow">${c.action === 'add' ? '' : c.action + ': '}${c.title}<div class="small mute">${c.reason || ''}</div></div><span class="small mute">${c.minutes ? c.minutes + 'm' : ''}</span></div>`)}`}
    <div class="row" style="margin-top:18px"><span class="grow"/><button onClick=${close}>Cancel</button>${st.plan?.changes.length > 0 && html`<button class="primary" onClick=${() => { save(d => perform(d, st.plan)); toast('Plan applied'); close() }}>Apply</button>`}</div></div></div>`
}

// ---- Week ----
function Week() {
  const [start, setStart] = useState(() => { const d = new Date(); d.setDate(d.getDate() - ((d.getDay() + 6) % 7)); return d })
  const days = [...Array(7)].map((_, i) => addDays(start, i))
  return html`<div class="page" style="max-width:1400px"><div class="row" style="margin-bottom:18px"><h1 class="grow">Week of ${start.toLocaleDateString(lang(), { month: 'long', day: 'numeric' })}</h1>
    <button class="ghost" onClick=${() => setStart(addDays(start, -7))}>‹</button><button onClick=${() => setStart(addDays(new Date(), -((new Date().getDay() + 6) % 7)))}>This week</button><button class="ghost" onClick=${() => setStart(addDays(start, 7))}>›</button></div>
    <div class="week">${days.map(d => html`<div class=${'col' + (sameDay(d, new Date()) ? ' today' : '')}><div style="font-weight:700;margin-bottom:10px">${d.toLocaleDateString(lang(), { weekday: 'short', day: 'numeric' })}</div>
      ${data.blocks.filter(b => sameDay(b.start, d)).sort((a, b) => a.start < b.start ? -1 : 1).map(b => html`<div class="blk" style=${`--c:${tint(b.goalID, b.taskID)}`}><b>${b.title}</b>${clock(b.start)}</div>`)}
      ${data.tasks.filter(t => !t.done && t.due && sameDay(t.due, d)).map(t => html`<div class="small" style="padding:4px 0">○ ${t.title}</div>`)}</div>`)}</div></div>`
}

// ---- Projects: Priority · Active · Done, compact rows ----
const EMOJI = '📚 📐 🧪 🔬 🧬 💻 🖥️ 🤖 🧠 📊 📈 💹 💰 🏦 📝 ✍️ 📖 🔤 🗣️ 🌍 🎨 🎬 🎥 📷 🎵 🎸 🎹 ♟️ ⚽ 🏀 🏏 🎾 🏓 🛹 🏃 🧘 💪 🍳 🌱 🛠️ 🔧 ⚙️ 🚀 ✈️ 🏠 🛒 📦 🏷️ 💼 📣 💡 🔥 ⭐ 🎯 🏆 ❤️ 🙏 🕉️ 🧩 🎮 📱 🌐 🔒 📅 ✅'.split(' ')
function Projects() {
  const [arch, setArch] = useState(false), [nw, setNw] = useState(''), [open, setOpen] = useState(null), [style, setStyle] = useState(null)
  const add = isClass => save(d => d.areas.push({ id: C.uuid(), name: tr(isClass ? 'New class' : 'New project'), isClass, color: d.areas.length % 8 }))
  const rename = (a, v) => v.trim() && v.trim() !== a.name && save(d => { const x = d.areas.find(y => y.id === a.id); x.name = v.trim(); C.relabel(d, x) })
  const kind = (a, c) => save(d => { const x = d.areas.find(y => y.id === a.id); x.isClass = c; C.relabel(d, x) })
  const del = a => confirm(`Delete ${a.name}? Its tasks stay, unsorted.`) && save(d => { d.areas = d.areas.filter(x => x.id !== a.id); for (const t of d.tasks) if (t.areaID === a.id) { delete t.areaID; delete t.sub; C.updateTask(d, t, { areaID: null }) } })
  const set = (a, k) => editArea(a.id, x => { for (const f of ['priority', 'done', 'archived']) delete x[f]; if (k) x[k] = true })
  const S = [['Priority', a => a.priority && !a.done && !a.archived], ['Active', a => !a.priority && !a.done && !a.archived], ['Done', a => a.done && !a.archived], ...(arch ? [['Archived', a => a.archived]] : [])]
  const row = a => { const c = areaTint(a), ts = data.tasks.filter(t => t.areaID === a.id), n = ts.filter(t => !t.done).length
    return html`<div class="prow" style=${`--c:${c}`} key=${a.id}><div class="row">
      <button class="gicon" title="Icon and color" onClick=${() => setStyle(a.id)}>${aicon(a)}</button>
      <input class="plain grow" style="font-weight:600" value=${a.name} onChange=${e => rename(a, e.target.value)} onKeyDown=${e => e.key === 'Enter' && e.target.blur()}/>
      <span class="small mute nowrap">${n} open</span>
      <div class="seg small"><button class=${a.isClass ? 'on' : ''} onClick=${() => kind(a, true)}>Class</button><button class=${a.isClass ? '' : 'on'} onClick=${() => kind(a, false)}>Project</button></div>
      <select class="small" style="width:170px" value=${a.goal || ''} onChange=${e => editArea(a.id, x => e.target.value ? x.goal = e.target.value : delete x.goal)}><option value="">No goal</option>${C.goals(data).map(g => html`<option value=${g.id}>${g.title}</option>`)}</select>
      <button class="ghost" title="Sub-projects" aria-expanded=${open === a.id} onClick=${() => setOpen(open === a.id ? null : a.id)}>${open === a.id ? '▾' : '▸'} ${(a.subs || []).length || ''}</button>
      <select class="ghost menu" aria-label="More" value="" onChange=${e => { const v = e.target.value; e.target.value = ''; v === 'del' ? del(a) : set(a, v === 'active' ? null : v) }}>
        <option value="">⋯</option>${!a.priority && html`<option value="priority">Mark priority</option>`}${(a.priority || a.done || a.archived) && html`<option value="active">Make active</option>`}
        ${!a.done && html`<option value="done">Mark done</option>`}${!a.archived && html`<option value="archived">Archive</option>`}<option value="del">Delete…</option></select></div>
      ${open === a.id && html`<div class="row wrap" style="gap:8px;padding:10px 0 4px 46px">${(a.subs || []).map(s => html`<span class="chip">${s} <span style="opacity:.6">${ts.filter(t => t.sub === s && !t.done).length}</span><button aria-label="Remove" onClick=${() => save(d => { const x = d.areas.find(y => y.id === a.id); x.subs = x.subs.filter(y => y !== s); for (const t of d.tasks) if (t.areaID === a.id && t.sub === s) C.updateTask(d, t, { sub: null }) })}>✕</button></span>`)}
        <form onSubmit=${e => { e.preventDefault(); const s = nw.trim(); if (s && !(a.subs || []).includes(s)) editArea(a.id, x => x.subs = [...(x.subs || []), s]); setNw('') }}><input class="plain small" style="width:160px" placeholder="+ Add sub-project" value=${nw} onInput=${e => setNw(e.target.value)}/></form></div>`}</div>` }
  const sa = style && data.areas.find(a => a.id === style)
  return html`<div class="page"><div class="row wrap" style="margin-bottom:22px"><div class="grow"><h1>Classes and projects</h1><p class="sub">Group tasks, give each an icon and color, and link it to a goal.</p></div>
      <label class="row small mute" style="gap:6px"><input type="checkbox" class="switch" checked=${arch} onChange=${() => setArch(!arch)}/>Archived</label>
      <button onClick=${() => add(true)}>New class</button><button class="primary" onClick=${() => add(false)}>New project</button></div>
    ${S.map(([l, f]) => { const xs = data.areas.filter(f); return xs.length > 0 && html`<h2>${tr(l)}</h2><div class="card list">${xs.map(row)}</div>` })}
    ${!data.areas.length && html`<div class="card mute">No classes or projects yet.</div>`}
    ${sa && html`<div class="modal" onClick=${e => e.target === e.currentTarget && setStyle(null)}><div><div class="row"><h1 class="grow" style="font-size:22px">${sa.name}</h1><button onClick=${() => setStyle(null)}>Done</button></div>
      <h2>Color</h2><div class="row wrap" style="gap:8px">${PAL.map((p, i) => html`<button class=${'sw' + (!sa.hex && (sa.color ?? parseInt(sa.id.slice(0, 2), 16)) % 8 === i ? ' on' : '')} style=${`--c:${p}`} title=${PALN[i]} onClick=${() => editArea(sa.id, x => { x.color = i; delete x.hex })}/>`)}
        <input type="color" value=${areaTint(sa)} onInput=${e => editArea(sa.id, x => x.hex = e.target.value.toUpperCase())} style="width:44px;height:30px;padding:2px"/>
        <input style="width:110px" value=${sa.hex || ''} placeholder="#3FAE86" onChange=${e => /^#?[0-9a-f]{6}$/i.test(e.target.value.trim()) && editArea(sa.id, x => x.hex = ('#' + e.target.value.trim().replace('#', '')).toUpperCase())}/></div>
      <h2>Icon</h2><div class="emoji"><button onClick=${() => editArea(sa.id, x => delete x.icon)}>None</button>${EMOJI.map(e => html`<button class=${sa.icon === e ? 'on' : ''} onClick=${() => editArea(sa.id, x => x.icon = e)}>${e}</button>`)}</div>
      <input style="margin-top:12px" placeholder="Or type any emoji" maxlength="4" onChange=${e => e.target.value.trim() && editArea(sa.id, x => x.icon = e.target.value.trim())}/></div></div>`}</div>`
}

// ---- Month ----
function Month() {
  const [m, setM] = useState(() => { const d = new Date(); d.setDate(1); return d })
  const first = addDays(m, -((m.getDay() + 6) % 7)), days = [...Array(42)].map((_, i) => addDays(first, i))
  return html`<div class="page" style="max-width:1400px"><div class="row wrap" style="margin-bottom:18px"><h1 class="grow">${m.toLocaleDateString(lang(), { month: 'long', year: 'numeric' })}</h1>
    <button class="ghost" aria-label="Previous month" onClick=${() => setM(new Date(m.getFullYear(), m.getMonth() - 1, 1))}>‹</button><button onClick=${() => { const d = new Date(); d.setDate(1); setM(d) }}>This month</button><button class="ghost" aria-label="Next month" onClick=${() => setM(new Date(m.getFullYear(), m.getMonth() + 1, 1))}>›</button></div>
    <div class="month">${[5, 6, 7, 8, 9, 10, 11].map(n => new Date(2026, 0, n).toLocaleDateString(lang(), { weekday: 'short' })).map(d => html`<div class="small mute" style="padding:0 8px">${d}</div>`)}
      ${days.map(d => { const bs = data.blocks.filter(b => sameDay(b.start, d)).sort((a, b) => a.start < b.start ? -1 : 1), ts = data.tasks.filter(t => !t.done && t.due && sameDay(t.due, d)), all = [...bs, ...ts]
        return html`<button class=${'mday' + (d.getMonth() !== m.getMonth() ? ' out' : '') + (sameDay(d, new Date()) ? ' today' : '')} onClick=${() => go(d)}><span class="mnum">${d.getDate()}</span>
          ${all.slice(0, 3).map(x => html`<div class="mitem" style=${`--c:${x.start ? tint(x.goalID, x.taskID) : tint(x.goalID, x.id)}`}>${x.start ? '' : '○ '}${x.title}</div>`)}${all.length > 3 && html`<div class="small mute">+${all.length - 3} more</div>`}</button>` })}</div></div>`
}

// ---- Goals ----
function Goals() {
  const wk = addDays(new Date(), -7), up = (g, k, v) => save(d => { d.goals.find(x => x.id === g.id)[k] = v })
  return html`<div class="page"><h1>Goals</h1><p class="sub">${data.seasonName || ''}${data.seasonWeeks ? ` · ${data.seasonWeeks} weeks` : ''}</p><div style="height:22px"/>
    ${C.goals(data).map(g => { const h = C.focused(data, g.id, wk) / 3600, c = goalTint(g)
      return html`<div class="card accent" style=${`--c:${c}`}><div class="row"><b class="grow" style="font-size:18px">${g.title}</b>
        <select style="width:150px" value=${g.status} onChange=${e => up(g, 'status', e.target.value)}>${[['none', 'Not reviewed'], ['onTrack', 'On track'], ['adjust', 'Adjust'], ['offTrack', 'Off track']].map(([v, l]) => html`<option value=${v}>${tr(l)}</option>`)}</select></div>
        ${g.why && html`<p class="sub" style="margin-top:8px">${g.why}</p>`}<div class="bar"><i style=${`width:${Math.min(100, h / (g.weeklyHours || 1) * 100)}%`}/></div>
        <p class="small mute">${h.toFixed(1)} of ${g.weeklyHours || 0} h this week · ${data.tasks.filter(t => t.goalID === g.id && !t.done).length} open tasks${g.metric ? ' · Done when: ' + g.metric : ''}</p>
        <textarea style="min-height:60px;margin-top:10px" placeholder="Next actions" onChange=${e => up(g, 'notes', e.target.value)}>${g.notes || ''}</textarea></div>` })}</div>`
}

// ---- Focus ----
function Focus() {
  const [f, setF] = useState(ls('focus')), [, t] = useState(0), set = v => { ls('focus', v); setF(v) }
  useEffect(() => { const i = setInterval(() => t(n => n + 1), 1000); return () => clearInterval(i) }, [])
  const [goal, setGoal] = useState(''), [title, setTitle] = useState(''), [min, setMin] = useState(data.prefs.workMinutes || 25), [busy, setBusy] = useState(false)
  const c = f ? tint(f.goalID) : goal ? tint(goal) : 'var(--brand)'
  const suggest = async () => { setBusy(true); try { const r = json(await ai([{ role: 'system', content: system(data) }, { role: 'user', content: `It's ${clock(new Date())}. What one thing should I focus on right now? Weigh deadlines, my current block, and my core goals. Reply with JSON only: {"title":"verb first, under 8 words","goal":"exact goal title or null"}` }])); if (r) { setTitle(r.title); setGoal(C.goals(data).find(g => g.title === r.goal)?.id || goal) } } catch (e) { toast(e.message) } setBusy(false) }
  const ring = (frac, label) => html`<div class="ring"><svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="46" fill="none" stroke=${`color-mix(in srgb, ${c} 16%, transparent)`} stroke-width="4"/>
    <circle cx="50" cy="50" r="46" fill="none" stroke=${c} stroke-width="4" stroke-linecap="round" stroke-dasharray="289" stroke-dashoffset=${289 * (1 - frac)} style="transition:stroke-dashoffset 1s linear"/></svg><div class="timer">${label}</div></div>`
  if (!f) return html`<div class="page" style="max-width:640px"><div class="card" style="text-align:center;padding:36px">
    <div class="row"><input placeholder="What are you focusing on?" value=${title} onInput=${e => setTitle(e.target.value)}/><button disabled=${busy} onClick=${suggest}>${busy ? tr('Thinking…') : tr('Suggest')}</button></div>
    <div class="row" style="margin-top:10px"><select value=${goal} onChange=${e => setGoal(e.target.value)}><option value="">No goal</option>${C.goals(data).map(g => html`<option value=${g.id}>${g.title}</option>`)}</select>
      <select style="width:140px" value=${min} onChange=${e => setMin(+e.target.value)}>${[5, 15, 25, 45, 60, 90].map(m => html`<option value=${m}>${m} minutes</option>`)}</select></div>
    ${ring(0, `${String(min).padStart(2, '0')}:00`)}
    <button class="primary" style="padding:12px 32px;font-size:16px" onClick=${() => { globalThis.Notification?.permission === 'default' && Notification.requestPermission(); set({ start: Date.now(), minutes: min, warm: min === 5, goalID: goal, title: title || C.goalTitle(data, goal) || 'Focus', paused: 0, pausedAt: null, distractions: 0 }) }}>Start focus</button></div></div>`
  const now = f.pausedAt || Date.now(), el = (now - f.start) / 1000 - f.paused, left = Math.max(0, f.minutes * 60 - el)
  const stop = () => { if (el > 60) save(d => d.sessions.push({ id: C.uuid(), title: f.title, ...(f.goalID && { goalID: f.goalID }), start: C.iso(f.start), seconds: Math.round(f.warm ? el : Math.min(el, f.minutes * 60)), pausedSeconds: Math.round(f.paused), distractions: f.distractions })); set(null) }
  return html`<div class="page" style="max-width:640px"><div class="card" style="text-align:center;padding:36px"><h1>${f.title}</h1>
    ${ring(1 - left / (f.minutes * 60), (s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`)(f.warm && !left ? el : left))}
    ${f.warm && html`<p class="sub small">${left ? tr('Just five minutes. That\'s all.') : tr('You\'ve started. Keep going, or stop here.')}</p>`}
    <div class="row" style="justify-content:center">${f.pausedAt ? html`<button onClick=${() => set({ ...f, paused: f.paused + (Date.now() - f.pausedAt) / 1000, pausedAt: null })}>Resume</button>` : html`<button onClick=${() => set({ ...f, pausedAt: Date.now() })}>Pause</button>`}
    <button onClick=${() => set({ ...f, distractions: f.distractions + 1 })}>Distracted · ${f.distractions}</button><button class="primary" onClick=${stop}>${tr(left ? 'End session' : 'Save session')}</button></div></div></div>`
}

// ---- Coach: chat on Claude, with memory ----
const COLORS = { ink: 'var(--ink)', sub: 'var(--mute)', track: 'var(--line)', accent: 'var(--brand)' }
const bold = t => t.split(/\*\*(.+?)\*\*/).map((x, i) => i % 2 ? html`<b>${x}</b>` : x.replace(/`([^`]+)`/g, '$1'))
/** A coach reply: headings, lists and visuals. */
const Reply = ({ text }) => parts(text).map(b => b.k === 'v' ? html`<div class="visual" dangerouslySetInnerHTML=${{ __html: svg(b.v, COLORS, 460) }}/>` : b.k === 'h' ? html`<h3>${bold(b.text)}</h3>`
  : html`<p class=${b.k}>${b.k === 'li' ? html`<i>•</i>` : b.k === 'ol' ? html`<i>${b.n}.</i>` : ''}<span>${bold(b.text)}</span></p>`)
const tongue = () => lang() && lang() !== 'en' ? `\nWrite it in ${LANGS.find(l => l[0] === lang())?.[1]}.` : ''
let briefing = false
/** The morning brief: written once a day, the first time Today is opened before noon, and shared by every device. */
function Brief() {
  const k = C.dayKey(), b = data.brief?.id === k ? data.brief : null, off = data.prefs.morningBrief === false, h = new Date().getHours()
  useEffect(() => {
    if (b || off || briefing || h < 4 || h >= 12 || ls('brief') === k || !data.goals.length && !data.tasks.length) return
    briefing = true; ls('brief', k); rerender()
    ai([{ role: 'system', content: system(data) }, { role: 'user', content: BRIEF + tongue() }]).then(text => text && save(d => { d.brief = { id: k, text } })).catch(() => {}).finally(() => { briefing = false; rerender() })
  }, [k])
  if (off || b?.hidden || !b && !briefing) return null
  const chat = () => { save(d => { d.chat ||= []; if (!d.chat.some(m => m.text === b.text)) d.chat.push({ id: C.uuid(), role: 'assistant', text: b.text }) }); location.hash = 'Coach' }
  return html`<div class="card one brief"><span class="small mute">Morning brief</span>${b ? html`<${Reply} text=${b.text}/><div class="row"><button onClick=${chat}>Reply</button><button class="ghost" onClick=${() => save(d => { d.brief.hidden = true })}>Hide</button></div>` : html`<p class="mute">Your coach is writing it…</p>`}</div>`
}
const STARTERS = ['What am I doing wrong?', 'Show my week in charts', 'Plan my day', 'What should I drop?']
function Coach() {
  const [v, setV] = useState(''), [busy, setBusy] = useState(false), [mem, setMem] = useState(false), end = useRef()
  useEffect(() => end.current?.scrollIntoView({ block: 'end' }))
  const send = async said => {
    const text = (said || v).trim(); if (!text || busy) return; setV(''); setBusy(true)
    const reply = { id: C.uuid(), role: 'assistant', text: '' }
    data.chat ||= []; data.chat.push({ id: C.uuid(), role: 'user', text }, reply); rerender()
    try {
      const msgs = [{ role: 'system', content: system(data) + '\n\n' + guide(data) }, ...data.chat.slice(-21, -1).map(m => ({ role: m.role, content: split(m.text)[0] || m.text }))]
      await talk(data, msgs, l => { reply.text = ''; return ai(l, tok => { reply.text += tok; rerender() }, data.chat[0]?.id) }, HERE)
      learn(reply.text)
    } catch (e) { reply.text = e.message }
    save(() => {}); setBusy(false)
  }
  const apply = m => { try { save(d => { run(d, 'apply_coach', { id: m.id, ...HERE }) }) } catch (e) { toast(e.message) } }
  return html`<div class="page" style="max-width:760px"><div class="row"><h1 class="grow">Coach</h1><button onClick=${() => setMem(true)}>Memory · ${data.memory?.length || 0}</button>
    <button class="ghost" onClick=${() => confirm('Start a new chat?') && save(d => { d.chat = [] })}>New chat</button></div>
    <p class="sub">${mine() ? fill('Runs on {0} with your key. It knows your goals, tasks, calendar, focus history and what it has learned about you.', PROVIDERS[mine().id][0]) : tr('Runs on Claude. It knows your goals, tasks, calendar, focus history and what it has learned about you.')}</p>
    <div class="chat">${(data.chat || []).map(m => { const [shown, x] = split(m.text)
      return html`<div class=${'msg ' + m.role}>${m.role === 'user' ? shown : parts(m.text).length ? html`<${Reply} text=${m.text}/>` : busy ? '…' : ''}${lines(x).length > 0 && html`<div class="actions">${lines(x, data).map(l => html`<div>${l}</div>`)}${m.failed && html`<div class="small mute">Couldn't do: ${m.failed}</div>`}
        <button class="primary" style="margin-top:8px" disabled=${m.applied} onClick=${() => apply(m)}>${m.applied ? tr('Applied') : tr('Apply')}</button></div>`}</div>` })}<div ref=${end}/></div>
    ${!data.chat?.length && html`<div class="row starters">${STARTERS.map(s => html`<button onClick=${() => send(tr(s))}>${tr(s)}</button>`)}</div>`}
    <form class="row" onSubmit=${e => { e.preventDefault(); send() }}><input placeholder="Ask your coach, or tell it what to plan" value=${v} onInput=${e => setV(e.target.value)}/><button class="primary" disabled=${busy}>${busy ? '…' : tr('Send')}</button></form>
    ${mem && html`<div class="modal" onClick=${e => e.target === e.currentTarget && setMem(false)}><div><h1 style="font-size:22px">What the coach remembers</h1><p class="sub small">It learns these from your chats and reflections and uses them in every plan and reply.</p>
      ${(data.memory || []).slice().reverse().map(f => html`<div class="row" style="padding:8px 0;border-bottom:1px solid var(--line)"><span class="grow">${f}</span><button class="ghost" title="Forget" onClick=${() => save(d => { d.memory = d.memory.filter(x => x !== f) })}>✕</button></div>`)}
      ${!data.memory?.length && html`<p class="sub">Nothing yet.</p>`}<div class="row" style="margin-top:16px"><span class="grow"/><button class="primary" onClick=${() => setMem(false)}>Done</button></div></div></div>`}</div>`
}

// ---- Journal, Insights, Settings ----
function Journal() {
  const [k, setK] = useState(C.dayKey()), e = data.journal.find(j => j.id === k)
  return html`<div class="page"><div class="row"><h1 class="grow">Journal</h1><input type="date" style="width:auto" value=${k} onChange=${x => setK(x.target.value || C.dayKey())}/></div>
    ${e?.prompt && html`<p class="sub">${e.prompt}</p>`}<div class="card" style="margin-top:18px"><textarea key=${k} style="min-height:220px;background:none" placeholder="How did today go? What drained you, what worked?" onChange=${x => save(d => C.writeJournal(d, k, x.target.value, true))}>${e?.text || ''}</textarea></div>
    <h2>Recent</h2>${data.journal.filter(j => j.text).sort((a, b) => a.id < b.id ? 1 : -1).slice(0, 10).map(j => html`<div class="card" style="cursor:pointer" onClick=${() => setK(j.id)}><b>${dayName(C.parseDay(j.id))}</b><p class="sub small" style="margin-top:4px">${j.text.slice(0, 200)}</p></div>`)}</div>`
}
function Insights() {
  const [span, setSpan] = useState(7), since = addDays(new Date(), -span), k = C.dayKey()
  const ss = data.sessions.filter(s => new Date(s.start) >= since), dn = data.tasks.filter(t => t.done && t.doneAt && new Date(t.doneAt) >= since)
  const days = [...Array(Math.min(span, 31))].map((_, i) => addDays(new Date(), i - Math.min(span, 31) + 1)), fx = d => ss.filter(s => sameDay(s.start, d)).reduce((a, s) => a + s.seconds, 0)
  const mx = Math.max(1, ...days.map(fx)), sec = id => ss.filter(s => data.tasks.find(t => t.id === s.taskID)?.areaID === id).reduce((a, s) => a + s.seconds, 0)
  return html`<div class="page"><div class="row wrap"><div class="grow"><h1>Stats</h1><p class="sub">Focus, tasks, classes and goals.</p></div>
    <div class="seg">${[[7, 'Week'], [30, 'Month'], [90, 'Season']].map(([n, l]) => html`<button class=${span === n ? 'on' : ''} onClick=${() => setSpan(n)}>${tr(l)}</button>`)}</div><button onClick=${() => { const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(new Blob([C.timesheet(data, since)], { type: 'text/csv' })), download: `bearing-timesheet-${k}.csv` }); a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 1000) }}>Export timesheet</button></div>
    <div class="stats" style="margin-top:22px">${[['Focused', dur(ss.reduce((a, s) => a + s.seconds, 0))], ['Tasks done', dn.length], ['Overdue', data.tasks.filter(t => !t.done && t.due && C.dayKey(t.due) < k).length], ['Focus days', new Set(ss.map(s => C.dayKey(s.start))).size]].map(([l, v]) => html`<div class="card stat"><div class="small mute">${tr(l)}</div><div class="v">${v}</div></div>`)}</div>
    <h2>Each day</h2><div class="card"><div class="chart">${days.map(d => html`<div title=${`${dayName(d)}: ${dur(fx(d))}, ${dn.filter(t => sameDay(t.doneAt, d)).length} tasks`}><i style=${`height:${fx(d) / mx * 100}%`}/>${span <= 7 && html`<span class="small mute">${d.toLocaleDateString(lang(), { weekday: 'narrow' })}</span>`}</div>`)}</div></div>
    <h2>Classes and projects</h2><div class="card list">${areas().map(a => { const ts = data.tasks.filter(t => t.areaID === a.id)
      return html`<div class="prow row" style=${`--c:${areaTint(a)}`}><span class="gicon">${aicon(a)}</span><span class="grow">${a.name}</span><span class="small mute">${dn.filter(t => t.areaID === a.id).length} done · ${ts.filter(t => !t.done).length} open · ${dur(sec(a.id))}</span></div>` })}</div>
    <h2>Goals</h2><div class="card">${C.goals(data).map(g => { const h = C.focused(data, g.id, since) / 3600, tgt = (g.weeklyHours || 0) * span / 7; return html`<div style=${`--c:${goalTint(g)};padding:6px 0`}><div class="row"><span class="grow">${g.title}</span><span class="small mute">${h.toFixed(1)} / ${tgt.toFixed(0)} h</span></div><div class="bar" style="margin:8px 0"><i style=${`width:${Math.min(100, h / (tgt || 1) * 100)}%`}/></div></div>` })}</div></div>`
}
// A theme is three colors for light and three for dark; everything else is mixed from them.
const STOCK = { light: { bg: '#F3F6F4', card: '#FFFFFF', ink: '#18181B' }, dark: { bg: '#0C0F0E', card: '#18181D', ink: '#F4F4F5' } }
const lum = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255).map(c => c <= .03928 ? c / 12.92 : ((c + .055) / 1.055) ** 2.4).reduce((a, c, i) => a + c * [.2126, .7152, .0722][i], 0)
const contrast = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((a, b) => b - a); return (x + .05) / (y + .05) }
function ThemeEditor() {
  const [side, setSide] = useState(isDark() ? 'dark' : 'light'), th = data.prefs.theme, now = th?.[side] || STOCK[side], theme = (t, accent) => save(d => { d.prefs.theme = t; if (accent !== undefined) d.prefs.accent = accent })
  const put = (k, v) => /^#[0-9a-f]{6}$/i.test(v) && theme({ ...STOCK, ...th, name: 'Custom', [side]: { ...now, [k]: v.toUpperCase() } })
  const weak = Math.min(contrast(now.ink, now.bg), contrast(now.ink, now.card)) < 4.5
  return html`<div class="field"><span>Color theme</span><span class="row wrap" style="gap:8px;justify-content:flex-end">${[null, ...THEMES].map(t => { const c = (t || STOCK)[side]; return html`<button class="themechip" aria-pressed=${(th?.name || '') === (t?.name || '')} style=${`background:${c.card};color:${c.ink};border-color:${c.bg}`} onClick=${() => theme(t && { name: t.name, light: t.light, dark: t.dark }, t?.accent ?? null)}><i style=${`background:${t?.accent || '#2E9E74'}`}/>${tr(t?.name || 'Bearing')}</button>` })}</span></div>
    <div class="field"><span>Make your own<div class="small mute">${weak ? tr('This text is hard to read on these colors') : tr('Colors for light and dark are kept apart')}</div></span><span class="row wrap" style="gap:12px;justify-content:flex-end"><select aria-label="Colors for" value=${side} onChange=${e => setSide(e.target.value)}><option value="light">${tr('Light')}</option><option value="dark">${tr('Dark')}</option></select>
      ${[['bg', 'Page'], ['card', 'Card'], ['ink', 'Text']].map(([k, l]) => html`<label class="small row" style="gap:6px">${tr(l)}<input type="color" value=${now[k]} onChange=${e => put(k, e.target.value)}/></label>`)}
      <label class="small row" style="gap:6px">${tr('Accent')}<input type="color" value=${data.prefs.accent || '#2E9E74'} onChange=${e => save(d => { d.prefs.accent = e.target.value.toUpperCase() })}/></label></span></div>`
}
/** Who answers as the coach: Bearing AI, or a service with the person's own key. */
function Brain({ children }) {
  const [a, setA] = useState(ls('ai') || {}), [list, setList] = useState([]), [err, setErr] = useState(''), id = PROVIDERS[a.on] ? a.on : '', o = a[id] || {}
  const put = x => { const n = { ...a, ...x }; ls('ai', n); setA(n) }
  useEffect(() => {
    setList([]); setErr(''); if (!id || !o.key) return
    let on = true; const me = { id, key: o.key }
    call(me).then(async r => { const j = await r.json().catch(() => ({})); if (!r.ok) throw new Error(refusal(j, me, r.status)); on && setList((j.data || []).map(m => m.id).sort()) }).catch(e => on && setErr(e.message))
    return () => { on = false }
  }, [id, o.key])
  return html`<div class="field"><span>Provider</span><select value=${id} onChange=${e => put({ on: e.target.value })}><option value="">${tr('Bearing AI (Claude, no key needed)')}</option>${Object.entries(PROVIDERS).map(([k, [n]]) => html`<option value=${k}>${n}</option>`)}</select></div>
    ${!id ? children : html`<div class="field"><span>API key</span><input type="password" autocomplete="off" aria-label="API key" value=${o.key || ''} onChange=${e => put({ [id]: { ...o, key: e.target.value.trim() } })}/></div>
      <div class="field"><span>Model</span><select value=${o.model || ''} disabled=${!o.key} onChange=${e => put({ [id]: { ...o, model: e.target.value } })}><option value="">${tr('Choose…')}</option>${[...new Set([...(o.model ? [o.model] : []), ...list])].map(m => html`<option value=${m}>${m}</option>`)}</select></div>
      ${err && html`<p class="small" role="alert">${err}</p>`}
      <p class="small mute">${fill('Your key stays on this device and is sent only to {0}, which bills you for what you use. A Claude or ChatGPT subscription doesn\'t include one.', PROVIDERS[id][0])}</p>`}`
}
function Settings() {
  const p = data.prefs, set = (k, v) => save(d => { d.prefs[k] = v }), [n, setN] = useState(ls('notify') !== false && globalThis.Notification?.permission === 'granted')
  const token = p.agentKey && `bk_${btoa(user.email).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')}_${p.agentKey}`, url = 'https://bearing-planner.vercel.app/api/mcp'
  const key = () => [...crypto.getRandomValues(new Uint8Array(32))].map(b => b.toString(16).padStart(2, '0')).join('')
  const copy = t => navigator.clipboard.writeText(t).then(() => toast('Copied'))
  const num = (k, l, def, min, max, step = 1) => html`<div class="field"><span>${tr(l)}</span><input type="number" min=${min} max=${max} step=${step} value=${p[k] ?? def} onChange=${e => set(k, +e.target.value)}/></div>`
  return html`<div class="page"><h1>Settings</h1><p class="sub">Voice capture, local models and Calendar sync run in the Mac and iPhone apps.</p>
    <h2>Coach</h2><div class="card"><${Brain}><div class="field"><span>Model</span><select value=${p.models?.bearing || 'anthropic/claude-sonnet-5.5'} onChange=${e => set('models', { ...(p.models || {}), bearing: e.target.value })}>
      ${[['anthropic/claude-sonnet-5.5', 'Sonnet 5.5 (balanced)'], ['anthropic/claude-haiku-5.5', 'Haiku 5.5 (fastest)'], ['anthropic/claude-opus-5.5', 'Opus 5.5 (deepest)']].map(([v, l]) => html`<option value=${v}>${l}</option>`)}</select></div><//>
      <div class="field"><span>Write a morning brief on Today</span><input type="checkbox" checked=${p.morningBrief !== false} onChange=${e => set('morningBrief', e.target.checked)}/></div></div>
    <h2>Notifications</h2><div class="card"><div class="field"><span>Remind me when blocks start and focus ends (while a Bearing tab is open)</span>
      <input type="checkbox" checked=${n} onChange=${async () => { if (n) { ls('notify', false); setN(false) } else { const r = await Notification.requestPermission(); ls('notify', r === 'granted'); setN(r === 'granted'); r !== 'granted' && toast('Allow notifications for this site in your browser') } }}/></div></div>
    <h2>Planning</h2><div class="card">${num('blockMinutes', 'Time block length (minutes)', 60, 15, 240, 15)}${num('dayStart', 'Day starts at (hour)', 9, 0, 23)}${num('dayEnd', 'Day ends at (hour)', 19, 1, 24)}${num('buffer', 'Gap between blocks (minutes)', 0, 0, 60, 5)}
      <div class="field"><span>Most work in a day (minutes)<div class="small mute">Empty uses the whole working day</div></span><input type="number" min="0" max="1440" step="30" value=${p.capacity || ''} onChange=${e => set('capacity', +e.target.value || null)}/></div>
      ${num('breakEvery', 'Break reminder every (minutes of focus, 0 is off)', 0, 0, 180, 5)}
      <div class="field"><span>Move blocks when they clash or I finish early</span><input type="checkbox" checked=${!!p.autoMove} onChange=${e => set('autoMove', e.target.checked)}/></div>
      <div class="field"><span>Tag Todoist tasks with class and project</span><input type="checkbox" checked=${p.labelSync !== false} onChange=${e => set('labelSync', e.target.checked)}/></div></div>
    <h2>Working hours</h2><div class="card"><p class="small mute">Leave a day empty to use the hours above. Set both to 0 for a day off.</p>
      ${[1, 2, 3, 4, 5, 6, 0].map(w => { const h = p.hours?.[w], put = (i, v) => { const n = { ...(p.hours || {}) }, x = [...(h || [p.dayStart ?? 9, p.dayEnd ?? 19])]; if (v === '') delete n[w]; else { x[i] = Math.min(24, Math.max(0, Math.round(+v))); n[w] = x } set('hours', Object.keys(n).length ? n : null) }, name = new Date(2026, 0, 4 + w).toLocaleDateString(lang(), { weekday: 'long' })
        return html`<div class="field"><span>${name}</span><span class="row" style="gap:6px">${[0, 1].map(i => html`<input type="number" min="0" max="24" style="width:76px" aria-label=${`${name} ${i ? 'end' : 'start'} hour`} placeholder=${i ? p.dayEnd ?? 19 : p.dayStart ?? 9} value=${h?.[i] ?? ''} onChange=${e => put(i, e.target.value)}/>`)}</span></div>` })}
      ${areas().map(a => { const put = (i, v) => save(d => { const x = d.areas.find(x => x.id === a.id), h = [...(x.hours || [p.dayStart ?? 9, p.dayEnd ?? 19])]; if (v === '') delete x.hours; else { h[i] = Math.min(24, Math.max(0, Math.round(+v))); x.hours = h } })
        return html`<div class="field"><span>${a.name}</span><span class="row" style="gap:6px">${[0, 1].map(i => html`<input type="number" min="0" max="24" style="width:76px" aria-label=${`${a.name} ${i ? 'end' : 'start'} hour`} placeholder="–" value=${a.hours?.[i] ?? ''} onChange=${e => put(i, e.target.value)}/>`)}</span></div>` })}</div>
    <h2>Distracting sites</h2><div class="card"><p class="small mute">Blocked while you focus, by the Mac app or the Bearing Focus browser extension. One site per line.</p>
      <textarea rows="5" aria-label="Distracting sites" value=${(p.blockSites || []).join('\n')} onChange=${e => set('blockSites', [...new Set(e.target.value.split(/[\s,]+/).map(x => x.toLowerCase().replace(/^https?:\/\//, '').replace(/^www\./, '').replace(/\/.*$/, '')).filter(x => /^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(x)))])}/></div>
    <h2>Appearance</h2><div class="card"><div class="field"><span>Language</span><select value=${p.lang || ''} onChange=${e => set('lang', e.target.value || null)}><option value="">${tr('Match the system')}</option>${LANGS.map(([v, l]) => html`<option value=${v}>${l}</option>`)}</select></div><div class="field"><span>Theme</span><select value=${p.appearance || ''} onChange=${e => set('appearance', e.target.value || null)}>${[['', 'Match the system'], ['light', 'Light'], ['dark', 'Dark']].map(([v, l]) => html`<option value=${v}>${tr(l)}</option>`)}</select></div>
      <div class="field"><span>Accent color</span><span class="row" style="gap:8px">${['', ...PAL].map((c, i) => html`<button class="swatch" aria-pressed=${(p.accent || '') === c} aria-label=${c ? PALN[i - 1] : 'Bearing green'} style=${`background:${c || '#2E9E74'}`} onClick=${() => set('accent', c || null)}/>`)}</span></div>
      <${ThemeEditor}/>
      <div class="field"><span>Second time zone on the calendar</span><select value=${p.zone || ''} onChange=${e => set('zone', e.target.value || null)}><option value="">None</option>${(Intl.supportedValuesOf?.('timeZone') || ['UTC']).map(z => html`<option>${z}</option>`)}</select></div></div>
    <${Connections}/>
    <h2>Agent permissions</h2><div class="card">${C.SCOPES.map(s => html`<div class="field"><span>${tr(s.title)}<div class="small mute">${tr(s.detail)}</div></span>
      <select value=${C.mode(data, s.key)} onChange=${e => set('agentAccess', { ...(p.agentAccess || {}), [s.key]: e.target.value })}>${[['off', 'Off'], ['ask', 'Ask each time'], ['allow', 'Allow']].map(([v, l]) => html`<option value=${v}>${tr(l)}</option>`)}</select></div>`)}</div>
    <h2>Remote MCP server</h2><div class="card">${token ? html`<p class="small mute">Any agent, server or device can connect. "Ask each time" counts as Off here, since nobody is there to ask.</p>
      <p><code>claude mcp add --transport http bearing ${url} --header "Authorization: Bearer ${token}"</code></p>
      <div class="row wrap"><button onClick=${() => copy(`claude mcp add --transport http bearing ${url} --header "Authorization: Bearer ${token}"`)}>Copy command</button>
      <button onClick=${() => copy(token)}>Copy token</button><button onClick=${() => confirm('Disconnect every remote agent?') && set('agentKey', key())}>New token</button><button class="ghost" onClick=${() => set('agentKey', null)}>Turn off</button></div>`
      : html`<button class="primary" onClick=${() => set('agentKey', key())}>Turn on remote access</button>`}</div>
    <h2>Account</h2><div class="card"><div class="field"><span>${user.email}</span><button onClick=${signOut}>Sign out</button></div></div></div>`
}
render(html`<${App}/>`, document.getElementById('root'))
