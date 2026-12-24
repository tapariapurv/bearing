// Interface languages. Only the fixed text inside html`` templates is translated, by exact match, so what people typed is never touched.
import { html as raw } from './vendor/preact.js'
import { WORDS } from './words.js'

export const LANGS = [['en', 'English'], ['es', 'Español'], ['fr', 'Français'], ['de', 'Deutsch'], ['hi', 'हिन्दी']]
const known = l => LANGS.some(([k]) => k === l), system = () => (navigator.languages || [navigator.language]).map(l => l.slice(0, 2)).find(known) || 'en'
let now = system(), picked = false
/** The locale for dates: the picked language, or whatever the system uses. */
export const lang = () => picked ? now : undefined
export function setLang(l) { picked = known(l); now = picked ? l : system(); document.documentElement.lang = now }
const at = { es: 0, fr: 1, de: 2, hi: 3 }
export const t = s => now === 'en' || typeof s !== 'string' ? s : WORDS[s]?.[at[now]] || s
/** A sentence with values in it: fill('{0} left', x). */
export const fill = (s, ...v) => t(s).replace(/\{(\d)\}/g, (m, i) => v[i])
export const confirm = s => globalThis.confirm(t(s)), prompt = (s, v) => globalThis.prompt(t(s), v)
const piece = s => { const k = s.trim().replace(/\s+/g, ' '), v = k && t(k); return v && v !== k ? s.match(/^\s*/)[0] + v + s.match(/\s*$/)[0] : s }
/** Every fixed text in a template: between tags, and in the attributes people read or hear. */
export const swap = (strings, f = piece) => strings.join('\0').replace(/(^|>)([^<>]+)(?=<|$)/g, (m, a, b) => a + b.split('\0').map(f).join('\0'))
  .replace(/\b(placeholder|title|aria-label)="([^"\0]+)"/g, (m, a, b) => `${a}="${f(b)}"`).split('\0')
const cache = {}
export function html(strings, ...v) {
  if (now === 'en') return raw(strings, ...v)
  const c = cache[now] ||= new WeakMap(); let s = c.get(strings); if (!s) c.set(strings, s = swap(strings)); return raw(s, ...v)
}
