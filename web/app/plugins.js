// Plugins: small scripts that each run in a sandboxed frame (plugin.html). A plugin starts with a header comment,
//   /* bearing-plugin {"id":"dice","name":"Task dice","about":"Picks a task","access":["tasks","write"]} */
// and then uses the `bearing` object: data, store, root, onChange, save, toast, addTask, completeTask, addBlock.
import { html, t, confirm } from './lang.js'
import { useState, useEffect, useRef } from './vendor/preact.js'
import * as C from '../core.js'
import { data, save, toast, BASE } from './app.js'

const ACCESS = { tasks: 'Sees your tasks', schedule: 'Sees your time blocks', focus: 'Sees your focus sessions', write: 'Can add and finish tasks and blocks' }
const LIBRARY = [
  { id: 'progress', name: 'Time left', about: 'How much of today, this week, month and year has passed.', access: [], run(bearing) {
    const draw = () => { const n = new Date(), y = n.getFullYear(), m = n.getMonth(), d = n.getDate(), w = d - (n.getDay() + 6) % 7
      bearing.root.innerHTML = [['Today', new Date(y, m, d), new Date(y, m, d + 1)], ['This week', new Date(y, m, w), new Date(y, m, w + 7)], ['This month', new Date(y, m, 1), new Date(y, m + 1, 1)], ['This year', new Date(y, 0, 1), new Date(y + 1, 0, 1)]]
        .map(([l, a, b]) => { const p = Math.floor((n - a) / (b - a) * 100); return `<div class="row"><span class="grow">${l}</span><span class="mute">${p}%</span></div><div class="bar" style="margin-bottom:12px"><i style="width:${p}%"></i></div>` }).join('') }
    draw(); setInterval(draw, 60000)
  } },
  { id: 'dice', name: 'Task dice', about: 'Can\'t decide? It picks one open task for you.', access: ['tasks', 'write'], run(bearing) {
    let pick; const p = document.createElement('p'), roll = document.createElement('button'), done = document.createElement('button'), row = document.createElement('div'); p.className = 'big'; row.className = 'row'; roll.className = 'primary'; roll.textContent = 'Roll'; done.textContent = 'Done'
    const go = () => { const l = bearing.data.tasks.filter(t => !t.done && t.id !== pick?.id); pick = l[Math.floor(Math.random() * l.length)]; p.textContent = pick ? pick.title : 'Nothing else is open'; done.hidden = !pick }
    roll.onclick = go; done.onclick = () => bearing.completeTask(pick.id).then(go, e => bearing.toast(e.message)); row.append(roll, done); bearing.root.append(p, row); go()
  } },
  { id: 'bulk', name: 'Paste a list', about: 'Turns each line you paste into a task.', access: ['write'], run(bearing) {
    const a = document.createElement('textarea'), b = document.createElement('button'); a.placeholder = 'One task per line'; b.className = 'primary'; b.textContent = 'Add tasks'; b.style.marginTop = '8px'
    b.onclick = async () => { const l = a.value.split('\n').map(x => x.replace(/^\s*([-*•]|\d+[.)]|\[.?\])\s*/, '').trim()).filter(Boolean); if (!l.length) return; try { await bearing.addTask(l.map(title => ({ title }))); a.value = ''; bearing.toast(`Added ${l.length}`) } catch (e) { bearing.toast(e.message) } }
    bearing.root.append(a, b)
  } },
  { id: 'grades', name: 'Grade calculator', about: 'Your weighted grade, and what you need on what is left.', access: [], run(bearing) {
    let rows = bearing.store || [{ n: 'Homework', w: 30, g: 90 }, { n: 'Midterm', w: 30, g: 84 }, { n: 'Final', w: 40, g: '' }]; const list = document.createElement('div'), out = document.createElement('p'), add = document.createElement('button'); add.textContent = 'Add a row'
    const sum = () => { const got = rows.filter(r => r.g !== '' && r.w > 0), w = got.reduce((a, r) => a + +r.w, 0), pts = got.reduce((a, r) => a + r.w * r.g, 0), left = 100 - w; out.innerHTML = w ? `<span class="big">${(pts / w).toFixed(1)}%</span> <span class="mute">so far${left > 0 ? `. For 90% overall you need ${((9000 - pts) / left).toFixed(1)}% on the remaining ${left}%` : ''}</span>` : '' }
    const draw = () => { list.textContent = ''; rows.forEach((r, i) => { const d = document.createElement('div'); d.className = 'row'
      for (const [k, h] of [['n', 'Name'], ['w', 'Weight %'], ['g', 'Grade %']]) { const x = document.createElement('input'); x.value = r[k]; x.placeholder = h; x.setAttribute('aria-label', h); if (k !== 'n') { x.type = 'number'; x.style.width = '56px' } else x.style.cssText = 'flex:1;min-width:0'; x.style.padding = '8px'; x.oninput = () => { r[k] = x.value; sum() }; x.onchange = () => bearing.save(rows); d.append(x) }
      const b = document.createElement('button'); b.textContent = '×'; b.setAttribute('aria-label', 'Remove row'); b.onclick = () => { rows.splice(i, 1); bearing.save(rows); draw() }; d.append(b); list.append(d) }); sum() }
    add.onclick = () => { rows.push({ n: '', w: '', g: '' }); draw() }; bearing.root.append(out, list, add); draw()
  } },
  { id: 'notes', name: 'Sticky note', about: 'One note that stays in sight and syncs.', access: [], run(bearing) {
    const a = document.createElement('textarea'); a.value = bearing.store || ''; a.placeholder = 'Write anything'; a.style.minHeight = '140px'; a.onchange = () => bearing.save(a.value); bearing.root.append(a)
  } },
  { id: 'noise', name: 'Brown noise', about: 'Steady background sound for focusing.', access: [], run(bearing) {
    let c; const b = document.createElement('button'); b.className = 'primary'; b.textContent = 'Play'
    b.onclick = () => { if (c) { c.close(); c = null; b.textContent = 'Play'; return } c = new AudioContext(); const f = c.createBuffer(1, c.sampleRate * 8, c.sampleRate), d = f.getChannelData(0); let l = 0; for (let i = 0; i < d.length; i++) { l = (l + 0.02 * (Math.random() * 2 - 1)) / 1.02; d[i] = l * 3 }
      const s = c.createBufferSource(), g = c.createGain(); g.gain.value = 0.5; s.buffer = f; s.loop = true; s.connect(g).connect(c.destination); s.start(); b.textContent = 'Stop' }
    bearing.root.append(b)
  } },
  { id: 'hours', name: 'Best hours', about: 'When in the day you focus the most.', access: ['focus'], run(bearing) {
    const draw = () => { const h = Array(24).fill(0); bearing.data.sessions.forEach(s => h[new Date(s.start).getHours()] += s.seconds / 60); const m = Math.max(...h), top = h.indexOf(m)
      bearing.root.innerHTML = m ? `<p>Most focus starts around <b>${top}:00</b></p><div style="display:flex;gap:3px;align-items:end;height:80px">${h.map((v, i) => `<div title="${i}:00, ${Math.round(v)} min" style="flex:1;border-radius:4px;min-height:3px;height:${v / m * 100}%;background:${i === top ? 'var(--brand)' : 'var(--soft)'}"></div>`).join('')}</div>` : '<p class="mute">No focus sessions yet.</p>' }
    draw(); bearing.onChange(draw)
  } }
].map(p => ({ ...p, code: `(function ${p.run})(bearing)` }))

/** The header of a pasted plugin, or null when it isn't one. */
export function header(code) {
  try { const h = JSON.parse(/^\s*\/\*\s*bearing-plugin\s*(\{[\s\S]*?\})\s*\*\//.exec(code)[1])
    if (!/^[a-z0-9-]{1,40}$/.test(h.id) || typeof h.name !== 'string' || !h.name.trim()) return null
    return { id: 'my-' + h.id, name: h.name.slice(0, 60), about: String(h.about || '').slice(0, 200), access: Object.keys(ACCESS).filter(a => h.access?.includes?.(a)), code } } catch { return null }
}
/** Only what the plugin's access covers leaves the app. */
export function view(d, access) {
  const o = {}, pick = (l, ks) => l.map(x => Object.fromEntries(ks.filter(k => x[k] !== undefined).map(k => [k, x[k]])))
  if (access.includes('tasks')) { o.tasks = pick(d.tasks, ['id', 'title', 'done', 'doneAt', 'due', 'estimate', 'priority', 'tags', 'areaID']); o.areas = pick(d.areas, ['id', 'name']) }
  if (access.includes('schedule')) o.blocks = pick(d.blocks, ['id', 'title', 'start', 'end', 'done', 'taskID'])
  if (access.includes('focus')) o.sessions = pick(d.sessions, ['title', 'start', 'seconds', 'taskID'])
  return o
}
const text = (s, n = 300) => { if (typeof s !== 'string' || !s.trim()) throw new Error('A title is needed'); return s.trim().slice(0, n) }
const when = s => { const d = new Date(s); if (isNaN(d)) throw new Error('That date is not valid'); return d }
/** What a plugin asks for, checked, as a change to the document. `left` counts down so a runaway plugin can't fill it. */
export function act(p, method, arg, budget = { left: 200 }) {
  if (method === 'save') { if (typeof arg !== 'string' || arg.length > 20000) throw new Error('Too much to save'); return d => { const x = d.prefs.plugins?.find(x => x.id === p.id); if (x) x.store = arg } }
  if (!p.access.includes('write')) throw new Error('This plugin can\'t change anything')
  const l = method === 'addTask' ? [arg].flat() : [arg]; if ((budget.left -= l.length) < 0) throw new Error('Too many changes. Reload to continue.')
  if (method === 'addTask') { const n = l.map(x => ({ title: text(x?.title), due: x.due ? when(x.due) : undefined })); return d => n.forEach(x => C.addTask(d, x)) }
  if (method === 'completeTask') return d => { const x = d.tasks.find(x => x.id === arg); if (x && !x.done) C.setDone(d, x, true) }
  if (method === 'addBlock') { const b = { title: text(arg?.title), start: when(arg.start), minutes: Math.min(720, Math.max(5, +arg.minutes || 30)) }; return d => C.addBlock(d, b) }
  throw new Error(`No such request: ${String(method).slice(0, 30)}`)
}

function Frame({ p, store }) {
  const ref = useRef(), port = useRef(), [h, setH] = useState(60), now = JSON.stringify(view(data, p.access)), sent = useRef(now)
  useEffect(() => { if (port.current && now !== sent.current) port.current.postMessage({ view: JSON.parse(sent.current = now) }) }, [now])
  const load = () => {
    const c = new MessageChannel(), css = getComputedStyle(document.documentElement), budget = { left: 200 }; port.current?.close(); port.current = c.port1
    c.port1.onmessage = ({ data: m }) => { if (m.height) return setH(Math.min(700, Math.max(40, Math.ceil(m.height))))
      try { if (m.method === 'toast') toast(String(m.arg).slice(0, 120)); else save(act(p, m.method, m.arg, budget)); c.port1.postMessage({ id: m.id, result: true }) } catch (e) { c.port1.postMessage({ id: m.id, error: e.message }) } }
    let s = null; try { s = JSON.parse(store) } catch {}
    ref.current.contentWindow.postMessage({ code: p.code, view: JSON.parse(sent.current = now), store: s, vars: Object.fromEntries(['--bg', '--ink', '--mute', '--line', '--brand', '--soft'].map(k => [k, css.getPropertyValue(k)])) }, '*', [c.port2])
  }
  useEffect(() => () => port.current?.close(), [])
  return html`<iframe ref=${ref} title=${p.name} sandbox="allow-scripts" src=${BASE + '/app/plugin.html'} onLoad=${load} style=${`width:100%;border:0;display:block;height:${h}px;color-scheme:normal`}/>`
}
const info = x => x.code ? header(x.code) : LIBRARY.find(p => p.id === x.id)
export function Plugins() {
  const mine = data.prefs.plugins || [], [code, setCode] = useState('')
  const put = f => save(d => { const l = f(d.prefs.plugins || []); l.length ? d.prefs.plugins = l : delete d.prefs.plugins })
  const add = p => put(l => [...l.filter(x => x.id !== p.id), { id: p.id, ...(p.id.startsWith('my-') && { code: p.code }) }])
  const own = c => { const p = header(c); if (!p) return toast('That is not a Bearing plugin: the first line should be its header'); if (c.length > 50000) return toast('That plugin is too large')
    if (confirm([p.name, p.about, ...(p.access.length ? p.access.map(a => t(ACCESS[a])) : [t('Sees none of your data')]), t('Only add code you trust.')].filter(Boolean).join('\n'))) { add(p); setCode('') } }
  const rights = p => html`<div class="small mute">${p.access.length ? p.access.map(a => t(ACCESS[a])).join(' · ') : t('Sees none of your data')}</div>`
  return html`<div class="plugs">${mine.map(x => { const p = info(x); return p && html`<div class="card" key=${x.id}><div class="row" style="margin-bottom:12px"><b class="grow">${t(p.name)}</b><button class="ghost" onClick=${() => confirm(t('Remove this plugin and what it saved?')) && put(l => l.filter(y => y.id !== x.id))}>Remove</button></div><${Frame} key=${x.code || x.id} p=${p} store=${x.store}/></div>` })}</div>
    <h2>Plugin library</h2><div class="plugs">${LIBRARY.filter(p => !mine.some(x => x.id === p.id)).map(p => html`<div class="card" key=${p.id}><div class="row"><b class="grow">${t(p.name)}</b><button onClick=${() => add(p)}>Add</button></div><p class="small" style="margin:8px 0">${t(p.about)}</p>${rights(p)}</div>`)}</div>
    <h2>Add your own</h2><div class="card"><p class="small mute">Paste a plugin's code or choose its file. It runs apart from Bearing, with no internet access, and sees only what it lists.</p>
      <textarea rows="4" spellcheck="false" aria-label="Plugin code" placeholder=${'/* bearing-plugin {"id":"hello","name":"Hello","access":["tasks"]} */\nbearing.root.textContent = bearing.data.tasks.length + " tasks"'} value=${code} onInput=${e => setCode(e.target.value)}/>
      <div class="row wrap" style="margin-top:10px"><button class="primary" disabled=${!code.trim()} onClick=${() => own(code)}>Add plugin</button><input type="file" accept=".js,text/javascript" aria-label="Plugin file" style="width:auto" onChange=${async e => { const f = e.target.files[0]; if (f) own(await f.text()); e.target.value = '' }}/></div></div>`
}
