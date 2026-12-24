// "Remind me when I get there": watches the position while Bearing is open. On Android the app itself watches, even when closed.
import { useState } from './vendor/preact.js'
import { html, t as tr, fill } from './lang.js'
import * as C from '../core.js'
import { data, save, toast, ls, notify } from './app.js'
import { http } from './connect.js'

const RADIUS = 150, far = (a, b) => { const r = Math.PI / 180, x = (b.lon - a.lon) * r * Math.cos((a.lat + b.lat) / 2 * r), y = (b.lat - a.lat) * r; return Math.hypot(x, y) * 6371000 }
const waiting = () => (data?.tasks || []).filter(t => t.place && !t.done)
/** Which places were just reached. in: the ids we were already inside, kept between calls so each arrival rings once. */
export function arrived(here, tasks, inside) {
  const slack = Math.min(here.accuracy || 0, 200), now = tasks.filter(t => far(here, t.place) <= RADIUS + (inside.includes(t.id) ? 100 : 0) + slack).map(t => t.id)
  return { inside: now, ring: tasks.filter(t => now.includes(t.id) && !inside.includes(t.id)) }
}
let watch = null, told = ''
export function watchPlaces() {
  const l = waiting()
  if (globalThis.BearingAndroid?.places) { const s = JSON.stringify(l.map(t => ({ id: t.id, title: t.title, name: t.place.name, lat: t.place.lat, lon: t.place.lon }))); if (s !== told) { told = s; BearingAndroid.places(s) } return }
  if (l.length && watch === null) watch = navigator.geolocation?.watchPosition(p => {
    const r = arrived({ lat: p.coords.latitude, lon: p.coords.longitude, accuracy: p.coords.accuracy }, waiting(), ls('inside') || []); ls('inside', r.inside)
    for (const t of r.ring) notify(t.title, fill("You're at {0}", t.place.name))
  }, () => { }, { maximumAge: 60000 }) ?? null
  if (!l.length && watch !== null) { navigator.geolocation.clearWatch(watch); watch = null }
}
const locate = () => new Promise((y, n) => navigator.geolocation ? navigator.geolocation.getCurrentPosition(p => y({ lat: p.coords.latitude, lon: p.coords.longitude }), () => n(Error(tr('Allow location for Bearing to use this.'))), { timeout: 20000 }) : n(Error(tr("This device doesn't share its location."))))
export function Place({ t }) {
  const [busy, setBusy] = useState(false), put = place => save(d => C.updateTask(d, C.task(d, t.id), { place }))
  const go = fn => { setBusy(true); if (globalThis.Notification?.permission === 'default') Notification.requestPermission(); fn().then(async p => {
    const here = await locate(); if (far(here, p) <= RADIUS) ls('inside', [...(ls('inside') || []), t.id])   // already there: ring the next time
    put(p); watchPlaces()
  }).catch(e => toast(e.message)).then(() => setBusy(false)) }
  const find = q => go(async () => {
    const r = JSON.parse((await http({ method: 'GET', url: `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&q=${encodeURIComponent(q)}` })).text)[0]
    if (!r) throw Error(tr("That address wasn't found."))
    return { name: q, lat: +r.lat, lon: +r.lon }
  })
  return html`<div class="field"><span>Remind me when I get to<div class="small mute">${globalThis.BearingAndroid?.places ? tr('Works while Bearing is closed too') : tr('Works while Bearing is open')} · ${tr('address search by')} <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap</a></div></span>
    ${t.place ? html`<span class="row" style="gap:6px">${t.place.name}<button class="ghost" style="padding:0 6px" aria-label="Remove place" onClick=${() => put(null)}>×</button></span>`
      : html`<form class="row" style="gap:6px" onSubmit=${e => { e.preventDefault(); const q = e.target.q.value.trim(); if (q) find(q) }}><input name="q" placeholder="Address or place" autocomplete="off" disabled=${busy}/><button type="button" disabled=${busy} onClick=${() => go(async () => ({ name: tr('This place'), ...await locate() }))}>Here</button></form>`}</div>`
}
