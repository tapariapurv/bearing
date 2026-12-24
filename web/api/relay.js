// Lets the web, Windows, Linux and Android apps reach other task apps, which don't answer browsers directly.
// Only for signed-in people, only https on public addresses. Keys pass through: nothing here is stored or logged.
import https from 'node:https'
import dns from 'node:dns'
import net from 'node:net'
import { account } from './mcp.js'

const MAX = 4e6, HEADERS = /^(authorization|accept|content-type|if-match|notion-version|ocs-apirequest|private-token|x-api-key|x-redmine-api-key)$/
const blocked = new net.BlockList()
for (const [a, n] of [['0.0.0.0', 8], ['10.0.0.0', 8], ['100.64.0.0', 10], ['127.0.0.0', 8], ['169.254.0.0', 16], ['172.16.0.0', 12], ['192.0.0.0', 24], ['192.168.0.0', 16], ['198.18.0.0', 15], ['224.0.0.0', 3]]) blocked.addSubnet(a, n)
/** IPv4 only: with no IPv6 there is no mapped or tunnelled address to slip past the list. */
export const isPublic = ip => net.isIPv4(ip) && !blocked.check(ip)
// Checked on the address the socket really connects to, so a name that changes its answer can't get around it.
const lookup = (name, o, cb) => dns.lookup(name, { family: 4, all: true }, (e, l) => {
  if (!e && !l.every(x => isPublic(x.address))) e = Error('That address is on a private network. Import from it in the Mac app.')
  e ? cb(e) : o.all ? cb(null, l) : cb(null, l[0].address, 4)
})

export const send = ({ method = 'GET', url, headers = {}, body }) => new Promise((yes, no) => {
  const u = new URL(url)
  if (u.protocol !== 'https:' || u.username || !/^(GET|POST|PUT|PATCH)$/.test(method)) return no(Error('Only https addresses work here.'))
  if (net.isIP(u.hostname.replace(/[[\]]/g, '')) && !isPublic(u.hostname)) return no(Error('That address is on a private network. Import from it in the Mac app.'))
  const h = Object.fromEntries(Object.entries(headers).filter(([k, v]) => HEADERS.test(k.toLowerCase()) && typeof v === 'string')); h['user-agent'] = 'Bearing'
  if (body) h['content-length'] = Buffer.byteLength(body)
  const r = https.request(u, { method, headers: h, lookup, timeout: 25000 }, a => {
    const l = []; let n = 0
    a.on('data', d => (n += d.length) > MAX ? r.destroy(Error('That answer is too long.')) : l.push(d)).on('end', () => yes({ status: a.statusCode, text: Buffer.concat(l).toString() })).on('error', no)
  })
  r.on('timeout', () => r.destroy(Error('That address took too long to answer.'))).on('error', no).end(body)
})

export default async function handler(req, res) {
  if (req.method === 'OPTIONS') return res.status(204).end()
  if (req.method !== 'POST') return res.status(405).end()
  if (!(await account(req, 'webKey').catch(() => null))) return res.status(401).json({ error: 'Sign in again.' })
  try { res.json(await send(req.body || {})) } catch (e) { res.status(502).json({ error: e.message }) }
}
