// Bearing Focus. Everything is event-driven: no page polling, and the only page it runs a script on is Bearing's own web app.
// It blocks while a focus session runs (Bearing on this computer at http://127.0.0.1:47321/focus, checked once a minute, the web app, or the popup's own timer), on a schedule, or always.
const api = globalThis.browser ?? chrome
const DEFAULT_SITES = ['x.com', 'twitter.com', 'reddit.com', 'youtube.com', 'instagram.com', 'facebook.com', 'tiktok.com']
const get = async k => (await api.storage.local.get(k))[k]
const set = o => api.storage.local.set(o)
const day = () => new Date().toLocaleDateString('sv')   // yyyy-mm-dd
const host = u => { try { return new URL(u).hostname.replace(/^www\./, '') } catch { return '' } }
const match = (h, sites) => sites.find(d => h === d || h.endsWith('.' + d))

const clean = l => [...new Set((Array.isArray(l) ? l : []).map(x => String(x).trim().toLowerCase().replace(/^https?:\/\//, '').replace(/^www\./, '').replace(/[/:?#].*$/, '')).filter(x => /^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(x)))].slice(0, 500)
/** The popup's own list and the one from Bearing's settings, together. */
const sites = async () => { const own = await get('sites'), app = await get('appSites'); return own || app ? clean([...(own || []), ...(app || [])]) : DEFAULT_SITES }

// ---- Focus state ----
async function state() {
  const manual = (await get('manualUntil')) || 0, web = (await get('webUntil')) || 0
  try {
    const r = await fetch('http://127.0.0.1:47321/focus', { signal: AbortSignal.timeout(1500), cache: 'no-store' })
    const s = await r.json()
    if (s.sites?.length) await set({ appSites: clean(s.sites) })
    if (s.active) return { active: true, until: s.until || 0, from: 'Bearing' }
  } catch {}   // Bearing isn't running on this computer
  if (web > Date.now()) return { active: true, until: web, from: 'Bearing' }
  return manual > Date.now() ? { active: true, until: manual, from: 'timer' } : { active: false }
}
/** Whether now is inside the schedule. Hours that end before they start run past midnight and belong to the day they began. */
function scheduled({ days = [], from = '09:00', to = '17:00' }, d = new Date()) {
  const n = d.toTimeString().slice(0, 5), today = d.getDay()
  return from < to ? days.includes(today) && n >= from && n < to : (days.includes(today) && n >= from) || (days.includes((today + 6) % 7) && n < to)
}
async function apply() {
  const s = await state(), list = await sites(), mode = (await get('mode')) || 'focus', plan = (await get('plan')) || {}
  const why = s.active ? 'focus' : mode === 'always' || (mode === 'schedule' && scheduled(plan)) ? mode : '', shorts = why || (await get('alwaysShorts'))
  const rules = []
  if (why && list.length) rules.push({ id: 1, priority: 1, action: { type: 'block' }, condition: { requestDomains: list, resourceTypes: ['main_frame'] } })
  if (shorts) rules.push({ id: 2, priority: 1, action: { type: 'block' }, condition: { urlFilter: '||youtube.com/shorts', resourceTypes: ['main_frame'] } })
  await api.declarativeNetRequest.updateDynamicRules({ removeRuleIds: [1, 2], addRules: rules })
  await set({ focus: s, block: { on: !!why, why, until: s.active ? s.until : 0 } })
  api.action.setBadgeText({ text: why ? 'ON' : '' })
  api.action.setBadgeBackgroundColor?.({ color: '#2E9E74' })
  if (s.until > Date.now()) api.alarms.create('end', { when: s.until + 500 })
  if (why) for (const t of await api.tabs.query({ active: true })) guard(t.id, t.url)
  return { ...s, why }
}
/** Swaps a blocked page for Bearing's own. The rules above already stopped it loading; this also covers pages open before, and YouTube moving to Shorts without a page load. */
async function guard(id, url) {
  if (!/^https?:/.test(url || '')) return
  const on = (await get('block'))?.on, short = /^https:\/\/(www\.|m\.)?youtube\.com\/shorts/.test(url)
  if ((on && match(host(url), await sites())) || (short && (on || (await get('alwaysShorts'))))) api.tabs.update(id, { url: api.runtime.getURL('blocked.html') + '#' + encodeURIComponent(url) }).catch(() => {})
}
api.tabs.onUpdated.addListener((id, ch) => { if (ch.url) guard(id, ch.url); if (ch.url || ch.status === 'complete') track() })

// ---- Time on distracting sites ----
// ponytail: counts time a distracting tab is in front of a focused browser window, idle or not; add the idle permission if that overcounts.
async function track() {
  const now = Date.now(), cur = await get('current'), list = await sites()
  if (cur) {
    const k = day(), t = (await get('time')) || {}
    t[k] = t[k] || {}; t[k][cur.site] = (t[k][cur.site] || 0) + Math.min(now - cur.since, 120000) / 1000   // at most 2 min per tick, so a sleeping laptop doesn't count
    for (const d of Object.keys(t).sort().slice(0, -30)) delete t[d]   // keep 30 days
    await set({ time: t })
  }
  const w = await api.windows.getLastFocused().catch(() => null)
  const [tab] = w?.focused ? await api.tabs.query({ active: true, windowId: w.id }) : []
  const site = tab && match(host(tab.url), list)
  await set({ current: site ? { site, since: now } : null })
}
api.tabs.onActivated.addListener(({ tabId }) => { track(); api.tabs.get(tabId).then(t => guard(tabId, t.url)).catch(() => {}) })
api.windows.onFocusChanged.addListener(track)

api.alarms.onAlarm.addListener(a => { apply(); if (a.name === 'tick') track() })
api.alarms.create('tick', { periodInMinutes: 1 })
api.runtime.onStartup.addListener(apply)
api.runtime.onInstalled.addListener(apply)
api.runtime.onMessage.addListener((m, from, reply) => {
  (async () => {
    if (m.web) await set({ webUntil: Math.min(+m.web.until || 0, Date.now() + 864e5), ...(m.web.sites?.length && { appSites: clean(m.web.sites) }) })
    if (from.tab && !from.url?.startsWith(api.runtime.getURL(''))) return reply(await apply())   // a page may only say when it is focusing
    if (m.start) await set({ manualUntil: Date.now() + m.start * 60000 })
    if (m.stop) await set({ manualUntil: 0 })
    if ('alwaysShorts' in m) await set({ alwaysShorts: m.alwaysShorts })
    if (m.sites) await set({ sites: clean(m.sites) })
    if (['focus', 'schedule', 'always'].includes(m.mode)) await set({ mode: m.mode })
    if (m.plan) await set({ plan: m.plan })
    reply(await apply())
  })()
  return true
})

// Right-click a page, link or selected text: the web app turns #add=<text> into a task for whoever is signed in there.
const menu = () => api.contextMenus.removeAll(() => api.contextMenus.create({ id: 'add', title: 'Add to Bearing', contexts: ['page', 'selection', 'link'] }))
api.runtime.onInstalled.addListener(menu); api.runtime.onStartup.addListener(menu)
api.contextMenus.onClicked.addListener((i, tab) => {
  const link = i.linkUrl || i.pageUrl || '', text = [i.selectionText?.trim().slice(0, 200) || (i.linkUrl ? '' : tab?.title), /^https?:/.test(link) && link.length < 280 ? link : ''].filter(Boolean).join(' ')
  if (text) api.tabs.create({ url: 'https://bearing-planner.vercel.app/app/#add=' + encodeURIComponent(text) })
})
