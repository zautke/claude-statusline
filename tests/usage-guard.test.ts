import { expect, test } from 'claude-code/testing'
// @ts-ignore: plain JS module of this plugin
import { DEFAULTS, loadConfig, duePause, dueNotes, resume, usageLine, wantsResume, readIntent } from '../hooks/usage-guard.js'

const NOW = Date.parse('2026-12-11T12:00:00Z')
const R = '2026-12-11T15:30:00Z' // window reset, 3h30m after NOW
const P85 = { at: 85, action: 'pause' }
const P95 = { at: 95, action: 'pause' }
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
  expect(c.rules.map((r: any) => r.at)).toEqual([70, 95])
})

test('duePause picks the highest crossed rule', () => {
  expect(duePause(undefined, [P85, P95], undefined, NOW)).toBeUndefined()
  expect(duePause(win(84.9), [P85, P95], undefined, NOW)).toBeUndefined()
  expect(duePause(win(86), [P85, P95], undefined, NOW)).toEqual(P85)
  expect(duePause(win(96), [P85, P95], undefined, NOW)).toEqual(P95)
})

test('a resume keeps lower rules quiet until the window resets; higher rules still fire', () => {
  const r = resume(P85, win(86), NOW)
  expect(duePause(win(90), [P85, P95], r, NOW)).toBeUndefined()
  expect(duePause(win(96), [P85, P95], r, NOW)).toEqual(P95)
  const next = { kind: 'five_hour', percentUsed: 86, resetsAt: '2026-12-11T20:30:00Z' } // the following window
  expect(duePause(next, [P85, P95], r, Date.parse(R) + 1000)).toEqual(P85)
  const r95 = resume(P95, win(96), NOW)
  expect(duePause(win(97), [P85, P95], r95, NOW)).toBeUndefined()
})

test('dueNotes returns crossed notes only', () => {
  const N70 = { at: 70, action: 'note', message: 'cheap' }
  expect(dueNotes(win(69), [N70, P85])).toEqual([])
  expect(dueNotes(win(71), [N70, P85])).toEqual([N70])
  expect(dueNotes(undefined, [N70])).toEqual([])
})

test('usageLine formats the windows it has, and nothing without data', () => {
  const line = usageLine([win(62), { kind: 'seven_day', percentUsed: 41 }], NOW)
  expect(line).toMatch(/^5h 62% \(resets \d\d:\d\d, 3h30m left\) · 7d 41%$/)
  expect(usageLine([], NOW)).toBe('')
  expect(usageLine(undefined, NOW)).toBe('')
})

test('a window whose reset time has passed is dead: no pause, no 5h line', () => {
  const after = Date.parse(R) + 1000
  expect(duePause(win(99), [P85], undefined, after)).toBeUndefined()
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

test('readIntent trusts only a well-formed verdict; confidence is clamped to 0-1', () => {
  const ok = (text: string) => readIntent({ isAnswered: true, text })
  expect(ok('{"intent":"continue","confidence":0.95,"reason":"go"}')).toEqual({ intent: 'continue', confidence: 0.95, reason: 'go' })
  expect(ok('```json\n{"intent":"other","confidence":1.7,"reason":"q"}\n```')).toEqual({ intent: 'other', confidence: 1, reason: 'q' })
  for (const t of ['', 'continue', '{"intent":"yes","confidence":1}', '{"intent":"continue"}', '{"intent":"continue","confidence":"high"}', '{"intent":"continue","confidence":0.9'])
    expect(ok(t)).toBeUndefined()
  expect(readIntent({ isAnswered: false, reason: 'api-error' })).toBeUndefined()
  expect(readIntent(undefined)).toBeUndefined()
})

test('loadConfig reads resume_model and resume_confidence; bad values keep the defaults', () => {
  expect(loadConfig('{"usage_guard":{"resume_model":" sonnet ","resume_confidence":0.75}}')).toMatchObject({ resumeModel: 'sonnet', resumeConfidence: 0.75 })
  for (const c of [0, 1.5, -1, '0.9', null]) expect(loadConfig(JSON.stringify({ usage_guard: { resume_confidence: c } })).resumeConfidence).toBe(0.9)
  expect(loadConfig('{"usage_guard":{"resume_model":""}}').resumeModel).toBe('haiku')
})
