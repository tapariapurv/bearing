// Plugins: small scripts that each run in a sandboxed frame (plugin.html). A plugin starts with a header comment,
//   /* bearing-plugin {"id":"dice","name":"Task dice","about":"Picks a task","access":["tasks","write"]} */
// and then uses the `bearing` object: data, store, root, onChange, save, toast, addTask, completeTask, addBlock.
import { html, t, confirm } from './lang.js'
import { useState, useEffect, useRef } from './vendor/preact.js'
import * as C from '../core.js'
import { data, save, toast, BASE } from './app.js'
import { ACCESS, LIBRARY, header, view, act } from './pluginlib.js'

function Frame({ p, store }) {
  const ref = useRef(), port = useRef(), [h, setH] = useState(60), now = JSON.stringify(view(data, p.access)), sent = useRef(now)
  useEffect(() => { if (port.current && now !== sent.current) port.current.postMessage({ view: JSON.parse(sent.current = now) }) }, [now])
  const load = () => {
    const c = new MessageChannel(), css = getComputedStyle(document.documentElement), budget = { left: 200 }; port.current?.close(); port.current = c.port1
    c.port1.onmessage = ({ data: m }) => { if (m.height) return setH(Math.min(700, Math.max(40, Math.ceil(m.height))))
      try { if (m.method === 'toast') toast(String(m.arg).slice(0, 120)); else save(act(C, p, m.method, m.arg, budget)); c.port1.postMessage({ id: m.id, result: true }) } catch (e) { c.port1.postMessage({ id: m.id, error: e.message }) } }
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
