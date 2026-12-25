// Hosted Bearing MCP server (Streamable HTTP, JSON responses). Any device or server can reach it with the
// token from Bearing › Settings › Agents › Remote: bk_<email, base64url>_<secret>. It reads and writes the
// same Firestore document the apps sync, and obeys the user's synced permissions ("ask" counts as allow here: there is no one to ask).
import crypto from 'node:crypto'
import * as C from '../core.js'
import { checkToken } from './connect.js'
import * as Coach from '../app/coach.js'
import { TOOLS, run, guide, talk, inZone } from '../tools.js'
export { TOOLS, run }

const DOC = 'https://firestore.googleapis.com/v1/projects/bearing-514007/databases/(default)/documents/users/'
let cached = { token: '', exp: 0 }
export async function saToken() {
  if (cached.exp > Date.now() + 60000) return cached.token
  const sa = JSON.parse(process.env.GOOGLE_SA), now = Math.floor(Date.now() / 1000)
  const b = o => Buffer.from(JSON.stringify(o)).toString('base64url')
  const body = `${b({ alg: 'RS256', typ: 'JWT' })}.${b({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/datastore', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 })}`
  const jwt = `${body}.${crypto.sign('RSA-SHA256', Buffer.from(body), sa.private_key).toString('base64url')}`
  const r = await (await fetch('https://oauth2.googleapis.com/token', { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${jwt}` })).json()
  cached = { token: r.access_token, exp: Date.now() + r.expires_in * 1000 }; return cached.token
}
export async function load(email) {
  const r = await fetch(DOC + encodeURIComponent(email), { headers: { authorization: `Bearer ${await saToken()}` } })
  if (!r.ok) return null
  const doc = await r.json()
  return { data: C.fill(JSON.parse(doc.fields.data.stringValue)), updateTime: doc.updateTime }
}
// Every account, for the daily email job. ponytail: one page of 300; add pageToken paging past that.
export async function list() {
  const r = await (await fetch(DOC + '?pageSize=300', { headers: { authorization: `Bearer ${await saToken()}` } })).json()
  return (r.documents || []).map(d => ({ email: decodeURIComponent(d.name.split('/').pop()), created: d.createTime,
    modified: (d.fields.modified?.doubleValue ?? 0) * 1000, data: C.fill(JSON.parse(d.fields.data.stringValue)) }))
}
// Email state lives in its own collection so it never races the apps' whole-document sync.
const MAIL = DOC.replace('/users/', '/mail/')
export async function mailState(email) {
  const r = await fetch(MAIL + encodeURIComponent(email), { headers: { authorization: `Bearer ${await saToken()}` } })
  return r.ok ? JSON.parse((await r.json()).fields.s.stringValue) : {}
}
export async function setMailState(email, st) {
  await fetch(MAIL + encodeURIComponent(email), { method: 'PATCH', headers: { authorization: `Bearer ${await saToken()}`, 'content-type': 'application/json' },
    body: JSON.stringify({ fields: { s: { stringValue: JSON.stringify(st) } } }) })
}
export async function save(email, data, updateTime) {
  const u = `${DOC}${encodeURIComponent(email)}?updateMask.fieldPaths=data&updateMask.fieldPaths=modified&currentDocument.updateTime=${updateTime}`
  const r = await fetch(u, { method: 'PATCH', headers: { authorization: `Bearer ${await saToken()}`, 'content-type': 'application/json' },
    body: JSON.stringify({ fields: { data: { stringValue: JSON.stringify(data) }, modified: { doubleValue: Date.now() / 1000 } } }) })
  if (!r.ok) throw Object.assign(new Error(r.status === 400 || r.status === 409 || r.status === 412 ? 'Bearing changed at the same moment; try again.' : `Save failed (${r.status})`), { status: r.status })
}
export async function account(req, field = 'agentKey') { // webKey authorizes Bearing AI, agentKey agents
  // A header for clients that send one; ?key= for clients that only take a URL (ChatGPT, Gemini and other connector UIs).
  const auth = req.headers.authorization || (req.query?.key ? `Bearer ${req.query.key}` : '')
  const t = field === 'agentKey' && /^Bearer bt_([A-Za-z0-9_-]+)_([a-f0-9]{64})$/.exec(auth) // signed in through connect.html
  if (t) { const email = Buffer.from(t[1], 'base64url').toString(), doc = await load(email); return doc && checkToken(email, doc.data, t[2]) ? { email, ...doc } : null }
  const m = /^Bearer bk_([A-Za-z0-9_-]+)_([a-f0-9]{64})$/.exec(auth)
  if (!m) return null
  const email = Buffer.from(m[1], 'base64url').toString(), doc = await load(email), key = doc?.data.prefs[field] || ''
  if (key.length !== 64 || !crypto.timingSafeEqual(Buffer.from(key), Buffer.from(m[2]))) return null
  return { email, ...doc }
}

/** One message to the coach, or today's brief. The reply takes seconds, so it is written to a fresh copy of the data. */
export async function ask(d, acct, a = {}, token) {
  const now = Date.now(), z = typeof a.offset === 'number' ? a.offset : a.tz ? Math.round((now - Date.parse(inZone(a.tz, now).replace(' ', 'T') + 'Z')) / 9e5) * 15 : 0
  const show = m => ({ id: m.id, role: m.role, ...Coach.pictures(m.text, a.visuals), actions: Coach.lines(Coach.actions(m.text), d), applied: !!m.applied, ...(m.failed && { failed: m.failed }) })
  const said = typeof a.message === 'string' ? a.message.trim().slice(0, 4000) : '', key = new Date(now - z * 6e4).toISOString().slice(0, 10)
  if (!said && !a.brief) return { messages: (d.chat || []).slice(-20).map(show) }
  if (!said && d.brief?.id === key) return { messages: [show({ id: 'brief', role: 'assistant', text: d.brief.text })] }
  const model = /^anthropic\/claude-(haiku|sonnet|opus)-5\.5$/.test(d.prefs.models?.bearing) ? d.prefs.models.bearing : 'anthropic/claude-sonnet-5.5'
  const past = said ? (d.chat || []).slice(-19).map(m => ({ role: m.role, content: m.text })) : []
  const call = async messages => {
    const r = await fetch('https://ai-gateway.vercel.sh/v1/chat/completions', { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` },
      body: JSON.stringify({ model, max_tokens: 2048, messages }) })
    const text = r.ok && (await r.json()).choices?.[0]?.message?.content
    if (!text) throw new Error(`The coach is unavailable right now (${r.status}).`)
    return text
  }
  const text = await talk(d, [{ role: 'system', content: Coach.system(d, now, z) + (said ? '\n\n' + guide(d) : '') }, ...past, { role: 'user', content: said || Coach.BRIEF }], call, a.tz ? { tz: a.tz } : { offset: z })
  const reply = { id: said ? C.uuid() : 'brief', role: 'assistant', text }
  for (let n = 0; ; n++) {
    const doc = await load(acct.email); if (!doc) throw new Error('Could not save the reply')
    if (said) (doc.data.chat ||= []).push({ id: C.uuid(), role: 'user', text: said }, reply); else doc.data.brief = { id: key, text }
    const m = doc.data.memory || []; for (const f of Coach.facts(text)) if (!m.some(y => y.toLowerCase() === f.toLowerCase())) m.push(f)
    if (m.length) doc.data.memory = m.slice(-80)
    try { await save(acct.email, doc.data, doc.updateTime); break } catch (e) { if (n > 2) throw e }
  }
  Object.assign(acct, await load(acct.email))
  return { messages: [show(reply)] }
}

const VERSIONS = ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05']
// One JSON-RPC message in, one response out (or null for notifications and client responses).
async function answer(m, d, acct, token) {
  if (!m || typeof m !== 'object' || m.jsonrpc !== '2.0' || typeof m.method !== 'string') return m?.id === undefined ? null : { jsonrpc: '2.0', id: m.id ?? null, error: { code: -32600, message: 'Invalid request' } }
  if (m.id === undefined) return null
  const ok = result => ({ jsonrpc: '2.0', id: m.id, result }), allowed = t => C.mode(d, t.scope) !== 'off'
  switch (m.method) {
    case 'initialize': return ok({ protocolVersion: VERSIONS.includes(m.params?.protocolVersion) ? m.params.protocolVersion : VERSIONS[0], capabilities: { tools: { listChanged: false } }, serverInfo: { name: 'bearing', title: 'Bearing', version: '2.7.0' },
      instructions: 'Bearing is a planner: season goals, classes (with sub-projects) and projects, tasks, time blocks, focus sessions and a journal. Call get_overview first for names.' })
    case 'ping': return ok({})
    case 'tools/list': return ok({ tools: TOOLS.filter(allowed).map(({ scope, ...t }) => ({ ...t, annotations: { readOnlyHint: scope === 'read', destructiveHint: false } })) })
    case 'tools/call': {
      const t = TOOLS.find(t => t.name === m.params?.name), reply = (text, isError = false) => ok({ content: [{ type: 'text', text }], isError })
      if (!t) return reply(`Unknown tool ${m.params?.name}`, true)
      if (!allowed(t)) return reply(`The user allows ${t.scope} only after asking, or not at all. Ask them to set ${t.scope} to Allow in Bearing › Settings › Agents.`, true)
      try {
        const out = t.name === 'ask_coach' ? await ask(d, acct, m.params.arguments, token) : run(d, t.name, m.params.arguments || {})
        if (t.scope !== 'read') { await save(acct.email, d, acct.updateTime); Object.assign(acct, await load(acct.email)) } // fresh updateTime for the next write in a batch
        return reply(typeof out === 'string' ? out : JSON.stringify(out))
      } catch (e) { return reply(e.message, true) }
    }
    case 'resources/list': return ok({ resources: [] })
    case 'prompts/list': return ok({ prompts: [] })
  }
  return { jsonrpc: '2.0', id: m.id, error: { code: -32601, message: `Unknown method ${m.method}` } }
}

// Streamable HTTP MCP (stateless, JSON responses). Works with any MCP client: Claude, ChatGPT, Codex, Gemini, Cursor, Grok and others.
export default async function handler(req, res) {
  res.setHeader('access-control-allow-origin', '*'); res.setHeader('access-control-allow-methods', 'POST, GET, OPTIONS')
  res.setHeader('access-control-allow-headers', 'authorization, content-type, accept, mcp-session-id, mcp-protocol-version, last-event-id'); res.setHeader('access-control-expose-headers', 'mcp-session-id, www-authenticate')
  if (req.method === 'OPTIONS') return res.status(204).end()
  if (req.method !== 'POST') return res.setHeader('allow', 'POST, OPTIONS').status(405).json({ error: 'POST JSON-RPC to this URL. No SSE stream is offered.' })
  let body = req.body
  if (typeof body === 'string') try { body = JSON.parse(body) } catch { return res.status(400).json({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } }) }
  const batch = Array.isArray(body), msgs = batch ? body : [body]
  if (msgs.every(m => m?.id === undefined)) return res.status(202).end() // notifications need no answer, so skip the Firestore read
  const acct = await account(req).catch(() => null)
  if (!acct) return res.setHeader('www-authenticate', 'Bearer realm="bearing", error="invalid_token"').status(401)
    .json({ jsonrpc: '2.0', id: msgs.find(m => m?.id !== undefined)?.id ?? null, error: { code: -32001, message: 'Bad token. Copy it from Bearing › Settings › Agents › Remote.' } })
  const out = []
  for (const m of msgs) { const r = await answer(m, acct.data, acct, req.headers['x-vercel-oidc-token'] || process.env.VERCEL_OIDC_TOKEN || process.env.AI_GATEWAY_API_KEY); if (r) out.push(r) }
  if (!out.length) return res.status(202).end()
  res.json(batch ? out : out[0])
}
