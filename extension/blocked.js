const api = globalThis.browser ?? chrome, $ = id => document.getElementById(id)
let url = null; try { const u = new URL(decodeURIComponent(location.hash.slice(1))); if (/^https?:$/.test(u.protocol)) url = u } catch {}
async function draw() {
  const { block = {} } = await api.storage.local.get('block'), name = url?.hostname.replace(/^www\./, '') || 'This page', left = Math.ceil((block.until - Date.now()) / 60000)
  $('h').textContent = block.on ? 'Back to focus' : 'You\'re done'
  $('p').textContent = !block.on ? `${name} is open again.` : left > 0 ? `${name} is blocked for ${left} more minute${left === 1 ? '' : 's'}.` : block.why === 'always' ? `${name} is on your always-blocked list.` : block.why === 'schedule' ? `${name} is blocked during your scheduled hours.` : `${name} is blocked while you focus.`
  $('go').hidden = block.on || !url; if (url) $('go').href = url.href
}
draw(); api.storage.onChanged.addListener(draw); setInterval(draw, 20000)
