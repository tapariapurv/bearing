// Settings › Other apps: connects the services in trackers.js, keeps them matched in the background and sends focus time.
// Keys stay in this browser (localStorage), never in the synced document.
import { useState } from './vendor/preact.js'
import { html, t as tr, fill } from './lang.js'
import * as C from '../core.js'
import * as T from './trackers.js'
import { data, save, toast, BASE, ls, auth } from './app.js'

const keys = () => ls('apps') || {}
const keep = (kind, v) => { const k = keys(); v ? k[kind] = v : delete k[kind]; ls('apps', k) }
/** The services' network call: through Bearing's relay, since they don't answer browsers. */
export async function http(req) {
  const r = await fetch(BASE + '/api/relay', { method: 'POST', headers: auth(), body: JSON.stringify(req) }), j = await r.json().catch(() => ({}))
  if (!r.ok) throw Error(j.error || `Bearing's server answered with error ${r.status}.`)
  return j
}
const seen = t => ({ id: t.id, title: t.title, due: t.due ? C.dayKey(t.due) : null, done: !!t.done, links: t.resources || [], origin: t.origin })

/** Puts one round's result into the plan. Safe to run twice, since a save can be replayed on a newer copy. */
export function apply(d, r) {
  for (const c of r.change) {
    const t = d.tasks.find(t => t.id === c.id); if (!t) continue
    const ch = {}; if (c.title) ch.title = c.title; if (c.due !== undefined) ch.due = c.due && C.parseDay(c.due)
    if (Object.keys(ch).length) C.updateTask(d, t, ch)
    if (c.done !== undefined && c.done !== t.done) C.setDone(d, t, c.done)
    if (c.origin) { t.origin = c.origin; if (!t.resources?.includes(c.origin.url)) t.resources = [...(t.resources || []), c.origin.url] } else delete t.origin
  }
  for (const a of r.add) if (!d.tasks.some(t => t.id === a.id) && !d.dropped?.includes(a.url)) {
    const t = C.addTask(d, { title: a.title, notes: a.notes, due: a.due && C.parseDay(a.due) }); t.id = a.id; t.resources = [a.url]; t.origin = a.origin
    const o = d.outbox.at(-1); if (o?.taskID) o.taskID = a.id
  }
}
let running = false, at = 0, tried = ''
export const status = {}
/** One round with a service. → how many tasks came in. */
export async function round(kind) {
  const v = keys()[kind], r = await T.sync(kind, v, http, data.tasks.map(seen), data.dropped || [])
  if (r.v.key !== v.key && keys()[kind]) keep(kind, { ...keys()[kind], key: r.v.key })
  if (r.add.length || r.change.length) save(d => apply(d, r))
  status[kind] = r.problem || null
  if (r.problem) throw Error(r.problem)
  return r
}
const expired = v => v.until && v.until < Date.now()
// Every 15 minutes while open, and within half a minute of changing an imported task here.
setInterval(async () => {
  const k = keys(), names = Object.keys(k); if (!names.length || !data?.tasks || running || document.hidden || !navigator.onLine) return
  const waiting = data.tasks.filter(t => T.dirty(t) && k[t.origin.kind] && k[t.origin.kind].back !== 'off').map(t => t.id + t.done + t.title + t.due).join()
  if (Date.now() - at < 9e5 && (!waiting || waiting === tried)) return
  running = true; at = Date.now(); tried = waiting
  for (const n of names) if (!expired(k[n])) await round(n).catch(e => { status[n] = e.message })
  running = false
}, 20000)

/** Focus time not yet sent for this task, with where it would go: { kind, ref, seconds } or null. */
export function toLog(t) {
  const x = T.logTarget({ origin: t.origin, links: t.resources }, keys()), seconds = Math.floor(data.sessions.filter(s => s.taskID === t.id).reduce((a, s) => a + s.seconds, 0)) - (t.logged || 0)
  return x && seconds >= 60 ? { ...x, seconds } : null
}
export async function sendLog(t, x) {
  await T.sendTime(x.kind, keys()[x.kind], http, x.ref, x.seconds, t.title)
  const total = (t.logged || 0) + x.seconds; save(d => { const y = d.tasks.find(y => y.id === t.id); if (y) y.logged = total })
}

// Google hands browsers a key that lasts an hour; the Mac and iPhone apps hold a lasting one.
async function google() {
  const load = s => new Promise((y, n) => document.head.append(Object.assign(document.createElement('script'), { src: `https://www.gstatic.com/firebasejs/10.14.1/firebase-${s}-compat.js`, onload: y, onerror: () => n(Error("Google sign-in didn't load.")) })))
  if (!globalThis.firebase) { await load('app'); await load('auth'); firebase.initializeApp({ apiKey: (await (await fetch(BASE + '/api/connect')).json()).key, authDomain: 'bearing-514007.firebaseapp.com', projectId: 'bearing-514007' }) }
  const p = new firebase.auth.GoogleAuthProvider(); p.addScope('https://www.googleapis.com/auth/tasks')
  return { key: (await firebase.auth().signInWithPopup(p)).credential.accessToken, until: Date.now() + 55 * 60000 }
}
const inBrowser = () => !globalThis.BearingAndroid && !globalThis.__TAURI__
const HINT = {
  'Slack': 'React to a message with this emoji and it becomes a task. Finishing the task takes the emoji off. The token needs reactions:read and reactions:write.',
  'Google Tasks': 'In a browser Google asks you to sign in again after an hour. Connect it in the Mac or iPhone app to keep it matched all day.',
  'Microsoft To Do': 'Needs a free app registration, which Microsoft only offers to work, school and Azure accounts: entra.microsoft.com › App registrations › New, any account type, then Authentication › Allow public client flows. Paste its Application ID.',
}
HINT['Microsoft Planner'] = HINT['Microsoft To Do']

export function Connections() {
  const [kind, setKind] = useState('GitHub'), [form, setForm] = useState({}), [busy, setBusy] = useState(false), [code, setCode] = useState(null), [, again] = useState(0)
  const s = T.services.find(x => x.name === kind), k = keys(), on = k[kind]
  const run = async (n, fn) => { setBusy(true); try { const r = await fn(); toast(r.add.length ? fill('{0} tasks from {1}', r.add.length, n) : fill('{0} is up to date', n)) } catch (e) { toast(e.message) } setBusy(false); setCode(null) }
  const connect = () => run(kind, async () => {
    let v = { back: 'on', ...Object.fromEntries(s.fields.filter(f => f[2]).map(f => [f[0], f[2]])), ...form }
    if (s.signIn === 'google') v = { ...v, ...await google() }
    if (s.signIn === 'microsoft') {
      const c = await T.microsoftStart(http, v.user); setCode(c)
      for (const end = Date.now() + 9e5; !v.key;) { if (Date.now() > end) throw Error(tr('That code ran out. Try again.')); await new Promise(r => setTimeout(r, c.wait * 1000)); v.key = await T.microsoftDone(http, v.user, c.device) }
    }
    keep(kind, v)
    try { const r = await round(kind); setForm({}); return r } catch (e) { if (!s.signIn && /refused/.test(e.message)) keep(kind, null); throw e }
  })
  const ready = s.signIn === 'google' ? inBrowser() : s.fields.every(f => f[2] || form[f[0]]) && (s.signIn || form.key)
  return html`<h2>Other apps</h2><div class="card">
    ${Object.keys(k).map(n => { const two = T.services.find(x => x.name === n)?.twoWay; return html`<div class="field"><span>${n}<div class="small mute">${expired(k[n]) ? tr('Sign in again to keep it matched') : status[n] || (two ? k[n].back === 'off' ? tr('Changes come in only') : tr('Changes go both ways') : tr('Its action items come in only'))}</div></span>
      <span class="row" style="gap:8px">${two && html`<input type="checkbox" aria-label=${fill('Send changes back to {0}', n)} title=${fill('Send changes back to {0}', n)} checked=${k[n].back !== 'off'} onChange=${e => { keep(n, { ...k[n], back: e.target.checked ? 'on' : 'off' }); again(x => x + 1) }}/>`}
      <button disabled=${busy} onClick=${() => expired(k[n]) ? setKind(n) : run(n, () => round(n))}>Sync now</button><button class="ghost" onClick=${() => { keep(n, null); again(x => x + 1) }}>Disconnect</button></span></div>` })}
    <div class="field"><span>Connect</span><select value=${kind} onChange=${e => { setKind(e.target.value); setForm({}) }}>${T.services.map(x => html`<option value=${x.name}>${x.name}</option>`)}</select></div>
    ${s.fields.map(([id, l, def]) => html`<div class="field"><span>${tr(l)}</span><input value=${form[id] ?? def ?? ''} autocomplete="off" onInput=${e => setForm({ ...form, [id]: e.target.value.trim() })}/></div>`)}
    ${!s.signIn && html`<div class="field"><span>${tr(s.key)}</span><input type="password" value=${form.key || ''} autocomplete="off" onInput=${e => setForm({ ...form, key: e.target.value.trim() })}/></div>`}
    ${HINT[kind] && html`<p class="small mute">${tr(HINT[kind])}</p>`}
    ${s.signIn === 'google' && !inBrowser() && html`<p class="small mute">Google only allows this sign-in in a browser, or in the Mac and iPhone apps. Tasks from there show up here too.</p>`}
    ${code && html`<p>${tr('Type this code at')} <a href=${code.url} target="_blank" rel="noopener">${code.url}</a>: <b>${code.code}</b></p>`}
    <button class="primary" disabled=${busy || !ready} onClick=${connect}>${busy ? tr('Working…') : tr(on ? 'Update and sync' : 'Connect')}</button>
    <p class="small mute" style="margin-top:12px">Open tasks come in by themselves every 15 minutes while Bearing is open. A new title, due date or tick in either app shows up in the other. Keys stay on this device.</p></div>`
}
