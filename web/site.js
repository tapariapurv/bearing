const $ = id => document.getElementById(id), all = (s, p = document) => [...p.querySelectorAll(s)], NS = 'http://www.w3.org/2000/svg'
const svg = (t, a = {}, p) => { const n = document.createElementNS(NS, t); for (const k in a) n.setAttribute(k, a[k]); p?.append(n); return n }
const tag = (t, c, x) => { const n = document.createElement(t); if (c) n.className = c; if (x !== undefined) n.textContent = x; return n }
const still = matchMedia('(prefers-reduced-motion:reduce)').matches, wait = ms => new Promise(r => setTimeout(r, still ? 0 : ms)), again = n => { n.style.animation = 'none'; n.offsetWidth; n.style.animation = '' }
const mmss = s => `${Math.floor(s / 60)}:${String(Math.floor(s) % 60).padStart(2, '0')}`

// ---- Which device is this? ----
const ua = navigator.userAgent, os = /Android/.test(ua) ? 'android' : /iPhone|iPad/.test(ua) || (/Mac/.test(ua) && navigator.maxTouchPoints > 1) ? 'ios' : /Windows/.test(ua) ? 'windows' : /Mac/.test(ua) ? 'mac' : /Linux x86_64/.test(ua) ? 'linux' : 'web'
document.querySelector(`[data-os=${os}]`)?.classList.add('you')
const label = { mac: 'Download for Mac', windows: 'Download for Windows', android: 'Download for Android', linux: 'Download for Linux' }[os]
if (label) all('[data-get]').forEach(a => { a.href = `/api/e?e=download&os=${os}&src=${a.dataset.get}`; a.textContent = a.dataset.get === 'nav' ? 'Download' : label })
if (os === 'mac') all('[data-mac]').forEach(p => { p.hidden = false })

// ---- Reveal once, and know what is on screen ----
const seen = (n, f, o = { rootMargin: '0px 0px -12% 0px' }) => { const w = new IntersectionObserver(([e]) => { if (e.isIntersecting) { w.disconnect(); f() } }, o); w.observe(n) }
all('.rise').forEach(n => seen(n, () => n.classList.add('in')))
const live = new Set(), watch = new IntersectionObserver(es => es.forEach(e => e.isIntersecting ? live.add(e.target.id) : live.delete(e.target.id)))
;['top', 'app', 'led', 'flip', 'field', 'r-focus'].forEach(i => watch.observe(i === 'top' ? document.querySelector('.hero') : $(i)))

const nav = document.querySelector('.nav'), paper = $('day')
const bar = () => { const p = paper.getBoundingClientRect(); nav.classList.toggle('stuck', scrollY > 30); nav.classList.toggle('lite', p.top < 20 && p.bottom > 76) }
addEventListener('scroll', bar, { passive: true }); bar()

// ---- Every compass on the page points at the pointer ----
let aim = null; const P = { x: innerWidth * .7, y: innerHeight * .2 }
if (!still) { addEventListener('pointermove', e => { if (e.pointerType === 'mouse') aim = [e.clientX, e.clientY] }, { passive: true }); document.documentElement.addEventListener('pointerleave', () => aim = null) }
const heading = n => { const r = n.getBoundingClientRect(); return Math.atan2(P.x - r.left - r.width / 2, r.top + r.height / 2 - P.y) }
const heroNeedle = document.querySelector('h1 [data-needle]'), hero = document.querySelector('.hero')
function frame(t) {
  const g = aim || [innerWidth * (.5 + .36 * Math.sin(t / 2300)), innerHeight * (.4 + .3 * Math.cos(t / 3100))]; P.x += (g[0] - P.x) * .09; P.y += (g[1] - P.y) * .09
  if (hero.getBoundingClientRect().bottom > 0) { heroNeedle.setAttribute('transform', `rotate(${heading(heroNeedle.ownerSVGElement) * 57.3} 50 50)`); beam(P.x / innerWidth) }
  if (live.has('led')) led(t); if (live.has('field')) field(); if (!still) requestAnimationFrame(frame)
}
function beam(f) { const w = $('app').offsetWidth, x = w * (w < 700 ? 1.01 : .955) + w * f * .03; $('beam').style.transform = $('spill').style.transform = `translateX(${x}px)` }
function field() {
  const c = $('field'), d = Math.min(devicePixelRatio, 2), w = c.clientWidth, h = c.clientHeight; if (c.width !== w * d || c.height !== h * d) { c.width = w * d; c.height = h * d }
  const g = c.getContext('2d'), r = c.getBoundingClientRect(), S = w < 700 ? 46 : 62, nx = Math.ceil(w / S), ny = Math.ceil(h / S), ox = (w - nx * S) / 2 + S / 2, oy = (h - ny * S) / 2 + S / 2, px = P.x - r.left, py = P.y - r.top; g.setTransform(d, 0, 0, d, 0, 0); g.clearRect(0, 0, w, h)
  for (let i = 0; i < nx; i++) for (let j = 0; j < ny; j++) {
    const x = ox + i * S, y = oy + j * S, m = Math.hypot((x - w / 2) / Math.min(w * .52, 640), (y - h / 2) / (h * .4)); if (m < .8) continue
    const near = Math.max(0, 1 - Math.hypot(px - x, py - y) / 340), L = S * (.3 + near * .1); g.save(); g.translate(x, y); g.rotate(Math.atan2(px - x, y - py)); g.globalAlpha = Math.min(1, (m - .8) * 3) * (.42 + near * .58)
    for (const [k, col] of [[-1, '#FF6A5C'], [1, near > .35 ? '#8CE0B8' : '#5E6A64']]) { g.fillStyle = col; g.beginPath(); g.moveTo(0, k * L); g.lineTo(L * .26, 0); g.lineTo(-L * .26, 0); g.fill() } g.restore()
  }
}

// ---- One timer, shown in the app and on the panel ----
const T = { len: 1500, at: 0, t0: 0, mode: 'compass' }; let beat
const spent = () => T.at + (T.t0 ? (Date.now() - T.t0) / 1000 : 0)
function show() {
  const s = spent(), left = T.len - s, on = !!T.t0; T.text = mmss(left > 0 ? Math.ceil(left) : s); T.part = Math.min(1, s / T.len)
  all('[data-time]').forEach(n => n.textContent = T.text); $('arc').setAttribute('stroke-dasharray', `${T.part * 100} 101`)
  all('[data-toggle]').forEach(n => n.textContent = !on ? (s ? 'Carry on' : 'Start focus') : left > 0 ? 'Pause' : "You've started. Stop here?")
  all('#lens button').forEach(b => b.setAttribute('aria-pressed', b.dataset.m * 60 === T.len)); const m = T.len / 60; $('mins').textContent = `${m} min`; $('knob').style.setProperty('--r', `${-135 + (m - 5) / 85 * 270}deg`); $('knob').setAttribute('aria-valuenow', m)
  all('.key').forEach(k => k.setAttribute('aria-pressed', k.dataset.key === 'compass' ? T.mode === 'compass' : on && T.mode === k.dataset.key)); const f = document.querySelector('[data-key=focus]'); f.textContent = on && T.mode === 'focus' ? 'Pause focus' : 'Start focus'
}
function run(on) { T.at = spent(); T.t0 = on ? Date.now() : 0; clearInterval(beat); if (on) beat = setInterval(show, 250); show() }
function length(m) { m = Math.max(5, Math.min(90, Math.round(m / 5) * 5)); T.at = 0; T.t0 &&= Date.now(); T.len = m * 60; if (T.mode === 'compass') T.mode = 'focus'; if (T.mode === 'five' && m !== 5) T.mode = 'focus'; show() }
all('[data-toggle]').forEach(b => b.onclick = () => { if (T.mode === 'compass') T.mode = 'focus'; run(!T.t0) }); all('#lens button').forEach(b => b.onclick = () => length(+b.dataset.m))
const five = () => { T.mode = 'five'; length(5); run(true) }
$('five').onclick = () => { five(); tab('focus') }
$('keys').onclick = e => { const k = e.target.closest('button')?.dataset.key; if (!k) return; if (k === 'compass') { T.mode = k; show() } else if (k === 'five') T.t0 && T.mode === 'five' ? run(false) : five(); else { const same = T.mode === 'focus'; if (T.mode === 'five') { T.len = 1500; T.at = 0; T.t0 = 0 } T.mode = 'focus'; run(!(same && T.t0)) } if (still) led(0) }
{ const k = $('knob'); let last
  const ang = e => { const r = k.getBoundingClientRect(); return Math.atan2(e.clientX - r.left - r.width / 2, r.top + r.height / 2 - e.clientY) * 57.3 }
  k.onpointerdown = e => { k.setPointerCapture(e.pointerId); last = ang(e); let v = T.len / 60; k.onpointermove = m => { let a = ang(m), d = a - last; if (d > 180) d -= 360; if (d < -180) d += 360; last = a; v = Math.max(5, Math.min(90, v + d / 270 * 85)); if (Math.round(v / 5) * 300 !== T.len) length(v) } }
  k.onpointerup = k.onpointercancel = () => k.onpointermove = null
  k.onkeydown = e => { const d = { ArrowUp: 5, ArrowRight: 5, ArrowDown: -5, ArrowLeft: -5, Home: -90, End: 90 }[e.key]; if (d) { e.preventDefault(); length(T.len / 60 + d); if (still) led(0) } } }

// ---- Dot display ----
const FONT = { 0: '01110100011001110101110011000101110', 1: '00100011000010000100001000010001110', 2: '01110100010000100110010001000011111', 3: '11111000100010000010000011000101110', 4: '00010001100101010010111110001000010', 5: '11111100001111000001000011000101110', 6: '00110010001000011110100011000101110', 7: '11111000010001000100010000100001000', 8: '01110100011000101110100011000101110', 9: '01110100011000101111000010001001100' }
function led(t) {
  const c = $('led'), g = c.getContext('2d'), W = 41, H = 35, D = c.width / W, px = new Map(), set = (x, y, k) => px.set(Math.round(x) + ',' + Math.round(y), k); g.clearRect(0, 0, c.width, c.height)
  if (T.mode === 'compass') {
    const a = still ? .6 : heading(c); for (let i = 0; i < 120; i++) { const b = i / 120 * 6.283; set(20 + Math.sin(b) * 16, 17 - Math.cos(b) * 16, '#4E7F68') } for (let i = 0; i < 4; i++) for (const r of [13, 14]) set(20 + Math.sin(i * 1.5708) * r, 17 - Math.cos(i * 1.5708) * r, '#F3F6F4')
    for (let r = -10.5; r <= 10.5; r += .4) for (let s = -(1 - Math.abs(r) / 11) * 2.6; s <= (1 - Math.abs(r) / 11) * 2.6 + .01; s += .4) set(20 + Math.sin(a) * r + Math.cos(a) * s, 17 - Math.cos(a) * r + Math.sin(a) * s, r > 0 ? '#FF6A5C' : '#8CE0B8')
  } else {
    const s = T.text, w = [...s].reduce((n, k) => n + (k === ':' ? 3 : 7), -1); let x = Math.round((W - w) / 2)
    for (const k of s) { if (k === ':') { if (!T.t0 || still || Date.now() % 1000 < 600) for (const y of [14, 17]) set(x, y, '#F3F6F4'); x += 3; continue } [...FONT[k]].forEach((b, i) => { if (b === '1') set(x + i % 5, 12 + Math.floor(i / 5), '#8CE0B8') }); x += 7 }
    for (let i = 0; i < 31; i++) for (const y of [25, 26]) set(5 + i, y, i / 31 < T.part ? '#FF6A5C' : '#3A2624')
    if (T.t0) { const p = still ? 0 : t / 260; for (let i = 0; i < 31; i++) set(5 + i, 5 + Math.sin(i / 2.6 + p) * 1.8, '#82C6FF') }
  }
  for (let i = 0; i < W; i++) for (let j = 0; j < H; j++) { g.fillStyle = px.get(i + ',' + j) || '#1A1E1C'; g.beginPath(); g.arc((i + .5) * D, (j + .5) * D, D * .39, 0, 7); g.fill() }
}

// ---- Panel: list, shutters, clock ----
const PRINTS = [['Outline chapter 7', 'Easy run', 'Call mom'], ['Go outside', 'Eat something good', 'Do nothing for a bit']]; let printed = 0
function print() { const p = $('paper'); p.className = 'paper'; p.replaceChildren(...PRINTS[printed++ % 2].map(t => { const b = tag('button', '', t); b.setAttribute('role', 'checkbox'); b.setAttribute('aria-checked', false); b.onclick = async () => { b.setAttribute('aria-checked', b.getAttribute('aria-checked') !== 'true'); if (all('[aria-checked=false]', p).length || p.busy) return; p.busy = true; await wait(550); p.classList.add('gone'); await wait(380); p.busy = false; print() }; return b })); again(p) }
print()
$('sw').onclick = () => { const on = $('sw').getAttribute('aria-checked') !== 'true'; $('sw').setAttribute('aria-checked', on); $('block').classList.toggle('shut', on); $('blk-t').textContent = on ? 'Closed until you finish.' : 'Open for business. Flip the switch.' }
{ const f = $('flip'), cells = []; for (let i = 0; i < 8; i++) { if (i === 2 || i === 5) f.append(tag('s')); else { const b = tag('b'); b.append(tag('span')); f.append(b); cells.push(b) } }
  const clock = () => { const d = new Date(), s = d.toTimeString().slice(0, 8).replace(/:/g, ''), h = d.getHours(); cells.forEach((b, i) => { const n = b.firstChild; if (n.textContent !== s[i]) { n.textContent = s[i]; b.classList.remove('t'); b.offsetWidth; b.classList.add('t') } }); $('next').textContent = h < 8 ? 'Next: plan your day at 8:00' : h < 21 ? 'Next: look back at 21:00' : 'Next: plan tomorrow at 8:00' }
  clock(); setInterval(() => live.has('flip') && clock(), 1000) }

// ---- The live app ----
const TABS = all('.tabs button'), tab = k => { TABS.forEach(b => { const on = b.id === 'tab-' + k; b.setAttribute('aria-selected', on); b.tabIndex = on ? 0 : -1; $('v-' + b.id.slice(4)).classList.toggle('on', on) }); touched = true }
let touched = false
TABS.forEach((b, i) => { b.onclick = () => tab(b.id.slice(4)); b.onkeydown = e => { const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (d) { const n = TABS[(i + d + TABS.length) % TABS.length]; n.focus(); n.click() } } })
const H0 = 9, H1 = 21, PX = 39, C = { book: '#82C6FF', run: '#8CE0B8', news: '#F78D7A', family: '#F1C069' }, hour = h => `${Math.floor(h)}:${h % 1 ? '30' : '00'}`
let tasks = [['Draft the newsletter', 'news'], ['Easy run', 'run'], ['Write lab report', 'book'], ['Pay bills', 'family']].map(([t, c]) => ({ t, c })), blocks = [{ t: 'Outline chapter 7', c: 'book', h: 9 }, { t: 'Lunch with Sam', c: 'family', h: 12 }]
const point = b => { $('needle').style.transform = `rotate(${b.h % 12 * 30}deg)`; $('when').textContent = hour(b.h); $('what').textContent = b.t }
$('needle').style.cssText = 'transform-origin:50px 50px;transition:transform .7s cubic-bezier(.77,0,.175,1)'
const free = h => h >= H0 && h + 1 <= H1 && !blocks.some(b => Math.abs(b.h - h) < 1), nextFree = from => Array.from({ length: (H1 - H0) * 2 }, (_, i) => H0 + i / 2).filter(free).sort((a, b) => Math.abs(a - from) - Math.abs(b - from))[0] ?? null
function draw(fresh) {
  $('daycol').replaceChildren(...Array.from({ length: H1 - H0 }, (_, i) => { const n = tag('div', 'hr', `${H0 + i}:00`); n.style.top = i * PX + 'px'; return n }), ...blocks.map(b => { const n = tag('button', 'blk' + (b === fresh ? ' new' : ''), b.t); n.style.cssText = `--c:${C[b.c]};top:${(b.h - H0) * PX + 7}px`; n.append(tag('small', '', `${hour(b.h)} to ${hour(b.h + 1)}`)); n.onclick = () => point(b); n.onpointerdown = e => drag(e, n, b); return n }))
  $('tasks').replaceChildren(...tasks.map(k => { const n = tag('button', 'task', k.t); n.style.setProperty('--c', C[k.c]); n.onclick = () => n.moved || place(k, null); n.onpointerdown = e => drag(e, n, k); return n }), ...(tasks.length ? [] : [tag('p', 'hint', 'All planned. Type another one.')]))
  $('pct').textContent = `${blocks.length}h planned`
}
function place(k, h) { const old = blocks.includes(k) ? k.h : null; const ask = h; blocks = blocks.filter(b => b !== k); h = h !== null && free(h) ? h : old ?? nextFree(h ?? H0); if (h === null) { tasks.includes(k) || tasks.unshift(k); draw(); chips(['That day is full']); return } chips(ask !== null && h !== ask ? [`No room at ${hour(ask)}, so it's at ${hour(h)}`] : parse($('say').value).chips); tasks = tasks.filter(x => x !== k); k.h = h; blocks.push(k); draw(k); point(k) }
// Mouse and pen drag; a finger taps, so the page still scrolls.
function drag(e, n, k) {
  if (e.button || e.pointerType === 'touch') return; const r = n.getBoundingClientRect(), dx = e.clientX - r.left, dy = e.clientY - r.top, x0 = e.clientX, y0 = e.clientY; n.moved = false; n.setPointerCapture(e.pointerId); let ghost
  const at = v => { const q = $('daycol').getBoundingClientRect(); return v.clientX > q.left - 20 && v.clientX < q.right + 20 && v.clientY > q.top - 20 && v.clientY < q.bottom + 20 ? Math.min(H1 - 1, Math.max(H0, H0 + Math.round((v.clientY - dy - q.top) / PX * 2) / 2)) : null }
  n.onpointermove = v => { if (!n.moved && Math.hypot(v.clientX - x0, v.clientY - y0) < 5) return; if (!n.moved) { n.moved = true; n.style.width = r.width + 'px'; n.style.right = 'auto'; n.classList.remove('new'); n.classList.add('lift') } n.style.left = v.clientX - dx + 'px'; n.style.top = v.clientY - dy + 'px'; const h = at(v); ghost?.remove(); if (h !== null) { ghost = tag('div', 'ghost'); ghost.style.top = (h - H0) * PX + 7 + 'px'; $('daycol').append(ghost); $('needle').style.transform = `rotate(${h % 12 * 30}deg)` } }
  n.onpointerup = n.onpointercancel = v => { n.onpointermove = n.onpointerup = n.onpointercancel = null; if (!n.moved) return; const h = v.type === 'pointerup' ? at(v) : null; h === null ? (draw(), point(blocks.at(-1))) : place(k, h) }
}
// A taste of the real parser: time, priority and #project.
function parse(s) {
  const out = { t: s, chips: [] }, cut = (re, f) => { const m = out.t.match(re); if (m) { f(m); out.t = out.t.replace(m[0], ' ') } }
  cut(/(?:\bat )?\b(\d{1,2})(?::(\d\d))?\s?(am|pm)\b|\bat (\d{1,2})(?::(\d\d))?\b/i, m => { let h = +(m[1] || m[4]) % 12; const mer = (m[3] || '').toLowerCase(); if (mer === 'pm' || (!mer && h < 7)) h += 12; if (!mer && +(m[1] || m[4]) === 12) h = 12; out.h = h + (+(m[2] || m[5] || 0) >= 30 ? .5 : 0); out.chips.push(hour(out.h)) })
  cut(/\bp([1-4])\b|\burgent\b/i, m => out.chips.push(`Priority ${m[1] || 1}`)); cut(/#(\w+)/, m => { out.chips.push(m[1][0].toUpperCase() + m[1].slice(1)); out.c = Object.keys(C).find(k => k.startsWith(m[1].toLowerCase())) })
  out.t = out.t.replace(/\s+/g, ' ').trim(); return out
}
let shown = ''; const chips = l => { if (l.join() !== shown) { shown = l.join(); $('chips').replaceChildren(...l.map(c => tag('span', 'chip', c))) } }
$('say').oninput = () => chips(parse($('say').value).chips)
$('add').onsubmit = e => { e.preventDefault(); const p = parse($('say').value); if (!p.t) return $('say').focus(); const k = { t: p.t[0].toUpperCase() + p.t.slice(1), c: p.c || 'run' }; $('say').value = ''; chips([]); if (p.h !== undefined) place(k, p.h); else { tasks.unshift(k); draw() } }
draw(); point(blocks[0]); if (matchMedia('(pointer:coarse)').matches) $('listh').textContent = 'Tap to put it on your day'
// The app shows itself once, until you touch it.
;['pointerdown', 'focusin'].forEach(t => $('app').addEventListener(t, () => { touched = true; if (demo) { demo = false; $('say').value = ''; chips([]) } }))
let demo = false
if (!still) seen($('daycol'), async () => { await wait(1100); demo = !touched; for (const c of 'Call mom at 4pm #family') { if (touched) return; $('say').value += c; $('say').oninput(); await wait(48) } await wait(650); demo = false; if (!touched) $('add').requestSubmit(); await wait(1500); if (!touched) place(tasks[1], 10.5) }, { threshold: .15 })
$('weekgrid').innerHTML = [[0, 0, 2, 'Write', 'book'], [0, 3, 1, 'Lunch', 'family'], [1, 0, 2, 'Write', 'book'], [1, 5, 1, 'Easy run', 'run'], [2, 1, 2, 'Lab 4', 'book'], [2, 4, 1, 'Ideas', 'news'], [3, 0, 2, 'Write', 'book'], [3, 5, 2, 'Newsletter', 'news'], [4, 1, 1, 'Review', 'family'], [4, 3, 1, 'Long run', 'run'], [4, 6, 2, 'Friends', 'family']].map(([x, y, h, t, c], n) => `<i style="--x:${x};--y:${y};--h:${h};--n:${n};--c:${C[c]}">${t}</i>`).join('')
$('bars').innerHTML = [['Mon', 62, 'book', '1h 50m'], ['Tue', 86, 'book', '2h 30m'], ['Wed', 34, 'run', '1h'], ['Thu', 100, 'book', '2h 55m'], ['Fri', 55, 'news', '1h 35m'], ['Sat', 42, 'run', '1h 10m'], ['Sun', 24, 'family', '40m']].map(([d, v, c, t], n) => `<button type="button" tabindex="-1" style="--v:${v};--c:${C[c]};--n:${n}"><em>${t}</em><i></i>${d}</button>`).join('')
const QA = { "What's slipping?": "The newsletter. It has no time on your calendar, and you've missed it three weeks running. Thursday 2 to 4 is free.", 'When do I focus best?': 'Before 11 in the morning. Keep those hours free of meetings and the book stays ahead of pace.', 'What should I drop?': 'One of your four goals. Three or fewer tend to get done. Which could wait until next season?' }
const typing = p => { const n = tag('div', 'msg typing'); n.append(tag('i'), tag('i'), tag('i')); p.append(n); return n }
$('asks').append(...Object.entries(QA).map(([q, a]) => { const b = tag('button', '', q); b.onclick = async () => { b.disabled = true; const l = $('log'), down = () => l.scrollTop = 1e6; l.append(tag('div', 'msg me', q)); const w = typing(l); down(); await wait(900); w.replaceWith(tag('div', 'msg', a)); down() }; return b }))

// ---- White rows ----
$('cal').innerHTML = [[0, 0, 2, 'Write', 'book', 'new'], [0, 3, 1, 'Email', 'family', 'rm'], [1, 1, 1, 'Class', 'family', ''], [1, 4, 1, 'Easy run', 'run', 'mv', 2, 0], [2, 2, 2, 'Lab 4', 'book', ''], [3, 0, 2, 'Write', 'book', 'new'], [3, 4, 2, 'News-letter', 'news', 'new'], [4, 1, 2, 'Class', 'family', '']].map(([x, y, h, t, c, k, a, b], n) => `<i class="${k}" style="--x:${x};--y:${y};--h:${h};--x2:${a};--y2:${b};--n:${n};--c:${{ book: '#38A3DB', run: '#2E9E74', news: '#E5604D', family: '#E0A030' }[c]}"><span>${t.replace('-', '&shy;')}</span></i>`).join('')
const plan = on => { $('r-week').classList.toggle('planned', on); $('plan-t').textContent = on ? 'I gave your mornings to the book, moved your run before work, and dropped the email block you keep skipping.' : 'Your week as it was. Want me to try again?'; $('plan-n').textContent = on ? '3 added, 1 moved, 1 removed' : 'Nothing changed'; $('plan-b').textContent = on ? 'Undo' : 'Plan my week' }
plan(false); $('plan-t').textContent = 'Three goals, one crowded week. Let me look.'; $('plan-b').onclick = () => plan(!$('r-week').classList.contains('planned')); seen($('cal'), () => setTimeout(() => plan(true), still ? 0 : 900), { threshold: .6 })
{ let s = 1030; setInterval(() => live.has('r-focus') && ($('run').textContent = mmss(++s)), 1000) }
$('dock').onclick = e => { const b = e.target.closest('button'); if (!b) return; $('toast').textContent = b.dataset.ok || `${b.dataset.n} is closed until your session ends.`; if (!b.dataset.ok) { const n = b.firstChild; n.classList.remove('no'); n.offsetWidth; n.classList.add('no') } }
{ const G = $('goal'), X = w => 26 + w * 39.500, Y = v => 218 - v * 2, line = a => a.map((v, i) => `${i ? 'L' : 'M'}${X(v[0]).toFixed(1)} ${Y(v[1]).toFixed(1)}`).join('')
  for (const [y, h, f, t] of [[18, 66, '#E4F5EC', 'On track'], [84, 67, '#FDF3DC', 'Adjust'], [151, 67, '#FCE8E5', 'Off track']]) { svg('rect', { x: 26, y, width: 474, height: h, fill: f }, G); svg('text', { x: 36, y: y + (t === 'Adjust' ? 57 : 20) }, G).textContent = t }
  for (let w = 1; w <= 12; w++) if (w % 2) svg('text', { x: X(w), y: 242, 'text-anchor': 'middle' }, G).textContent = 'w' + w
  const book = [50, 55, 52, 63, 68, 72, 78, 80], news = [60, 62, 55, 52, 44, 36, 30, 26], real = a => a.map((v, i) => [i + .5, v]); let end = 6
  svg('path', { d: `M${X(7.5)} 18V218`, stroke: '#101412', 'stroke-dasharray': '3 5', 'stroke-width': 1.5 }, G)
  svg('path', { d: line(real(book)), stroke: '#2E9E74', class: 'ln draw', pathLength: 1 }, G); svg('path', { d: line(real(news)), stroke: '#E5484D', class: 'ln draw', pathLength: 1 }, G)
  svg('path', { d: line([[7.5, 80], [12, 95]]), stroke: '#2E9E74', class: 'ln', 'stroke-dasharray': '2 9' }, G); const f = svg('path', { stroke: '#E5484D', class: 'ln', 'stroke-dasharray': '2 9' }, G), cast = v => f.setAttribute('d', line([[7.5, 26], [9.5, 26 + (v - 26) * .5], [12, v]])); cast(end)
  const bar = svg('path', { stroke: '#101412', 'stroke-width': 1.500, opacity: 0 }, G), d1 = svg('circle', { r: 6, fill: '#2E9E74', opacity: 0 }, G), d2 = svg('circle', { r: 6, fill: '#E5484D', opacity: 0 }, G), vis = o => [bar, d1, d2].forEach(n => n.setAttribute('opacity', o))
  G.onpointermove = e => { const r = G.getBoundingClientRect(), i = Math.max(0, Math.min(7, Math.round(((e.clientX - r.left) / r.width * 520 - 26) / 39.5 - .5))); bar.setAttribute('d', `M${X(i + .5)} 18V218`); for (const [n, a] of [[d1, book], [d2, news]]) { n.setAttribute('cx', X(i + .5)); n.setAttribute('cy', Y(a[i])) } vis(1); $('scrub').textContent = `Week ${i + 1}: book ${book[i]}%, newsletter ${news[i]}%` }
  G.onpointerleave = () => { vis(0); $('scrub').textContent = '32 days left' }
  $('goal-b').onclick = () => { const up = end < 50, a = end, b = up ? 74 : 6, t0 = performance.now(); end = b; $('goal-t').textContent = up ? 'Done. Two hours every Thursday puts the newsletter back on track by week 12.' : "The newsletter has no time on your calendar, and you've missed it three weeks running."; $('goal-n').textContent = up ? 'Newsletter, Thursday 2 to 4' : 'Thursday, 2 to 4 is free'; $('goal-b').textContent = up ? 'Undo' : 'Give it Thursday'
    const go = t => { const p = still ? 1 : Math.min(1, Math.max(0, (t - t0) / 800)); cast(a + (b - a) * (1 - (1 - p) ** 4)); if (p < 1 && end === b) requestAnimationFrame(go) }; go(t0) } }
// Life wheel
{ const LIFE = ['Work', 'Money', 'Learning', 'Body', 'Mind', 'Rest', 'Partner', 'Family', 'Friends', 'Joy'], val = [8, 6, 8, 7, 7, 5, 8, 7, 4, 8], old = [6, 5, 6, 4, 5, 4, 7, 6, 5, 6], W = $('wheel'), R = 160, xy = (i, v) => { const a = i / 10 * 2 * Math.PI - Math.PI / 2; return [220 + Math.cos(a) * R * v, 210 + Math.sin(a) * R * v] }, poly = f => LIFE.map((_, i) => xy(i, f(i)).join()).join(' ')
  for (const v of [.25, .5, .75, 1]) svg('polygon', { points: poly(() => v), fill: 'none', stroke: '#C3CFC8' }, W); svg('polygon', { points: poly(i => old[i] / 10), fill: 'none', stroke: '#76877D', 'stroke-width': 2, 'stroke-dasharray': '5 5' }, W)
  let k = still ? 1 : 0; const area = svg('polygon', { fill: 'rgba(46,158,116,.26)', stroke: '#1F7A58', 'stroke-width': 3, 'stroke-linejoin': 'round' }, W), txt = LIFE.map((l, i) => { const [x, y] = xy(i, 1.09), s = Math.round((x - 220) / 70), n = svg('text', { x, y: y + (y - 210) / 22 + 5, 'text-anchor': s > 0 ? 'start' : s < 0 ? 'end' : 'middle' }, W); n.textContent = l; return n })
  const knobs = LIFE.map((l, i) => { const n = svg('circle', { r: 12, class: 'pt', fill: '#1F7A58', stroke: '#fff', 'stroke-width': 3, tabindex: 0, role: 'slider', 'aria-label': l, 'aria-valuemin': 0, 'aria-valuemax': 10 }, W), set = v => { k = 1; val[i] = Math.min(10, Math.max(0, Math.round(v))); wheel() }
    n.onpointerdown = e => { n.setPointerCapture(e.pointerId); n.onpointermove = m => { const b = W.getBoundingClientRect(), s = 440 / b.width, [ux, uy] = xy(i, 1); set((((m.clientX - b.left) * s - 220) * (ux - 220) + ((m.clientY - b.top) * s - 210) * (uy - 210)) / (R * R) * 10) } }; n.onpointerup = n.onpointercancel = () => n.onpointermove = null
    n.onkeydown = e => { const d = { ArrowUp: 1, ArrowRight: 1, ArrowDown: -1, ArrowLeft: -1 }[e.key]; if (d) { e.preventDefault(); set(val[i] + d) } }; return n })
  const wheel = () => { area.setAttribute('points', poly(i => val[i] / 10 * k)); knobs.forEach((n, i) => { const [x, y] = xy(i, val[i] / 10 * k); n.setAttribute('cx', x); n.setAttribute('cy', y); n.setAttribute('aria-valuenow', val[i]) }); const low = LIFE.map((l, i) => [l, val[i]]).filter(x => x[1] < 8).sort((a, b) => a[1] - b[1]).slice(0, 3).map(x => x[0]); txt.forEach((n, i) => n.setAttribute('class', low.includes(LIFE[i]) ? 'low' : '')); $('low').textContent = low.length ? `Give a little attention to ${low.length > 1 ? low.slice(0, -1).join(', ') + ' and ' + low.at(-1) : low[0]} next.` : 'Everything is in good shape. Enjoy it.' }
  wheel(); if (!still) seen(W, () => { const t0 = performance.now(), go = t => { if (k === 1) return; k = Math.min(1, 1 - (1 - Math.min(1, Math.max(0, (t - t0) / 1000))) ** 4); wheel(); requestAnimationFrame(go) }; requestAnimationFrame(go) }, { threshold: .4 }) }

// ---- Make it yours ----
const pick = (box, names, f) => { const bs = names.map((n, i) => { const b = tag('button', '', n); b.onclick = () => { bs.forEach((x, j) => x.setAttribute('aria-pressed', i === j)); f(i) }; return b }); box.append(...bs); bs[0].click(); return bs }
const press = (c, on, f) => { const b = tag('button', c); b.setAttribute('aria-pressed', on); b.onclick = () => { on = !on; b.setAttribute('aria-pressed', on); f(on) }; return b }
{ const P = $('view-p'), work = [['Lab report', 0], ['Read chapter 2', 0], ['Essay outline', 1]], steps = [['Collect the data', true], ['Draw the graph', false], ['Write it up', false]], days = [1, 1, 0, 1, 1, 1, 0].map(Boolean)
  const board = on => { const g = tag('div', 'cols3'); ['To do', 'Doing', 'Done'].forEach((n, c) => { const d = tag('div'); d.append(tag('small', '', n)); work.forEach(w => { if (w[1] !== c) return; const b = tag('button', 'kard', w[0]); b.ariaLabel = `${w[0]}, ${n}. Move on.`; b.onclick = () => { w[1] = (c + 1) % 3; board(w) }; d.append(b); if (w === on) setTimeout(() => b.focus({ preventScroll: true })) }); g.append(d) }); P.replaceChildren(g, tag('small', '', 'Tap a card to move it on.')) }
  const habits = () => { const g = tag('div', 'hab'), n = tag('small'), say = () => { n.textContent = `${days.filter(Boolean).length} of 7 days this week` }; g.append(tag('span'), ...'MTWTFSS'.split('').map(d => tag('em', '', d)), tag('span', '', 'Read 20 min')); days.forEach((v, i) => { const b = press('', v, on => { days[i] = on; say() }); b.ariaLabel = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][i]; g.append(b) }); say(); P.replaceChildren(g, n) }
  const subs = () => { const n = tag('small'), say = () => { n.textContent = `Lab report, ${steps.filter(x => x[1]).length} of 3 done` }; say(); P.replaceChildren(n, ...steps.map(x => { const b = press('step', x[1], on => { x[1] = on; say() }); b.append(tag('i'), tag('span', '', x[0])); return b })) }
  pick($('view-b'), ['Board', 'Habits', 'Sub-tasks'], i => [board, habits, subs][i]()) }
{ const L = [['en', 'English', "Today's one thing", 'All tasks', 'Start focus'], ['es', 'Español', 'Lo único de hoy', 'Todas las tareas', 'Empezar'], ['fr', 'Français', 'La priorité du jour', 'Toutes les tâches', 'Commencer'], ['de', 'Deutsch', 'Das Eine für heute', 'Alle Aufgaben', 'Fokus starten'], ['hi', 'हिन्दी', 'आज की एक बात', 'सभी कार्य', 'फ़ोकस शुरू करें']], P = $('lang-p')
  const bs = pick($('lang-b'), L.map(l => l[1]), i => { P.lang = L[i][0]; P.replaceChildren(...L[i].slice(2).map((x, j) => { const d = tag('div', 'gr'); d.append(j ? tag('span', '', x) : tag('b', '', x)); return d })) }); bs.forEach((b, i) => { b.lang = L[i][0] }) }
{ const Z = $('zone'), C = [['New York', 'America/New_York'], ['London', 'Europe/London'], ['Tokyo', 'Asia/Tokyo']], big = tag('div', 'hour'), n = tag('small'), g = tag('div', 'pick'), b = tag('button'), s = tag('span', 'sw'); let keep = true, at = 0
  // Hours ahead of New York right now, so summer time is right too.
  const hour = z => { const d = new Date(); return Date.parse(d.toLocaleString('en-US', { timeZone: z })) / 36e5 }, show = () => { const h = keep ? 10 : (10 + Math.round(hour(C[at][1]) - hour(C[0][1]))) % 24; big.textContent = `${h}:00`; n.textContent = at ? `Study block in ${C[at][0]}, planned for 10:00 in New York` : 'Study block, planned in New York'; b.setAttribute('aria-checked', keep); s.setAttribute('aria-checked', keep) }
  b.setAttribute('role', 'switch'); b.append('Keep the same clock times', s); b.onclick = () => { keep = !keep; show() }; g.setAttribute('role', 'group'); g.ariaLabel = 'Choose a city'; const live = tag('div'); live.setAttribute('aria-live', 'polite'); live.append(big, n); live.style.paddingTop = '10px'; Z.append(live, g, b); pick(g, C.map(c => c[0]), i => { at = i; show() }) }
{ const G = $('grade'), o = tag('output'), r = tag('input'); for (const [a, w] of [['Homework, 30%', '90'], ['Midterm, 30%', '84']]) { const d = tag('div', 'gr'); d.append(tag('span', '', a), tag('b', '', w)); G.append(d) }
  r.type = 'range'; r.min = 60; r.max = 98; r.value = 90; r.ariaLabel = 'The grade you want'; const t = tag('div', 'gr'), v = tag('b'); t.append(tag('span', '', 'I want'), v)
  const show = () => { const need = (r.value - .3 * 90 - .3 * 84) / .4; v.textContent = `${r.value}%`; o.textContent = need > 100 ? 'Out of reach with this final' : `You need ${+need.toFixed(1)}% on the final` }; r.oninput = show; show(); G.append(t, r, o) }
{ const P = $('theme-p'), dark = matchMedia('(prefers-color-scheme:dark)').matches; import('./app/themes.js').then(({ THEMES }) => pick($('theme-b'), THEMES.map(t => t.name), i => { const t = THEMES[i], c = t[dark ? 'dark' : 'light'], d = tag('div', 'swatch'), b = tag('div'), go = tag('span', '', 'Start focus')
  d.style.cssText = `background:${c.bg};color:${c.ink}`; b.style.background = c.card; go.style.background = t.accent; b.append(tag('b', '', "Today's one thing"), tag('span', '', 'Finish the lab report')); d.append(b, go); P.replaceChildren(d) })) }
{ const G = $('place'), g = tag('div', 'pick'), n = tag('div', 'hour'), m = tag('small'), live = tag('div'); live.setAttribute('aria-live', 'polite'); live.style.padding = '10px 0'; live.append(n, m); g.setAttribute('role', 'group'); g.ariaLabel = 'Where you are'; G.append(live, g)
  pick(g, ['On the way', 'At the library'], i => { n.textContent = i ? 'Return the books' : 'Nothing yet'; m.textContent = i ? "You've arrived at the library" : 'Return the books, when I get to the library' }) }

// ---- Anywhere ----
{ const A = ['*Start focus', '*Just five minutes', '*Stop focus', '*Add a task', '*Complete a task', "*What's next", "*Set today's one thing", '*Ask your coach', '*Plan my day', '*Open a page', 'Pause or resume', 'Focus status', 'Focus time', 'Change due date', 'Set priority', 'Find tasks', 'Tasks due', 'Get schedule', 'Schedule a task', 'Add a time block', 'Find free time', 'Get my one thing', 'Finish my one thing', 'Goal progress', 'Set goal status', 'Save weekly review', "This week's priorities", 'Rate a life area', 'Get life check', 'Day score', 'Capture a note', 'Add to journal', 'Get journal entry']
  for (let r = 0; r < 3; r++) { const row = tag('div'), one = h => A.filter((_, i) => i % 3 === r).map(a => { const s = tag('span', a[0] === '*' ? 'v' : '', a.replace('*', '')); if (h) s.ariaHidden = 'true'; return s }); row.append(...one(), ...one(true)); $('mq').append(row) } }
{ const S = $('safe'), b = tag('button'), s = tag('span', 'sw'), rows = tag('div'); b.setAttribute('role', 'switch'); b.append('Use a model on this Mac', s); S.append(b, rows); let on = true; const set = () => { b.setAttribute('aria-checked', on); s.setAttribute('aria-checked', on); rows.innerHTML = ['Calendar, tasks', 'Journal', 'Coach chats'].map(t => `<div class="row" style="min-height:46px"><span>${t}</span><small>${on ? 'Stays on your Mac' : 'Sent when you ask'}</small></div>`).join('') }; b.onclick = () => { on = !on; set() }; set() }
seen($('agent'), async () => { const p = $('agent'); for (const [me, t] of [[1, "What's left today?"], [0, "Your lab report. You're free at 3:00."], [1, 'Put it there.'], [0, 'Done, 3:00 to 4:00.']]) { if (me) p.append(tag('div', 'msg me', t)); else { const w = typing(p); await wait(850); w.replaceWith(tag('div', 'msg', t)) } await wait(750) } }, { threshold: .5 })
{ let turn = 0; const n = $('spin'); n.style.cssText = 'transform-origin:50px 50px;transition:transform 2.2s cubic-bezier(.16,1,.3,1)'; const go = () => { turn += 1080; n.style.transform = `rotate(${turn}deg)` }; $('zero').onclick = go; if (!still) seen($('zero'), go, { threshold: .6 }) }

show(); if (still) { P.x = innerWidth / 2; P.y = -1e5; frame(0); led(0); field(); new ResizeObserver(() => { beam(.5); field() }).observe($('app')) } else requestAnimationFrame(frame)
