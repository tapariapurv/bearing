// Bearing Focus. Everything is event-driven: no content scripts, no page polling.
// Focus state comes from the Bearing Mac app (http://127.0.0.1:47321/focus, checked once a minute) or the popup's own timer.
const api = globalThis.browser ?? chrome
const DEFAULT_SITES = ['x.com', 'twitter.com', 'reddit.com', 'youtube.com', 'instagram.com', 'facebook.com', 'tiktok.com']
const get = async k => (await api.storage.local.get(k))[k]
const set = o => api.storage.local.set(o)
const day = () => new Date().toLocaleDateString('sv')   // yyyy-mm-dd
const host = u => { try { return new URL(u).hostname.replace(/^www\./, '') } catch { return '' } }
const match = (h, sites) => sites.find(d => h === d || h.endsWith('.' + d))

// ---- Focus state ----
async function state() {
  const manual = (await get('manualUntil')) || 0
  try {
    const r = await fetch('http://127.0.0.1:47321/focus', { signal: AbortSignal.timeout(1500), cache: 'no-store' })
    const s = await r.json()
    if (s.sites?.length) await set({ sites: s.sites })
    if (s.active) return { active: true, until: s.until || 0, from: 'Bearing' }
  } catch {}   // Bearing isn't running (or this is Windows): fall back to the popup timer
  return manual > Date.now() ? { active: true, until: manual, from: 'timer' } : { active: false }
}
async function apply() {
  const s = await state(), sites = (await get('sites')) || DEFAULT_SITES, shorts = s.active || (await get('alwaysShorts'))
  const rules = []
  if (s.active && sites.length) rules.push({ id: 1, priority: 1, action: { type: 'block' }, condition: { requestDomains: sites, resourceTypes: ['main_frame'] } })
  if (shorts) rules.push({ id: 2, priority: 1, action: { type: 'block' }, condition: { urlFilter: '||youtube.com/shorts', resourceTypes: ['main_frame'] } })
  await api.declarativeNetRequest.updateDynamicRules({ removeRuleIds: [1, 2], addRules: rules })
  await set({ focus: s })
  api.action.setBadgeText({ text: s.active ? 'ON' : '' })
  api.action.setBadgeBackgroundColor?.({ color: '#2E9E74' })
  if (s.until > Date.now()) api.alarms.create('end', { when: s.until + 500 })
  return s
}

// YouTube moves to Shorts without loading a page, so catch that URL change too.
api.tabs.onUpdated.addListener(async (id, ch) => {
  if (ch.url) {
    const s = await get('focus')
    if (/^https:\/\/(www\.|m\.)?youtube\.com\/shorts/.test(ch.url) && (s?.active || (await get('alwaysShorts')))) api.tabs.update(id, { url: api.runtime.getURL('blocked.html') })
  }
  if (ch.url || ch.status === 'complete') track()
})

// ---- Time on distracting sites ----
// ponytail: counts time a distracting tab is in front of a focused browser window, idle or not; add the idle permission if that overcounts.
async function track() {
  const now = Date.now(), cur = await get('current'), sites = (await get('sites')) || DEFAULT_SITES
  if (cur) {
    const k = day(), t = (await get('time')) || {}
    t[k] = t[k] || {}; t[k][cur.site] = (t[k][cur.site] || 0) + Math.min(now - cur.since, 120000) / 1000   // at most 2 min per tick, so a sleeping laptop doesn't count
    for (const d of Object.keys(t).sort().slice(0, -30)) delete t[d]   // keep 30 days
    await set({ time: t })
  }
  const w = await api.windows.getLastFocused().catch(() => null)
  const [tab] = w?.focused ? await api.tabs.query({ active: true, windowId: w.id }) : []
  const site = tab && match(host(tab.url), sites)
  await set({ current: site ? { site, since: now } : null })
}
api.tabs.onActivated.addListener(track)
api.windows.onFocusChanged.addListener(track)

api.alarms.onAlarm.addListener(a => { apply(); if (a.name === 'tick') track() })
api.alarms.create('tick', { periodInMinutes: 1 })
api.runtime.onStartup.addListener(apply)
api.runtime.onInstalled.addListener(apply)
api.runtime.onMessage.addListener((m, _, reply) => {
  (async () => {
    if (m.start) await set({ manualUntil: Date.now() + m.start * 60000 })
    if (m.stop) await set({ manualUntil: 0 })
    if ('alwaysShorts' in m) await set({ alwaysShorts: m.alwaysShorts })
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
