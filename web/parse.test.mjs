// node parse.test.mjs: checks how the Raycast extension reads typed tasks (now = Tue 22 Dec 2026, 10:00)
import assert from 'node:assert'
import { parse } from '../raycast/src/parse.ts'
const places = { classes: [{ name: 'Biology', sub_projects: ['Lab 4'] }, { name: 'MakerWorks Lab' }, { name: 'Physics' }], projects: [{ name: 'Side Hustle' }] }
const now = new Date(2026, 11, 22, 10), k = d => d ? `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}` : ''
for (const [text, title, due = '', time = '', priority, area = '', sub = '', at = now] of [
  ['essay due Friday', 'essay', '2026-12-25'],
  ['Biology essay due next Fri p1', 'Biology essay', '2027-01-01', '', 4, 'Biology'],
  ['Draft 1 by next Tue 5pm for MakerWorks Lab p2', 'Draft 1', '2026-12-29', '17:00', 3, 'MakerWorks Lab'],
  ['call mom tomorrow at 5pm', 'call mom', '2026-12-23', '17:00'],
  ['call mom at 5pm tomorrow', 'call mom', '2026-12-23', '17:00'],
  ['call at 5pm with Sam on Friday', 'call with Sam', '2026-12-25', '17:00'],
  ['gym tmrw 6:30am', 'gym', '2026-12-23', '06:30'],
  ['dentist on the 5th at 9am', 'dentist', '2027-01-05', '09:00'],
  ['call Sam at 5pm', 'call Sam', '2026-12-22', '17:00'],
  ['call Sam at 9am', 'call Sam', '2026-12-23', '09:00'],
  ['pick up kit friday at 3', 'pick up kit', '2026-12-25', '15:00'],
  ['movie tonight at 8', 'movie', '2026-12-22', '20:00'],
  ['submit form Dec 30 17:45', 'submit form', '2026-12-30', '17:45'],
  ['lunch with Ana friday noon', 'lunch with Ana', '2026-12-25', '12:00'],
  ['check oven in 2 hours', 'check oven', '2026-12-22', '12:00'],
  ['pset in 3 days #physics', 'pset', '2026-12-25', '', undefined, 'Physics'],
  ['lab report for Biology Lab 4 on Dec 30 !!', 'lab report', '2026-12-30', '', 3, 'Biology', 'Lab 4'],
  ['finish deck eod urgent', 'finish deck', '2026-12-22', '', 4],
  ['groceries this weekend', 'groceries', '2026-12-26'],
  ['review notes next week', 'review notes', '2026-12-28'],
  ['pay rent on the 1st', 'pay rent', '2027-01-01'],
  ['ask if we may move the meeting', 'ask if we may move the meeting'],
  ['standup every monday 9am', 'standup every monday 9am'],
  ['read chapter 5 #bio tmrw', 'read chapter 5', '2026-12-23', '', undefined, 'Biology'],
  ['invoice clients 1/15 high priority', 'invoice clients', '2027-01-15', '', 3],
  ['email prof in 2 weeks', 'email prof', '2027-01-05'],
  ['Side Hustle landing page end of month', 'Side Hustle landing page', '2026-12-31', '', undefined, 'Side Hustle'],
  ['buy milk', 'buy milk'],
  ['submit application by Jan 10th p1', 'submit application', '2027-01-10', '', 4],
  ['meet Sam at the library tonight', 'meet Sam at the library', '2026-12-22'],
  ['study for midterm on monday', 'study for midterm', '2026-12-28'],
  ['Review every slide tomorrow', 'Review every slide', '2026-12-23'],
  ['Send weekly report by Friday', 'Send weekly report', '2026-12-25'],
  ['gym daily at 6am', 'gym daily at 6am'],
  ['water plants every other week', 'water plants every other week'],
  ['Submit report on the 15th of June', 'Submit report', '2027-06-15'],
  ['finish the 2nd draft', 'finish the 2nd draft'],
  ['finish the 2nd draft by Friday', 'finish the 2nd draft', '2026-12-25'],
  ['fix the lights on the 3rd floor', 'fix the lights on the 3rd floor'],
  ['submit the 21st century paper', 'submit the 21st century paper'],
  ['Sign in', 'Sign in'], ['Stand by', 'Stand by'], ['Read chapter 2 on', 'Read chapter 2 on'],
  ['Hand in by Friday', 'Hand in', '2026-12-25'],
  ['Log in on Friday', 'Log in', '2026-12-25'],
  ['essay due by Friday', 'essay', '2026-12-25'],
  ['essay due before Monday', 'essay', '2026-12-28'],
  ['essay due until Friday', 'essay', '2026-12-25'],
  ['rent due the 31st', 'rent', '2027-03-31', '', undefined, '', '', new Date(2027, 1, 10)],
]) {
  const r = parse(text, places, at)
  try { assert.deepEqual([r.title, k(r.due), r.time ?? '', r.priority, r.area ?? '', r.sub_project ?? ''], [title, due, time, priority, area, sub]) } catch (e) { console.log('FAIL', text, JSON.stringify(r)); process.exitCode = 1 }
}
if (!process.exitCode) console.log('PARSE PASSED')
