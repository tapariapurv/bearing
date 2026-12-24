const api = globalThis.browser ?? chrome
const $ = id => document.getElementById(id), tell = m => api.runtime.sendMessage(m).then(show)
const DEFAULT = ['x.com', 'twitter.com', 'reddit.com', 'youtube.com', 'instagram.com', 'facebook.com', 'tiktok.com'], P = { days: [1, 2, 3, 4, 5], from: '09:00', to: '17:00' }
const fmt = s => s >= 3600 ? `${Math.floor(s / 3600)}h ${Math.round(s / 60) % 60}m` : `${Math.round(s / 60)}m`
const clock = t => new Date(t).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
async function show(s) {
  const { time = {}, alwaysShorts, sites, appSites = [], mode = 'focus', plan } = await api.storage.local.get(['time', 'alwaysShorts', 'sites', 'appSites', 'mode', 'plan'])
  document.getElementById('status').textContent = s.active ? `Focusing${s.until ? ' until ' + clock(s.until) : ''}. Distractions are blocked.` 
    : s.why ? `Distractions are blocked ${s.why === 'always' ? 'all the time' : 'on your schedule'}.` : 'Not focusing. Start a session here or in Bearing.'
  const a = document.getElementById('actions'); a.innerHTML = ''
  const btn = (t, m, cls) => { const b = document.createElement('button'); b.textContent = t; if (cls) b.className = cls; b.onclick = () => api.runtime.sendMessage(m).then(show); a.append(b) }
  if (s.active && s.from === 'timer') btn('Stop', { stop: 1 }, 'ghost')
  else if (!s.active) { btn('Focus 25 min', { start: 25 }); btn('50 min', { start: 50 }, 'ghost') }
  document.getElementById('shorts').checked = !!alwaysShorts
  const today = time[new Date().toLocaleDateString('sv')] || {}, rows = Object.entries(today).sort((x, y) => y[1] - x[1]).slice(0, 6)
  document.getElementById('today').innerHTML = rows.length ? rows.map(([d, v]) => `<div class="row"><span>${d}</span><span class="mute">${fmt(v)}</span></div>`).join('') : '<div class="mute">None yet. Nice.</div>'
  const week = Object.entries(time).filter(([k]) => Date.now() - new Date(k) < 7 * 864e5).reduce((n, [, o]) => n + Object.values(o).reduce((a, b) => a + b, 0), 0)
  document.getElementById('week').textContent = `${fmt(week)} in the last 7 days`
  // The site list and schedule
  const own = sites || (appSites.length ? [] : DEFAULT), more = appSites.filter(x => !own.includes(x)), box = $('sites'); if (document.activeElement !== box) box.value = own.join('\n')
  $('also').textContent = more.length ? `Also from Bearing: ${more.join(', ')}` : ''
  $('mode').value = mode; $('plan').hidden = mode !== 'schedule'; Object.assign(P, plan); $('from').value = P.from; $('to').value = P.to
  $('days').replaceChildren(...[1, 2, 3, 4, 5, 6, 0].map(d => { const b = document.createElement('button'), name = f => new Date(2026, 0, 4 + d).toLocaleDateString([], { weekday: f }); b.textContent = name('narrow'); b.setAttribute('aria-label', name('long')); b.setAttribute('aria-pressed', P.days.includes(d)); b.onclick = () => tell({ plan: { ...P, days: P.days.includes(d) ? P.days.filter(x => x !== d) : [...P.days, d] } }); return b }))
}
$('shorts').onchange = e => tell({ alwaysShorts: e.target.checked })
$('mode').onchange = e => tell({ mode: e.target.value, plan: P })
$('from').onchange = $('to').onchange = () => $('from').value && $('to').value && tell({ plan: { ...P, from: $('from').value, to: $('to').value } })
$('sites').onchange = e => tell({ sites: e.target.value.split(/[\s,]+/) })
tell({})
