// OAuth (PKCE) for apps that reach Bearing through this server, like Raycast where the Bearing app isn't running.
// connect.html signs in with Google (Firebase Auth) and POSTs the ID token here for a short-lived code;
// the app then trades the code and its PKCE verifier for a token that api/mcp.js accepts like an agent key.
import crypto from 'node:crypto'
import { load } from './mcp.js'

export const API_KEY = 'AIzaSyCFGzhDmmbk7kwbEMD7LVoeTtc43mx8Cus' // Firebase web key: public by design
const b64 = s => Buffer.from(s).toString('base64url')
const secret = () => crypto.createHash('sha256').update('bearing-connect:' + JSON.parse(process.env.GOOGLE_SA).private_key).digest()
export const sign = s => crypto.createHmac('sha256', secret()).update(s).digest('hex')
const same = (a, b) => a.length === b.length && crypto.timingSafeEqual(Buffer.from(a), Buffer.from(b))
// Tied to the agent key, so Turn Off in Settings › Agents › Remote signs these apps out too.
export const accessToken = (email, data) => `bt_${b64(email)}_${sign(`${email}|${data.prefs.agentKey || ''}`)}`
export const checkToken = (email, data, mac) => same(mac, sign(`${email}|${data.prefs.agentKey || ''}`))

export default async function handler(req, res) {
  if (req.method === 'GET') return res.json({ key: API_KEY }) // for the web app's Google Tasks sign-in
  if (req.method !== 'POST') return res.status(405).end()
  const b = typeof req.body === 'string' ? Object.fromEntries(new URLSearchParams(req.body)) : req.body || {}
  try {
    if (b.id_token) { // from connect.html
      const r = await (await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${API_KEY}`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ idToken: b.id_token }) })).json()
      const u = r.users?.[0]
      if (!u?.email || !u.emailVerified) return res.status(401).json({ error: "Google didn't confirm that email." })
      if (!(await load(u.email))) return res.status(404).json({ error: `There's no Bearing cloud account for ${u.email}. Sign in with Google in the Bearing app to turn on sync, or use a Remote Key.` })
      if (!/^[A-Za-z0-9_-]{43,128}$/.test(b.code_challenge || '')) return res.status(400).json({ error: 'Missing code_challenge.' })
      const p = b64(JSON.stringify({ e: u.email, c: b.code_challenge, x: Date.now() + 5 * 60000 }))
      return res.json({ code: `${p}.${sign(p)}` })
    }
    if (b.grant_type === 'authorization_code') { // from the app
      const [p, mac] = String(b.code || '').split('.')
      if (!p || !mac || !same(mac, sign(p))) return res.status(400).json({ error: 'invalid_grant' })
      const { e, c, x } = JSON.parse(Buffer.from(p, 'base64url'))
      if (Date.now() > x || crypto.createHash('sha256').update(String(b.code_verifier || '')).digest('base64url') !== c) return res.status(400).json({ error: 'invalid_grant' })
      const doc = await load(e)
      if (!doc) return res.status(400).json({ error: 'invalid_grant' })
      return res.json({ access_token: accessToken(e, doc.data), token_type: 'Bearer' })
    }
    res.status(400).json({ error: 'unsupported_grant_type' })
  } catch (e) { res.status(500).json({ error: e.message }) }
}
