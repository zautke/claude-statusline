import { expect, test } from 'claude-code/testing'
// @ts-ignore: plain JS module of this plugin
import { DEFAULTS, loadConfig, duePause, dueNotes, mergeUsage, parseShared, resetText, resume, usageLine, wantsResume, readIntent } from '../hooks/usage-guard.js'

const NOW = Date.parse('2026-12-11T12:00:00Z')
const R = '2026-12-11T15:30:00Z' // window reset, 3h30m after NOW
const P85 = { at: 85, window: '5h', action: 'pause' }
const P95 = { at: 95, window: '5h', action: 'pause' }
const W96 = { at: 96, window: '7d', action: 'pause' }
const W98 = { at: 98, window: '7d', action: 'pause' }
const ruleOf = (w: any, rules: any[], resumed: any, now: number) => duePause(Array.isArray(w) ? w : w && [w], rules, resumed && { [w.kind === 'seven_day' ? '7d' : '5h']: resumed }, now)?.rule
const win = (pct: number) => ({ kind: 'five_hour', percentUsed: pct, resetsAt: R })

test('loadConfig falls back to the default pause, never to off', () => {
  expect(loadConfig('')).toEqual(DEFAULTS)
  expect(loadConfig('{bad')).toEqual(DEFAULTS)
  expect(loadConfig('{"usage_guard":"nope"}')).toEqual(DEFAULTS)
  expect(loadConfig('{"usage_guard":{"rules":[{"at":"x","action":"pause"}]}}').rules).toEqual(DEFAULTS.rules)
})

test('loadConfig reads a BOM-prefixed file, honours an explicit empty list, sorts rules', () => {
  expect(loadConfig('\uFEFF{"usage_guard":{"inject":false}}').inject).toBe(false)
  expect(loadConfig('{"usage_guard":{"rules":[]}}').rules).toEqual([])
  const c = loadConfig('{"usage_guard":{"enabled":false,"rules":[{"at":95,"action":"pause"},{"at":70,"action":"note","message":"m"}]}}')
  expect(c.enabled).toBe(false)
  expect(c.rules.map((r: any) => `${r.window} ${r.at}`)).toEqual(['5h 70', '5h 95', '7d 96', '7d 98'])
})

test('duePause picks the highest crossed rule', () => {
  expect(ruleOf(undefined, [P85, P95], undefined, NOW)).toBeUndefined()
  expect(ruleOf(win(84.9), [P85, P95], undefined, NOW)).toBeUndefined()
  expect(ruleOf(win(86), [P85, P95], undefined, NOW)).toEqual(P85)
  expect(ruleOf(win(96), [P85, P95], undefined, NOW)).toEqual(P95)
})

test('a resume keeps lower rules quiet until the window resets; higher rules still fire', () => {
  const r = resume(P85, win(86), NOW)
  expect(ruleOf(win(90), [P85, P95], r, NOW)).toBeUndefined()
  expect(ruleOf(win(96), [P85, P95], r, NOW)).toEqual(P95)
  const next = { kind: 'five_hour', percentUsed: 86, resetsAt: '2026-12-11T20:30:00Z' } // the following window
  expect(ruleOf(next, [P85, P95], r, Date.parse(R) + 1000)).toEqual(P85)
  const r95 = resume(P95, win(96), NOW)
  expect(ruleOf(win(97), [P85, P95], r95, NOW)).toBeUndefined()
})

test('dueNotes returns crossed notes only', () => {
  const N70 = { at: 70, window: '5h', action: 'note', message: 'cheap' }
  expect(dueNotes([win(69)], [N70, P85], NOW)).toEqual([])
  expect(dueNotes([win(71)], [N70, P85], NOW)).toEqual([N70])
  expect(dueNotes(undefined, [N70], NOW)).toEqual([])
})

test('usageLine formats the windows it has, and nothing without data', () => {
  const line = usageLine([win(62), { kind: 'seven_day', percentUsed: 41 }], NOW)
  expect(line).toMatch(/^5h 62% \(resets \d\d:\d\d, 3h30m left\) · 7d 41%$/)
  expect(usageLine([], NOW)).toBe('')
  expect(usageLine(undefined, NOW)).toBe('')
})

test('a window whose reset time has passed is dead: no pause, no 5h line', () => {
  const after = Date.parse(R) + 1000
  expect(ruleOf(win(99), [P85], undefined, after)).toBeUndefined()
  expect(usageLine([win(99), { kind: 'seven_day', percentUsed: 41 }], after)).toBe('7d 41%')
})

test('wantsResume accepts only a leading resume word, standing alone, in a first sentence that asks nothing', () => {
  const W = DEFAULTS.resumeWords
  for (const t of ['resume', 'Resume: finish the PR', '  CONTINUE  ', 'override - go', 'continue.', 'resume. then a question?', 'resume\nwhy?', 'continue\u2014fine'])
    expect(wantsResume(t, W)).toBe(true)
  for (const t of ['', 'resume?', 'continue what?', 'continue with statusline.json?', 'resume at 3.5%?', 'resume.now?', 'resumed', 'resumes work', 'resume2', 'please resume', 'git status', 'ok', 'go on', '/resume'])
    expect(wantsResume(t, W)).toBe(false)
})

test('loadConfig reads resume_words: single words, lower-cased; none valid keeps the defaults', () => {
  expect(loadConfig('{"usage_guard":{"resume_words":["Go","x y",3,""]}}').resumeWords).toEqual(['go'])
  expect(loadConfig('{"usage_guard":{"resume_words":[]}}').resumeWords).toEqual(DEFAULTS.resumeWords)
  expect(loadConfig('{"usage_guard":{}}').resumeWords).toEqual(['resume', 'continue', 'override'])
})

test('readIntent trusts only a well-formed verdict', () => {
  const ok = (text: string) => readIntent({ isAnswered: true, text })
  expect(ok('{"reason":"go","intent":"continue"}')).toEqual({ intent: 'continue', reason: 'go' })
  expect(ok('```json\n{"reason":"q","intent":"other"}\n```')).toEqual({ intent: 'other', reason: 'q' })
  for (const t of ['', 'continue', '{"intent":"yes"}', '{"reason":"go"}', '{"intent":"continue"'])
    expect(ok(t)).toBeUndefined()
  expect(readIntent({ isAnswered: false, reason: 'api-error' })).toBeUndefined()
  expect(readIntent(undefined)).toBeUndefined()
})

test('loadConfig reads resume_model; an empty one keeps the default', () => {
  expect(loadConfig('{"usage_guard":{"resume_model":" sonnet "}}').resumeModel).toBe('sonnet')
  expect(loadConfig('{"usage_guard":{"resume_model":""}}').resumeModel).toBe('haiku')
})

// ---- the 7d window, and one reading for all sessions ----
const R7 = '2026-12-13T21:00:00Z'
const week = (pct: number) => ({ kind: 'seven_day', percentUsed: pct, resetsAt: R7 })

test('the 7d window pauses at 96 by default, on its own or before 5h, and a go-ahead for one window is not one for the other', () => {
  expect(duePause([win(38), week(95)], DEFAULTS.rules, {}, NOW)).toBeUndefined()
  expect(duePause([win(38), week(96)], DEFAULTS.rules, {}, NOW)).toEqual({ rule: W96, win: week(96) }) // 2026-12-27, 06:52Z
  expect(duePause([win(90), week(96)], DEFAULTS.rules, {}, NOW)?.rule).toEqual(W96)
  const past = { '7d': resume(W96, week(96), NOW) }
  expect(duePause([win(90), week(97)], DEFAULTS.rules, past, NOW)?.rule).toEqual(P85)
  expect(duePause([win(38), week(98)], DEFAULTS.rules, past, NOW)?.rule).toEqual(W98)
})

test('a second stop follows a go-ahead past the first', () => {
  const past = { '5h': resume(P85, win(86), NOW) }
  expect(duePause([win(94)], DEFAULTS.rules, past, NOW)).toBeUndefined()
  expect(duePause([win(95)], DEFAULTS.rules, past, NOW)?.rule).toEqual(P95)
})

test('rules: an unknown window is refused; 7d rules of the config replace the default ones', () => {
  expect(loadConfig('{"usage_guard":{"rules":[{"at":50,"window":"1y","action":"pause"}]}}').rules).toEqual(DEFAULTS.rules)
  expect(loadConfig('{"usage_guard":{"rules":[{"at":90,"window":"7d","action":"pause"}]}}').rules).toEqual([{ at: 90, window: '7d', action: 'pause' }])
})

const shared = (pct: number, at = NOW - 1000, resetsAt = R) => ({ five_hour: { pct, at, resetsAt } })

test('a stale session takes the higher shared reading of the same window', () => {
  expect(mergeUsage([win(7)], shared(80), NOW, false).windows).toEqual([win(80)])
  expect(mergeUsage([week(17)], shared(80), NOW, false).windows).toEqual([week(17), win(80)]) // its own 5h window has reset
  expect(mergeUsage([], shared(80), NOW, true)).toEqual({ windows: [], share: undefined }) // an API key: no windows, ever
  expect(mergeUsage([win(7)], shared(80, NOW - 1000, '2026-12-11T15:30:04Z'), NOW, false).windows[0].percentUsed).toBe(80)
  expect(mergeUsage([win(81)], shared(80), NOW, false)).toEqual({ windows: [win(81)], share: undefined }) // not fresh: not news
})

test('a reading from another window never mixes in: the later window wins, a past one is ignored', () => {
  const later = '2026-12-11T20:30:00Z'
  expect(mergeUsage([win(99)], shared(3, NOW, later), NOW, false).windows[0]).toEqual({ kind: 'five_hour', percentUsed: 3, resetsAt: later })
  expect(mergeUsage([win(2)], shared(99, NOW, '2026-12-11T11:00:00Z'), NOW, true).windows).toEqual([win(2)])
})

test('a fresh reading is shared when it is higher, or once the higher one is old', () => {
  expect(mergeUsage([win(81)], shared(80), NOW, true).share).toEqual({ five_hour: { pct: 81, resetsAt: R, at: NOW } })
  expect(mergeUsage([win(79)], shared(80), NOW, true)).toEqual({ windows: [win(80)], share: undefined })
  expect(mergeUsage([win(10)], shared(80, NOW - 6 * 60e3), NOW, true)).toEqual({ windows: [win(10)], share: { five_hour: { pct: 10, resetsAt: R, at: NOW } } })
  expect(mergeUsage([week(97)], shared(80), NOW, true).share).toEqual({ ...shared(80), seven_day: { pct: 97, resetsAt: R7, at: NOW } })
})

test('an unreadable shared file is no reading', () => {
  for (const raw of ['', '{bad', 'null', '[]', '{"five_hour":{"pct":"9","at":1,"resetsAt":"x"}}']) expect(parseShared(raw)).toEqual({})
  expect(parseShared(JSON.stringify(shared(80)))).toEqual(shared(80))
})

test('a reset more than a day away names the day', () => {
  expect(resetText(R7, NOW)).toMatch(/^resets (Sat|Sun|Mon) \d\d:\d\d, 2d9h left$/)
})
