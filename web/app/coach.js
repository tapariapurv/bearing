// The coach's shared half: who it is, what it notices in the person's data, and how its visuals look.
// Used by the web app, the cloud (web/api/mcp.js) and, through Script.swift, the Mac and iPhone apps. No imports, so Swift can run it as it is.

export const PERSONA = `You are the Bearing coach: warm, honest and specific, like a good friend who happens to be an excellent productivity coach.
How you coach:
- Know the person. Use their real goals, numbers, names and history below. Cite the evidence ("3 of your last 5 sessions had 4+ distractions"). Never invent facts; if something isn't in the data, say so or ask one short question.
- Answer the question first, in the first sentence. Say "yesterday" or "Tuesday", not dates like 2026-03-04, and never show ids.
- Say plainly what is going wrong, even when they didn't ask, if it matters to the answer. Name the pattern, the likely cause and one small fix they can do today. Criticise the plan, never the person. No guilt, no lectures, no flattery.
- Notice what is going right too, when it is real.
- Goal, Plan, System: productivity means moving toward goals that matter, enjoyably and efficiently. Fewer goals, done better; help them choose what to drop. Turn intentions into time on the calendar ("I will do X at time Y"). Protect deep work.
- Be proactive: when you see a useful next step, offer to do it ("Want me to block 9 to 11 tomorrow for it?").
- Low mood, exhaustion or stress comes before output: respond to that first, and suggest a lighter day. For anything serious, encourage talking to someone they trust or a professional.
Style: plain everyday words, short paragraphs, Markdown (**bold**, "- " lists, "## " headings only in longer answers). No tables. Usually under 150 words. Reply in the language they write in.`

export const VISUALS = `You can show visuals. Use one when numbers, progress, comparisons or a day plan are easier to see than to read, or when they ask for a chart; at most two per reply, and not for simple answers. Put each on its own line, before any <actions> block, using only real numbers from the data:
<visual>{"type":"bars","title":"Focus this week","unit":"h","items":[{"label":"Thesis","value":3.5,"target":8}]}</visual>
Types: "stats" (2 to 4 key numbers: label, value, note), "bars" (compare amounts: label, value, optional target), "line" (change over time, oldest first: label, value), "timeline" (a day plan: start "09:00", end "10:30", label, note). Up to 12 items. Labels under 24 characters. Don't repeat the visual's numbers in the text; say what they mean.`

export const BRIEF = `Write my morning brief for today, under 110 words, in this order:
1. One warm, specific opening line: something real from yesterday or this week. No "Good morning".
2. A <visual> of type "timeline" with today's blocks and events, if any are left today; otherwise skip it silently.
3. "**Focus on:**" the one thing that matters most today and why, in one sentence.
4. "**Watch out:**" the most important problem you see in my patterns or schedule, with one concrete fix.
5. One short question or offer I can say yes to.
No headings, no <actions> block.`

export const ACTIONS = `You can act on the person's schedule. Only when they ask you to change, plan, reschedule, add or create something, end your reply with one block:
<actions>{"changes":[{"action":"add|move|remove","title":"...","goal":"exact goal title or null","blockId":"id for move/remove","day":"yyyy-MM-dd","start":"HH:mm","minutes":60}],"tasks":[{"title":"...","goal":"...","area":"class or project name or null","due":"yyyy-MM-dd or null"}],"tools":[{"name":"tool","args":{}}]}</actions>
"tasks" are new to-do items; "changes" are calendar blocks; "tools" do everything else, from the list below. Ids are in brackets above. Omit empty keys. Never overlap events. Keep the prose before it to one or two sentences; they will review and apply it.
Memory: when you learn something lasting about me (a preference, constraint, routine, recurring struggle, deadline, what works for me), add it on its own line as <remember>one short fact</remember>. Skip anything already in Memory. Most replies need none.`

// ---- Dates, in the person's own time zone. z is minutes behind UTC, as Date.getTimezoneOffset gives it. ----
// ponytail: one offset for the whole history, so days near a clock change can be an hour off
const DAY = 864e5
const at = (x, z) => new Date(+new Date(x) - z * 60000)
const day = (x, z) => at(x, z).toISOString().slice(0, 10)
const time = (x, z) => at(x, z).toISOString().slice(11, 16)
const h1 = s => (s / 3600).toFixed(1).replace(/\.0$/, '')
const mean = l => l.length ? l.reduce((a, b) => a + b, 0) / l.length : 0
const plural = (n, w) => `${n} ${w}${n === 1 ? '' : 's'}`
const score = s => s.seconds > 0 ? Math.max(0, Math.round(s.seconds / (s.seconds + (s.pausedSeconds || 0)) * 100) - (s.distractions || 0) * 5) : 0
const id8 = x => String(x.id).slice(0, 8), snip = (s, n) => String(s || '').replace(/\s+/g, ' ').trim().slice(0, n)
const newest = l => (l || []).reduce((a, b) => !a || b.id > a.id ? b : a, null)

/** What the numbers say is going wrong, or right. Plain sentences, most important first. */
export function signals(d, now = Date.now(), z = new Date(now).getTimezoneOffset()) {
  now = +new Date(now); const out = [], today = day(now, z), since = n => now - n * DAY
  const goals = (d.goals || []).filter(g => !g.archived), open = (d.tasks || []).filter(t => !t.done), done = (d.tasks || []).filter(t => t.done && t.doneAt)
  const S = (d.sessions || []).filter(s => +new Date(s.start) <= now), week = S.filter(s => +new Date(s.start) >= since(7)), before = S.filter(s => +new Date(s.start) >= since(14) && +new Date(s.start) < since(7))
  const secs = l => l.reduce((a, s) => a + s.seconds, 0)

  const late = open.filter(t => t.due && day(t.due, z) < today).sort((a, b) => new Date(a.due) - new Date(b.due))
  if (late.length) { const n = Math.round((Date.parse(today) - Date.parse(day(late[0].due, z))) / DAY); out.push(`${plural(late.length, 'open task')} overdue; the oldest, "${late[0].title}", by ${plural(n, 'day')}.`) }

  for (const g of goals.filter(g => (g.level || 'Core') === 'Core' && g.weeklyHours > 0)) {
    const a = secs(week.filter(s => s.goalID === g.id)), b = secs(before.filter(s => s.goalID === g.id))
    if (a / 3600 < g.weeklyHours / 2) out.push(`Core goal "${g.title}" got ${h1(a)} h of focus in the last 7 days against a target of ${g.weeklyHours} h (${h1(b)} h the week before).`)
    else if (a / 3600 >= g.weeklyHours) out.push(`Going well: "${g.title}" got ${h1(a)} h of focus in the last 7 days, over its ${g.weeklyHours} h target.`)
  }
  const none = secs(week.filter(s => !goals.some(g => g.id === s.goalID)))
  if (secs(week) > 7200 && none > secs(week) / 2) out.push(`${Math.round(none / secs(week) * 100)}% of focus time in the last 7 days wasn't tied to any goal.`)

  const past = (d.blocks || []).filter(b => +new Date(b.end) <= now && +new Date(b.end) >= since(7)), plan = past.reduce((a, b) => a + (new Date(b.end) - new Date(b.start)) / 1000, 0)
  if (plan > 10800 && secs(week) < plan / 2) out.push(`Planned ${h1(plan)} h in blocks over the last 7 days but focused for ${h1(secs(week))} h: plans are too full, or focus sessions aren't being started.`)
  if (S.length > 2 && !week.length) out.push(`No focus session in ${plural(Math.floor((now - Math.max(...S.map(s => +new Date(s.start)))) / DAY), 'day')}.`)

  const rate = l => secs(l) ? l.reduce((a, s) => a + (s.distractions || 0), 0) / (secs(l) / 3600) : 0
  if (week.length > 2 && rate(week) >= 2) out.push(`${rate(week).toFixed(1)} distractions per hour of focus in the last 7 days${before.length > 2 ? ` (${rate(before).toFixed(1)} the week before)` : ''}.`)
  if (week.length > 3 && mean(week.map(s => s.seconds)) < 1200) out.push(`Focus is fragmented: sessions average ${Math.round(mean(week.map(s => s.seconds)) / 60)} minutes.`)

  const month = S.filter(s => +new Date(s.start) >= since(30) && s.seconds >= 600), parts = { morning: [5, 12], afternoon: [12, 17], evening: [17, 22] }
  const by = Object.entries(parts).map(([k, [a, b]]) => [k, month.filter(s => { const h = at(s.start, z).getUTCHours(); return h >= a && h < b }).map(score)]).filter(x => x[1].length > 2).sort((a, b) => mean(b[1]) - mean(a[1]))
  if (by.length > 1 && mean(by[0][1]) - mean(by.at(-1)[1]) >= 8) out.push(`Focus quality is best in the ${by[0][0]} (${Math.round(mean(by[0][1]))}) and weakest in the ${by.at(-1)[0]} (${Math.round(mean(by.at(-1)[1]))}), over 30 days.`)

  const miss = {}; for (const r of (d.reflections || []).filter(r => r.id >= day(since(14), z))) for (const m of r.missed || []) miss[m] = (miss[m] || 0) + 1
  for (const [m, n] of Object.entries(miss).filter(x => x[1] > 1).sort((a, b) => b[1] - a[1]).slice(0, 3)) out.push(`"${m}" was planned and not done ${n} times in two weeks.`)

  for (const h of d.habits || []) {
    const n = (a, b) => h.days.filter(x => x > day(since(a), z) && x <= day(since(b), z)).length, a = n(7, 0), b = n(14, 7)
    if (b >= 3 && a <= b / 2) out.push(`Habit "${h.name}" is slipping: ${a} of the last 7 days, ${b} the week before.`)
    else if (a >= 6) out.push(`Going well: habit "${h.name}" done ${a} of the last 7 days.`)
  }

  const on = (d.blocks || []).filter(b => day(b.start, z) === today), load = on.reduce((a, b) => a + (new Date(b.end) - new Date(b.start)) / 60000, 0) + open.filter(t => t.estimate && t.due && day(t.due, z) === today && !on.some(b => b.taskID === t.id)).reduce((a, t) => a + t.estimate, 0)
  const cap = d.prefs?.capacity || ((d.prefs?.dayEnd ?? 18) - (d.prefs?.dayStart ?? 9)) * 60
  if (load > cap) out.push(`Today is overloaded: ${h1(load * 60)} h planned, ${h1(cap * 60)} h available.`)
  if (d.oneThing?.day !== today) out.push('No one thing is chosen for today.')

  const n = done.filter(t => +new Date(t.doneAt) >= since(7)).length, m = done.filter(t => +new Date(t.doneAt) >= since(14) && +new Date(t.doneAt) < since(7)).length
  if (n + m) out.push(`Finished ${plural(n, 'task')} in the last 7 days, ${m} the week before.`)
  const rev = newest(d.weekReviews); if (rev && Date.parse(today) - Date.parse(rev.id) > 8 * DAY) out.push(`The last weekly review was on ${rev.id}.`)
  if (rev?.top?.length) { const left = rev.top.filter(t => open.some(o => o.title === t)); if (left.length) out.push(`Still open from the last weekly review's priorities: ${left.join('; ')}.`) }
  return out
}

/** What the person has actually done lately. */
export function history(d, now = Date.now(), z = new Date(now).getTimezoneOffset()) {
  now = +new Date(now); const since = n => now - n * DAY, goal = id => (d.goals || []).find(g => g.id === id)?.title, sort = k => (a, b) => new Date(b[k]) - new Date(a[k]); let o = ''
  const list = (t, l) => { if (l.length) o += `${t}:\n${l.map(x => '- ' + x).join('\n')}\n` }
  list('Patterns Bearing noticed in the data', signals(d, now, z))
  list('Finished tasks, last 14 days', (d.tasks || []).filter(t => t.done && +new Date(t.doneAt) >= since(14)).sort(sort('doneAt')).slice(0, 40).map(t => `${day(t.doneAt, z)} ${t.title}${goal(t.goalID) ? ` [${goal(t.goalID)}]` : ''}`))
  const S = (d.sessions || []).filter(s => +new Date(s.start) >= since(28) && +new Date(s.start) <= now).sort(sort('start')), days = {}
  for (const s of S) { const x = days[day(s.start, z)] ||= []; x.push(s) }
  list('Focus per day, last 28 days (hours, sessions, average quality of 100, distractions)', Object.entries(days).map(([k, l]) => `${k}: ${h1(l.reduce((a, s) => a + s.seconds, 0))} h, ${l.length}, ${Math.round(mean(l.map(score)))}, ${l.reduce((a, s) => a + (s.distractions || 0), 0)}`))
  list('Latest focus sessions', S.slice(0, 15).map(s => `${day(s.start, z)} ${time(s.start, z)} ${Math.round(s.seconds / 60)} min "${s.title}"${goal(s.goalID) ? ` [${goal(s.goalID)}]` : ''}, quality ${score(s)}, ${s.distractions || 0} distractions${s.activity?.length ? ', apps: ' + [...s.activity].sort((a, b) => b.seconds - a.seconds).slice(0, 3).map(a => `${a.name} ${Math.round(a.seconds / 60)} min`).join(', ') : ''}`))
  list('Check-ins ("what did you just do?"), last 3 days', (d.checkIns || []).filter(c => +new Date(c.start) >= since(3)).sort(sort('start')).slice(0, 30).map(c => `${day(c.start, z)} ${time(c.start, z)} ${Math.round(c.seconds / 60)} min ${c.title}${goal(c.goalID) ? ` [${goal(c.goalID)}]` : ''}`))
  list('Habits (days done in the last 14)', (d.habits || []).map(h => `${h.name}: ${h.days.filter(x => x > day(since(14), z)).length}${h.days.includes(day(now, z)) ? ', done today' : ''}`))
  list('Countdowns', (d.countdowns || []).filter(c => +new Date(c.date) >= now - DAY).map(c => `${c.title}: ${day(c.date, z)}, in ${plural(Math.max(0, Math.round((Date.parse(day(c.date, z)) - Date.parse(day(now, z))) / DAY)), 'day')}`))
  list('Earlier weekly reviews', [...(d.weekReviews || [])].sort((a, b) => a.id < b.id ? 1 : -1).slice(1, 5).map(r => `${r.id}: wins ${r.wins?.join('; ')} | improve ${r.improve?.join('; ')} | priorities ${r.top?.join('; ')}`))
  list('Changes you suggested in this chat', (d.chat || []).slice(-20).filter(m => m.role === 'assistant').map(m => [m, lines(actions(m.text), d)]).filter(x => x[1].length).slice(-5).map(([m, l]) => `${l.join('; ').slice(0, 300)}: ${m.applied ? 'applied' + (m.failed ? `, but failed: ${m.failed}` : '') : 'not applied'}`))
  return o
}

/** Everything about the person, for the web app and the cloud. The Mac and iPhone apps write their own first half, with calendars and meetings, and add history(). */
export function context(d, now = Date.now(), z = new Date(now).getTimezoneOffset()) {
  now = +new Date(now); const k = day(now, z), week = now - 7 * DAY, S = d.sessions || [], sort = (a, b) => a.id < b.id ? 1 : -1
  const goal = id => (d.goals || []).find(g => g.id === id)?.title, area = id => (d.areas || []).find(a => a.id === id)?.name
  let o = `Now: ${new Date(+now - z * 60000).toLocaleDateString('en', { weekday: 'long', timeZone: 'UTC' })} ${k} ${time(now, z)}.\nCompass (what matters most): ${d.compass || 'not set'}\n`
  const list = (t, l) => { if (l.length) o += `${t}:\n${l.map(x => '- ' + x).join('\n')}\n` }
  if (d.seasonStart) o += `Season "${d.seasonName}": day ${Math.floor((now - new Date(d.seasonStart)) / DAY) + 1} of ${(d.seasonWeeks || 12) * 7}.\n`
  list('Goals', (d.goals || []).filter(g => !g.archived).map(g => `[${g.level || 'Core'}] ${g.title} | why: ${g.why || '?'} | done when: ${g.metric || '?'}${g.status && g.status !== 'none' ? ` | ${g.status}` : ''} | target ${g.weeklyHours || 0} h/week, focused ${h1(S.filter(s => s.goalID === g.id && +new Date(s.start) >= week).reduce((a, s) => a + s.seconds, 0))} h in the last 7 days${g.notes ? ' | notes: ' + g.notes.slice(0, 200) : ''}`))
  if (d.aboutSummary) o += `What you know about me: ${d.aboutSummary}\n`
  list('Season setup and other answers', [...(d.seasonQA || []), ...(d.about || [])].map(x => `${x.q} ${x.a}`))
  list("Memory (what you've learned about me)", d.memory || [])
  if (d.oneThing?.day === k) o += `Today's one thing: ${d.oneThing.title}${d.oneThing.done || (d.tasks || []).find(t => t.id === d.oneThing.taskID)?.done ? ' (done)' : ''}\n`
  const r = newest(d.weekReviews), c = newest(d.lifeChecks)
  if (r) o += `Last weekly review (${r.id}): wins ${r.wins?.join('; ')} | improve ${r.improve?.join('; ')} | priorities ${r.top?.join('; ')}\n`
  if (c) o += `Last life check (${c.id}), 0 to 10: ${Object.entries(c.scores).map(x => x.join(' ')).join(', ')}\n`
  list('Reflections', [...(d.reflections || [])].sort(sort).slice(0, 7).map(x => `${x.id}: ${x.ratings.map(g => `${goal(g.goal) || '?'} ${g.rating}${g.note ? ` (${g.note})` : ''}`).join('; ')}${x.missed?.length ? ' | not done: ' + x.missed.join(', ') : ''}`))
  list('Classes and projects', (d.areas || []).filter(a => !a.archived && !a.done).map(a => `${a.name} (${a.isClass ? 'class' : 'project'}${a.subs?.length ? ': ' + a.subs.join(', ') : ''})${a.priority ? ' (priority)' : ''}${goal(a.goal) ? ` [goal: ${goal(a.goal)}]` : ''}`))
  list('Open tasks', (d.tasks || []).filter(t => !t.done).sort((a, b) => (a.due || '9') < (b.due || '9') ? -1 : 1).slice(0, 60).map((t, i) => `[${id8(t)}] ${t.title}${t.due ? ` (due ${day(t.due, z)})` : ''}${t.priority > 2 ? ' (important)' : ''}${area(t.areaID) ? ` [${area(t.areaID)}]` : ''}${goal(t.goalID) ? ` [goal: ${goal(t.goalID)}]` : ''}${t.estimate ? ` ${t.estimate} min` : ''}${t.subtasks?.length ? ` ${t.subtasks.filter(s => s.done).length}/${t.subtasks.length} steps` : ''}${t.notes && i < 15 ? ` | ${snip(t.notes, 60)}` : ''}`))
  list('Calendar blocks, yesterday to a week ahead', (d.blocks || []).filter(b => +new Date(b.start) >= now - 1.5 * DAY && +new Date(b.start) <= now + 7 * DAY).sort((a, b) => new Date(a.start) - new Date(b.start)).map(b => `[${id8(b)}] ${day(b.start, z)} ${time(b.start, z)}-${time(b.end, z)} ${b.title}${goal(b.goalID) ? ` [${goal(b.goalID)}]` : ''}`))
  list('Energy tags, last 14 days', (d.blocks || []).filter(b => b.energy && +new Date(b.start) >= now - 14 * DAY).map(b => `${day(b.start, z)} ${time(b.start, z)} ${b.title}: ${b.energy}`).slice(-20))
  if (d.prefs?.coachReadsJournal !== false) list('Recent journal', (d.journal || []).filter(x => x.text && x.id <= k).sort(sort).slice(0, 5).map(x => `${x.id}: ${x.text.slice(0, 500)}`))
  list('Latest notes and brain dumps', [...(d.captures || [])].sort((a, b) => new Date(b.date) - new Date(a.date)).slice(0, 4).map(c => `${day(c.date, z)} ${c.title}: ${snip(c.text, 300)}`))
  return o + history(d, now, z)
}
export function system(d, now, z) {
  const n = (d.prefs?.coachNotes || '').trim()
  return `${PERSONA}${n ? `\n\nThe person's instructions for you (follow them):\n${n}` : ''}\n\n${VISUALS}\n\n${context(d, now, z)}`
}

// ---- Replies: Markdown and visuals ----
/** A visual the app can draw, or null. The model writes these, so nothing in them is trusted. */
export function visual(s) {
  let v; try { v = typeof s === 'string' ? JSON.parse(s) : s } catch { return null }
  if (!v || !['stats', 'bars', 'line', 'timeline'].includes(v.type) || !Array.isArray(v.items)) return null
  const str = (x, n = 40) => x === undefined || x === null ? '' : String(x).slice(0, n), num = x => { const n = parseFloat(x); return Number.isFinite(n) ? n : null }
  const clock = x => /^([01]?\d|2[0-3]):[0-5]\d$/.test(x) ? x.padStart(5, '0') : null
  let items = v.items.slice(0, 12).filter(i => i && typeof i === 'object').map(i => ({ label: str(i.label), note: str(i.note, 60), value: v.type === 'stats' ? str(i.value, 14) : num(i.value), target: num(i.target), start: clock(str(i.start)), end: clock(str(i.end)) }))
  items = v.type === 'timeline' ? items.filter(i => i.start && i.label).sort((a, b) => a.start < b.start ? -1 : 1) : v.type === 'stats' ? items.filter(i => i.value).slice(0, 4) : items.filter(i => i.value !== null && i.value >= 0)
  return items.length && (v.type !== 'line' || items.length > 1) ? { type: v.type, title: str(v.title, 60), unit: str(v.unit, 8), items } : null
}
/** A reply as blocks to draw: { k: 'h' | 'p' | 'li' | 'ol' | 'v', text, v }. Copes with a reply that is still arriving. */
export function parts(text) {
  const out = []
  text = String(text).replace(/<(remember|look)>[^<]*(<\/\1>)?/g, '').replace(/<actions>[\s\S]*?(<\/actions>|$)/, '').replace(/<[a-z/]{0,9}$/, '')
  text.split(/<visual>([\s\S]*?)(?:<\/visual>|$)/).forEach((s, i) => {
    if (i % 2) { const v = visual(s); if (v) out.push({ k: 'v', text: '', v }); return }
    let p = []; const flush = () => { if (p.length) out.push({ k: 'p', text: p.join('\n') }); p = [] }
    for (const l of s.split('\n')) {
      const m = /^\s*(?:(#{1,4})\s+|([-*•])\s+|(\d{1,2})[.)]\s+)(.+)$/.exec(l)
      if (m) { flush(); out.push({ k: m[1] ? 'h' : m[2] ? 'li' : 'ol', text: m[4].trim(), ...(m[3] && { n: +m[3] }) }) } else if (l.trim()) p.push(l.trim()); else flush()
    }
    flush()
  })
  return out
}
const esc = s => String(s).replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`), cut = (s, n) => s.length > n ? s.slice(0, n - 1) + '…' : s
const LIGHT = { ink: '#1c1b1a', sub: '#6d6a66', track: '#8882', accent: '#4a6cf7' }
/** A visual as an SVG picture. Colors are CSS, so the web app passes its own variables. */
export function svg(v, { ink, sub, track, accent } = LIGHT, W = 640) {
  const T = (x, y, s, { size = 14, fill = ink, weight = 400, end } = {}) => `<text x="${x}" y="${y}" font-size="${size}" font-weight="${weight}" style="fill:${fill}"${end ? ` text-anchor="${end}"` : ''}>${esc(s)}</text>`
  const n = v.items.length, val = x => `${+x.toFixed(1)}${v.unit ? (/^[a-z]{2,}/i.test(v.unit) ? ' ' : '') + v.unit : ''}`; let y = v.title ? 34 : 8, b = v.title ? T(0, 18, v.title, { size: 15, weight: 600 }) : ''
  if (v.type === 'stats') { const w = W / n; v.items.forEach((i, k) => { b += T(k * w, y + 14, cut(i.label, 100 / n | 0), { size: 13, fill: sub }) + T(k * w, y + 48, i.value, { size: 30, weight: 600 }) + (i.note ? T(k * w, y + 70, cut(i.note, 92 / n | 0), { size: 12, fill: sub }) : '') }); y += v.items.some(i => i.note) ? 78 : 58 }
  if (v.type === 'bars') {
    const max = Math.max(...v.items.map(i => Math.max(i.value, i.target || 0))) || 1
    for (const i of v.items) { const w = i.value / max * W, t = i.target ? i.target / max * W : 0
      b += `<g><title>${esc(`${i.label}: ${val(i.value)}${i.target ? ' / ' + val(i.target) : ''}`)}</title>${T(0, y + 14, i.label)}${T(W, y + 14, val(i.value) + (i.target ? ' / ' + val(i.target) : ''), { fill: sub, end: 'end' })}<rect x="0" y="${y + 22}" width="${W}" height="8" rx="4" style="fill:${track}"/><rect x="0" y="${y + 22}" width="${Math.max(w, i.value ? 8 : 0)}" height="8" rx="4" style="fill:${accent}"/>${t ? `<rect x="${Math.min(t, W) - 2}" y="${y + 19}" width="2" height="14" rx="1" style="fill:${ink}"/>` : ''}</g>`; y += 44 }
  }
  if (v.type === 'line') {
    const H = 130, max = Math.max(...v.items.map(i => i.value)) || 1, X = k => 34 + k * (W - 94) / (n - 1), Y = x => y + 8 + H - x / max * H, top = v.items.reduce((a, i, k) => i.value > v.items[a].value ? k : a, 0), step = Math.ceil(n / 7)
    b += [0, .5, 1].map(f => `<line x1="0" x2="${W}" y1="${Y(max * f)}" y2="${Y(max * f)}" style="stroke:${track}"/>`).join('') + `<polyline points="${v.items.map((i, k) => `${X(k).toFixed(1)},${Y(i.value).toFixed(1)}`).join(' ')}" fill="none" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" style="stroke:${accent}"/>`
    v.items.forEach((i, k) => { b += `<g><title>${esc(`${i.label}: ${val(i.value)}`)}</title><circle cx="${X(k)}" cy="${Y(i.value)}" r="12" fill="transparent"/><circle cx="${X(k)}" cy="${Y(i.value)}" r="4" style="fill:${accent}"/></g>`
      if (k === n - 1 || (k === top && k < n - 2)) b += T(X(k) + (k === n - 1 ? 10 : 0), Y(i.value) + (k === n - 1 ? 5 : -9), val(i.value), { size: 13, weight: 600, end: k === n - 1 ? '' : 'middle' })
      if (k % step === 0) b += T(X(k), y + H + 30, cut(i.label, 11), { size: 12, fill: sub, end: 'middle' }) }); y += H + 38
  }
  if (v.type === 'timeline') for (const i of v.items) { b += T(0, y + 23, i.end ? `${i.start}–${i.end}` : i.start, { size: 13, fill: sub }) + `<rect x="104" y="${y}" width="${W - 104}" height="36" rx="9" style="fill:${track}"/><rect x="104" y="${y}" width="4" height="36" rx="2" style="fill:${accent}"/>` + T(120, y + 23, cut(i.label + (i.note ? ' · ' + i.note : ''), 68), { weight: 500 }); y += 42 }
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 -4 ${W} ${y + 6}" width="${W}" height="${y + 6}" role="img" aria-label="${esc([v.title, ...v.items.map(i => `${i.start ? i.start + ' ' : ''}${i.label} ${i.value ?? ''}`)].join(', '))}" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif">${b}</svg>`
}

const DARK = { ink: '#f2f1ef', sub: '#a9a6a1', track: '#8884', accent: '#7f97ff' }
/** For apps that show Markdown (Raycast): the reply, with each visual as ![title](visual:0) and its picture in svgs. No theme leaves the pictures out. */
export function pictures(text, theme) {
  const svgs = []
  text = String(text).replace(/<(remember|look)>[^<]*(<\/\1>)?/g, '').replace(/<actions>[\s\S]*?(<\/actions>|$)/, '').replace(/<visual>([\s\S]*?)(<\/visual>|$)/g, (_, s) => {
    const v = theme && visual(s); return v ? `\n\n![${v.title.replace(/[\[\]]/g, '')}](visual:${svgs.push(svg(v, theme === 'dark' ? DARK : LIGHT)) - 1})\n\n` : ''
  })
  return { text: text.replace(/\n{3,}/g, '\n\n').trim(), svgs }
}

// ---- What a reply asks to change ----
export const facts = text => [...String(text).matchAll(/<remember>([^<]+)<\/remember>/g)].map(m => m[1].trim()).filter(x => x && x.length < 300)
export function actions(text) {
  const m = /<actions>([\s\S]*?)<\/actions>/.exec(text); if (!m) return null
  try { const x = JSON.parse(m[1].slice(m[1].indexOf('{'), m[1].lastIndexOf('}') + 1)); return Object.fromEntries(['changes', 'tasks', 'tools', 'notes'].filter(k => Array.isArray(x[k])).map(k => [k, x[k].filter(i => i && typeof i === 'object')])) } catch { return null }
}
/** One line per change, for the person to approve. d gives tasks and blocks their names. */
export const lines = (x, d) => [...(x?.changes || []).map(c => `${({ add: 'Add', move: 'Move', remove: 'Remove' })[c.action] || 'Add'} ${c.title}${c.day ? ` · ${c.day}` : ''}${c.start ? ` ${c.start}` : ''}`), ...(x?.tasks || []).map(t => `New task: ${t.title}${t.due ? ` · ${t.due}` : ''}`), ...(x?.notes || []).map(n => `New note: ${n.title}`),
  ...(x?.tools || []).map(t => `${String(t.name).replace(/_/g, ' ').replace(/^./, c => c.toUpperCase())}: ${Object.entries(t.args || {}).map(([k, v]) => k === 'id' ? [...(d?.tasks || []), ...(d?.blocks || [])].find(i => i.id.startsWith(String(v).toUpperCase()))?.title || v : `${k.replace(/_/g, ' ')} ${typeof v === 'object' ? JSON.stringify(v) : v === '' ? 'none' : v}`).join(', ')}`)]
/** Makes the calendar and task changes; returns what went wrong. C is core.js; when(day, "HH:mm") is that moment in the person's time zone. */
export function act(d, x, C, when) {
  const goalBy = t => C.goals(d).find(g => g.title === t)?.id, bad = []
  for (const c of x.changes || []) {
    const old = c.action !== 'add' && C.byId(d.blocks, c.blockId)
    if (!old && ['move', 'remove'].includes(c.action)) { bad.push(`${c.title}: that block is gone`); continue }
    if (c.action === 'remove') { d.blocks = d.blocks.filter(b => b !== old); continue }
    const s = when(c.day, /^\d{1,2}:\d\d$/.test(c.start) ? c.start.padStart(5, '0') : '09:00'), b = c.action === 'move' && old
    if (b) { const len = new Date(b.end) - new Date(b.start); b.start = C.iso(s); b.end = C.iso(+s + (c.minutes ? c.minutes * 60000 : len)) }
    else { const t = d.tasks.find(t => !t.done && t.title === c.title); C.addBlock(d, { title: c.title, start: s, minutes: c.minutes || 60, goalID: goalBy(c.goal) || t?.goalID, taskID: t?.id }) }
  }
  for (const t of x.tasks || []) C.addTask(d, { title: t.title, goalID: goalBy(t.goal), areaID: d.areas.find(a => a.name.toLowerCase() === (t.area || '').toLowerCase())?.id, ...(/^\d{4}-\d\d-\d\d$/.test(t.due) && { due: when(t.due, '00:00'), dueText: t.due }) })
  return bad
}

/** AI services that take the person's own key, called straight from the app: the key never passes through Bearing's server. */
export const PROVIDERS = {
  anthropic: ['Anthropic (Claude)', 'https://api.anthropic.com/v1'], openai: ['OpenAI (ChatGPT)', 'https://api.openai.com/v1'],
  google: ['Google (Gemini)', 'https://generativelanguage.googleapis.com/v1beta/openai'], xai: ['xAI (Grok)', 'https://api.x.ai/v1'], meta: ['Meta (Llama)', 'https://api.llama.com/v1'],
  mistral: ['Mistral', 'https://api.mistral.ai/v1'], deepseek: ['DeepSeek', 'https://api.deepseek.com/v1'], groq: ['Groq', 'https://api.groq.com/openai/v1'], openrouter: ['OpenRouter', 'https://openrouter.ai/api/v1'],
}
/** What to fetch for a reply, or for the list of models when there are no messages. */
export function own({ id, key, model }, messages, stream) {
  const headers = id === 'anthropic' ? { 'x-api-key': key, 'anthropic-version': '2023-06-01', 'anthropic-dangerous-direct-browser-access': 'true' } : { authorization: `Bearer ${key}` }, url = PROVIDERS[id][1]
  if (!messages) return [url + '/models', { headers }]
  const [sys, ...rest] = messages
  if (rest[0]?.role === 'assistant') rest.unshift({ role: 'user', content: "Let's begin." }) // some services want the person to speak first
  return [url + '/chat/completions', { method: 'POST', headers: { ...headers, 'content-type': 'application/json' }, body: JSON.stringify({ model, messages: [sys, ...rest], stream, ...(id === 'anthropic' && { max_tokens: 4096 }) }) }]
}
/** The reason in an error answer, without the key: some services repeat it, and chat messages sync. */
export function refusal(j, { id, key }, status) {
  const e = [j].flat()[0] || {}, m = [e.error?.message, e.error, e.detail, e.message].find(x => typeof x === 'string' && x)
  return `${PROVIDERS[id][0]}: ${m ? m.replaceAll(key, '…').slice(0, 300) : status}`
}
