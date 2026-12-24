// Writes the Mac and iPhone translations (build/strings/<lang>.lproj) from web/app/words.js and tools/apple-words.txt.
// A key in the text file may be cut short when it is the start of one full text in the Swift code; keys.txt lists those texts.
import fs from 'fs'
import { WORDS } from '../web/app/words.js'
const here = new URL('.', import.meta.url), keys = fs.readFileSync(new URL('keys.txt', here), 'utf8').split('\n').filter(Boolean)
const all = Object.fromEntries(keys.filter(k => WORDS[k]).map(k => [k, WORDS[k]])), bad = []
for (const l of fs.readFileSync(new URL('apple-words.txt', here), 'utf8').split('\n').filter(Boolean)) {
  const [k, ...w] = l.split('|'), hits = keys.includes(k) ? [k] : keys.filter(x => x.startsWith(k))
  if (w.length !== 4 || hits.length !== 1) { bad.push(`${hits.length} texts, ${w.length} languages: ${k}`); continue }
  // Each value must fill the same slot with the same type as in the English text.
  const slots = s => { let n = 0; return [...s.replace(/%%/g, '').matchAll(/%(?:(\d)\$)?(lld|@|u)/g)].map(m => (m[1] || ++n) + m[2]).sort().join() }
  for (const x of w) if (slots(x) !== slots(hits[0]) && !hits[0].startsWith('Good %@')) bad.push(`values differ: ${k} -> ${x}`)
  all[hits[0]] = w
}
if (bad.length) { console.error(bad.join('\n')); process.exit(1) }
const q = s => JSON.stringify(s).replaceAll('\\\\n', '\\n')
for (const [i, l] of ['es', 'fr', 'de', 'hi'].entries()) {
  const d = new URL(`../build/strings/${l}.lproj/`, here); fs.mkdirSync(d, { recursive: true })
  fs.writeFileSync(new URL('Localizable.strings', d), Object.entries(all).map(([k, w]) => `${q(k)} = ${q(w[i])};`).join('\n') + '\n')
}
const none = keys.filter(k => !all[k]); console.log(`${Object.keys(all).length} texts in 4 languages, ${none.length} stay in English` + (process.argv.includes('-v') ? '\n' + none.join('\n') : ''))
