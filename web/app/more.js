// Boards, matrix, timeline, year, weeks, habits and countdowns: one page, "Views".
import { useState } from './vendor/preact.js'
import { html, t as tr, lang, confirm, prompt } from './lang.js'
import { Plugins } from './plugins.js'
import * as C from '../core.js'
import { data, save, toast, tint, ls, go, addDays, sameDay, complete, TaskEditor } from './app.js'

const day = (d, o) => new Date(d).toLocaleDateString(lang(), o || { month: 'short', day: 'numeric' })
const monday = d => addDays(d, -((d.getDay() + 6) % 7))
const midnight = d => { const x = new Date(d); x.setHours(0, 0, 0, 0); return x }
const days = (a, b) => Math.round((midnight(b) - midnight(a)) / 864e5)
const dragged = e => { e.preventDefault(); return e.dataTransfer.getData('text/task') }
const over = e => e.preventDefault()

function Card({ t }) {
  const [edit, setEdit] = useState(false), subs = t.subtasks || []
  return html`<div class="kcard" style=${`--c:${tint(t.goalID, t.id)}`} draggable="true" onDragStart=${e => e.dataTransfer.setData('text/task', t.id)}>
    <button class="plain kt" onClick=${() => setEdit(true)}>${t.title}</button>
    <${Meta} t=${t}/>${edit && html`<${TaskEditor} t=${t} close=${() => setEdit(false)}/>`}</div>`
}
/** Due date, planned time, sub-tasks and tags, on one line. */
export function Meta({ t, extra }) {
  const s = t.subtasks || [], bits = [t.due && day(t.due), t.estimate && `${t.estimate}m`, s.length && `${s.filter(x => x.done).length}/${s.length}`, t.reminders?.length && '⏰', extra].filter(Boolean)
  return bits.length || t.tags?.length ? html`<div class="meta">${bits.join(' · ')}${(t.tags || []).map(x => html` <span class="tag">#${x}</span>`)}</div>` : null
}

const STOCK = { id: '', name: 'My board', columns: ['To do', 'Doing', 'Done'] }
function Board() {
  const boards = [STOCK, ...(data.boards || [])], [id, setId] = useState(''), b = boards.find(x => x.id === id) || STOCK, last = b.columns.at(-1), since = addDays(new Date(), -14)
  const list = data.tasks.filter(t => (!t.done || new Date(t.doneAt || 0) > since) && C.matches(t, b.filter || ''))
  const col = t => t.done ? last : b.columns.slice(0, -1).includes(t.column) ? t.column : b.columns[0]
  const drop = (e, c) => { const x = dragged(e); save(d => { const t = d.tasks.find(t => t.id === x); if (!t) return; if (c === last) { if (!t.done) C.setDone(d, t, true) } else { if (t.done) C.setDone(d, t, false); t.column = c } }) }
  const make = () => {
    const name = prompt('Name the board')?.trim(); if (!name) return
    const cols = [...new Set((prompt('Columns, separated by commas. The last one marks tasks done.', tr('To do, Doing, Review, Done')) || '').split(',').map(s => s.trim()).filter(Boolean))]; if (cols.length < 2) return toast('A board needs at least two columns')
    const filter = (prompt('Show only some tasks? For example: #work p1 week. Leave empty for all.') || '').trim(), nb = { id: C.uuid(), name, columns: cols, ...(filter && { filter }) }
    save(d => { d.boards = [...(d.boards || []), nb] }); setId(nb.id)
  }
  return html`<div class="row wrap" style="margin-bottom:14px">${boards.map(x => html`<button class=${x === b ? 'primary' : ''} onClick=${() => setId(x.id)}>${x.name}</button>`)}<button class="ghost" onClick=${make}>+ New board</button>
      ${b.id && html`<button class="ghost" onClick=${() => { if (confirm(`Delete the board "${b.name}"? Its tasks stay.`)) { save(d => { d.boards = d.boards.filter(x => x.id !== b.id) }); setId('') } }}>Delete board</button>`}</div>
    <div class="kan" style=${`--n:${b.columns.length}`}>${b.columns.map(c => { const ts = list.filter(t => col(t) === c)
      return html`<div class="kcol" onDragOver=${over} onDrop=${e => drop(e, c)}><div class="khead">${c}<span class="mute">${ts.length}</span></div>${ts.map(t => html`<${Card} t=${t} key=${t.id}/>`)}</div>` })}</div>`
}

const QUAD = [['Do first', 'Important and urgent'], ['Schedule', 'Important, not urgent'], ['Delegate', 'Urgent, not important'], ['Drop', 'Neither']]
function Matrix() {
  const open = data.tasks.filter(t => !t.done)
  const drop = (e, q) => { const x = dragged(e), k = new Date(), tom = addDays(midnight(k), 1), later = addDays(midnight(k), 7)
    save(d => { const t = d.tasks.find(t => t.id === x); if (!t || C.quadrant(t) === q) return; const ch = {}
      if ((t.priority >= 3) !== q < 2) ch.priority = q < 2 ? 3 : 1
      const urgent = !!t.due && C.dayKey(t.due) <= C.dayKey(tom); if (urgent !== (q % 2 === 0)) ch.due = urgent ? later : midnight(k)
      C.updateTask(d, t, ch) }) }
  return html`<p class="sub small" style="margin-bottom:14px">Important means P1 or P2. Urgent means due by tomorrow. Dragging a task changes both to fit.</p>
    <div class="quad">${QUAD.map(([n, s], q) => html`<div class="kcol" onDragOver=${over} onDrop=${e => drop(e, q)}><div class="khead">${tr(n)}<span class="mute">${tr(s)}</span></div>${open.filter(t => C.quadrant(t) === q).map(t => html`<${Card} t=${t} key=${t.id}/>`)}</div>`)}</div>`
}

function Nav({ label, back, now, next }) {
  return html`<div class="row" style="margin-bottom:14px"><b class="grow">${label}</b><button class="ghost" aria-label="Earlier" onClick=${back}>‹</button><button onClick=${now}>Today</button><button class="ghost" aria-label="Later" onClick=${next}>›</button></div>`
}
function Timeline() {
  const [s, setS] = useState(() => midnight(monday(new Date()))), n = 35, end = addDays(s, n), [edit, setEdit] = useState(null)
  const rows = data.tasks.filter(t => !t.done && t.due).map(t => ({ t, a: midnight(t.starts && t.starts < t.due ? t.starts : t.due), z: midnight(t.due) })).filter(r => r.z >= s && r.a < end).sort((x, y) => x.a - y.a || x.z - y.z)
  const now = days(s, new Date())
  return html`<${Nav} label=${`${day(s)} – ${day(addDays(end, -1))}`} back=${() => setS(addDays(s, -14))} now=${() => setS(midnight(monday(new Date())))} next=${() => setS(addDays(s, 14))}/>
    <div class="card gantt" style=${`--n:${n}`}><div class="ghours">${[...Array(5)].map((_, i) => html`<span>${day(addDays(s, i * 7))}</span>`)}</div>
      ${now >= 0 && now < n && html`<i class="gnow" style=${`left:${(now + .5) / n * 100}%`}/>`}
      ${rows.map(({ t, a, z }) => { const x = Math.max(0, days(s, a)), w = Math.min(n, days(s, z) + 1) - x
        return html`<div class="grow1"><button class="gbar" title=${`${t.title}, due ${day(t.due)}`} style=${`--c:${tint(t.goalID, t.id)};margin-left:${x / n * 100}%;width:${w / n * 100}%`} onClick=${() => setEdit(t)}><span>${t.title}</span></button></div>` })}
      ${!rows.length && html`<p class="sub small">No dated tasks here. Give a task a start and due date to see its bar.</p>`}</div>${edit && html`<${TaskEditor} t=${edit} close=${() => setEdit(null)}/>`}`
}

function Year() {
  const [y, setY] = useState(new Date().getFullYear()), hrs = {}, due = {}
  for (const s of data.sessions) { const k = C.dayKey(s.start); hrs[k] = (hrs[k] || 0) + s.seconds / 3600 }
  for (const t of data.tasks) if (t.due && !t.done) { const k = C.dayKey(t.due); due[k] = (due[k] || 0) + 1 }
  return html`<${Nav} label=${y} back=${() => setY(y - 1)} now=${() => setY(new Date().getFullYear())} next=${() => setY(y + 1)}/>
    <div class="year">${[...Array(12)].map((_, m) => { const f = new Date(y, m, 1), len = new Date(y, m + 1, 0).getDate()
      return html`<div class="card"><b>${day(f, { month: 'long' })}</b><div class="ymonth">${[...Array((f.getDay() + 6) % 7)].map(() => html`<i/>`)}${[...Array(len)].map((_, i) => { const d = new Date(y, m, i + 1), k = C.dayKey(d), h = hrs[k] || 0
        return html`<button class=${sameDay(d, new Date()) ? 'today' : ''} style=${`--h:${Math.min(80, h * 20)}%`} title=${`${day(d)}: ${h.toFixed(1)} h focused, ${due[k] || 0} due`} onClick=${() => go(d)}>${i + 1}${due[k] ? html`<u/>` : ''}</button>` })}</div></div>` })}</div>
    <p class="sub small">Darker days had more focus time. A dot means something is due.</p>`
}

function Weeks() {
  const [s, setS] = useState(() => monday(new Date())), [n, setN] = useState(ls('weeks') || 3)
  return html`<${Nav} label=${`${day(s)} – ${day(addDays(s, n * 7 - 1))}`} back=${() => setS(addDays(s, -7))} now=${() => setS(monday(new Date()))} next=${() => setS(addDays(s, 7))}/>
    <div class="seg" style="margin-bottom:14px">${[2, 3, 4, 6].map(x => html`<button class=${x === n ? 'on' : ''} onClick=${() => { ls('weeks', x); setN(x) }}>${x} weeks</button>`)}</div>
    <div class="month">${[...Array(n * 7)].map((_, i) => { const d = addDays(s, i), all = [...data.blocks.filter(b => sameDay(b.start, d)).sort((a, b) => a.start < b.start ? -1 : 1), ...data.tasks.filter(t => !t.done && t.due && sameDay(t.due, d))]
      return html`<button class=${'mday' + (sameDay(d, new Date()) ? ' today' : '')} onClick=${() => go(d)} onDragOver=${over} onDrop=${e => { const x = dragged(e); x && save(w => C.updateTask(w, C.task(w, x), { due: midnight(d) })) }}><span class="mnum">${d.getDate() === 1 || !i ? day(d) : d.getDate()}</span>
        ${all.slice(0, 6).map(x => html`<div class="mitem" style=${`--c:${x.start ? tint(x.goalID, x.taskID) : tint(x.goalID, x.id)}`}>${x.start ? '' : '○ '}${x.title}</div>`)}${all.length > 6 && html`<div class="small mute">+${all.length - 6} more</div>`}</button>` })}</div>`
}

export const tick = (h, k) => save(d => { const x = d.habits?.find(x => x.id === h.id); if (x) x.days = x.days.includes(k) ? x.days.filter(y => y !== k) : [...x.days, k].sort() })
function Habits() {
  const [v, setV] = useState(''), last = [...Array(14)].map((_, i) => addDays(new Date(), i - 13)), hs = data.habits || [], since = C.dayKey(addDays(new Date(), -29))
  return html`<div class="card list">${hs.map(h => { const month = h.days.filter(k => k >= since && k <= C.dayKey()).length
      return html`<div class="prow row wrap"><div class="grow"><b>${h.name}</b><div class="small mute">${C.streak(h.days)} day streak · ${Math.round(month / 30 * 100)}% of the last 30 days · ${h.days.length} in all</div></div>
        <div class="hdays">${last.map(d => { const k = C.dayKey(d), on = h.days.includes(k); return html`<button class=${on ? 'on' : ''} aria-pressed=${on} aria-label=${`${h.name}, ${day(d)}`} title=${day(d)} onClick=${() => tick(h, k)}>${d.getDate()}</button>` })}</div>
        <button class="ghost" aria-label=${`Delete ${h.name}`} onClick=${() => confirm(`Delete "${h.name}" and its history?`) && save(d => { d.habits = d.habits.filter(x => x.id !== h.id) })}>×</button></div>` })}
    <form class="prow" onSubmit=${e => { e.preventDefault(); const h = { id: C.uuid(), name: v.trim(), days: [] }; if (h.name) save(d => { d.habits = [...(d.habits || []), h] }); setV('') }}><input placeholder="+ Add a habit, like Read 10 pages" value=${v} onInput=${e => setV(e.target.value)}/></form></div>`
}

export const upcoming = () => (data.countdowns || []).map(c => ({ ...c, left: days(new Date(), c.date) })).sort((a, b) => (a.left < 0) - (b.left < 0) || a.left - b.left)
function Countdowns() {
  const add = e => { e.preventDefault(); const f = e.target, c = { id: C.uuid(), title: f.t.value.trim(), date: f.d.value && C.iso(C.parseDay(f.d.value)) }; if (!c.title || !c.date) return toast('Add a name and a date'); save(d => { d.countdowns = [...(d.countdowns || []), c] }); f.reset() }
  return html`<div class="stats">${upcoming().map(c => html`<div class="card stat"><div class="row small mute"><span class="grow">${c.title}</span><button class="ghost" style="padding:0 6px" aria-label=${`Delete ${c.title}`} onClick=${() => save(d => { d.countdowns = d.countdowns.filter(x => x.id !== c.id) })}>×</button></div>
      <div class="v">${Math.abs(c.left)}</div><div class="small mute">${c.left === 0 ? 'Today' : `day${Math.abs(c.left) === 1 ? '' : 's'} ${c.left < 0 ? 'ago' : 'to go'}`} · ${day(c.date, { month: 'short', day: 'numeric', year: 'numeric' })}</div></div>`)}</div>
    <form class="card row wrap" onSubmit=${add}><input class="grow" name="t" placeholder="Finals, launch day, a trip" style="min-width:180px"/><input name="d" type="date" style="width:auto"/><button class="primary">Add countdown</button></form>`
}

const TABS = { Board, Matrix, Timeline, Weeks, Year, Habits, Countdowns, Plugins }
export function Views() {
  const [tab, setTab] = useState(ls('view') in TABS ? ls('view') : 'Board'), T = TABS[tab]
  return html`<div class="page" style="max-width:1400px"><div class="row wrap" style="margin-bottom:18px"><h1 class="grow">Views</h1>
    <div class="seg" style="overflow-x:auto;max-width:100%">${Object.keys(TABS).map(k => html`<button class=${k === tab ? 'on' : ''} onClick=${() => { ls('view', k); setTab(k) }}>${tr(k)}</button>`)}</div></div><${T} key=${tab}/></div>`
}
