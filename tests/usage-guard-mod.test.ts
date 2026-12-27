import { expect, mock, test } from 'claude-code/testing'

const WEEK = new Date(Date.now() + 5 * 86400e3).toISOString()
const RESET = new Date(Date.now() + 2 * 3600e3).toISOString()
type World = { pct?: number; week?: number; sent?: any[]; slept?: number; files?: Record<string, string>; onSleep?: () => any; onWrite?: (e: any) => void; context?: any; config?: string; appends: any[]; toasts: any[]; aborts: any[]; prompts: any[]; judged: any[]; verdict?: any }

// Stubs everything beneath the mod: usage, config file, notices, toasts, the prompt and tool bottoms.
function world(on: any, init: { pct?: number; week?: number; config?: string; env?: Record<string, string>; configPath?: string; verdict?: any } = {}): World {
  const w: World = { ...init, appends: [], toasts: [], aborts: [], prompts: [], judged: [], sent: [], slept: 0, files: {} }
  const rateLimits = () => (w.pct === undefined ? [] : [
    { kind: 'five_hour', percentUsed: w.pct, resetsAt: RESET },
    { kind: 'seven_day', percentUsed: w.week ?? 41, ...(w.week === undefined ? {} : { resetsAt: WEEK }) },
  ])
  on('session.start', () => ({ cwd: '/work' }))
  on('command.register', () => ({ value: undefined }))
  on('process.run', async ($: any, e: any) => {
    if (/^sleep$|Start-Sleep/.test(`${e.argv[0]}`) || /Start-Sleep/.test(e.argv.join(' '))) { w.slept!++; await w.onSleep?.() }
    return { value: { exitCode: 0, stdout: '', stderr: '' } }
  })
  on('session.id', () => ({ value: 's1' }))
  on('clock.every', () => ({ deny: 'no timers here' }))
  on('clock.sleep', () => ({ deny: 'nor here' }))
  // Files with a version: the length of what they held, which is enough to tell one state from the next here.
  const version = (p: string) => (w.files![p] === undefined ? 0 : 1 + w.files![p].length)
  on('fs.stat', ($: any, e: any) => (version(e.path) ? { value: { kind: 'file', size: 1, mtimeMs: 0, isLink: false, version: version(e.path) } } : { deny: 'ENOENT' }))
  on('fs.write', ($: any, e: any) => {
    w.onWrite?.(e)
    if (e.ifVersion !== undefined && e.ifVersion !== version(e.path)) return { value: { isSet: false, version: version(e.path) } }
    w.files![e.path] = e.text
    return { value: e.ifVersion === undefined ? undefined : { isSet: true, version: version(e.path) } }
  })
  on('turn.step', async function* ($: any, e: any) {
    w.sent!.push(e)
    yield { kind: 'text', index: 0, text: 'x' }
    return { turnId: e.turnId, index: e.index, answer: 'x', toolUses: [], stopReason: 'end_turn', usage: { input_tokens: 1 } }
  })
  on('session.usage', () => ({ value: { startedAt: 0, context: w.context ?? {}, rateLimits: rateLimits() } }))
  on('fs.read', ($: any, e: any) => w.files![e.path] !== undefined ? { value: w.files![e.path] } : (w.config === undefined || (init.configPath && !e.path.replace(/\\/g, "/").endsWith(init.configPath)) ? { deny: 'ENOENT' } : { value: w.config }))
  on('session.append', ($: any, e: any, next: any) => { w.appends.push(e); return next(e) })
  on('ui.toast', ($: any, e: any) => { w.toasts.push(e); return { value: undefined } })
  on('ui.status', ($: any, e: any) => { (w as any).status = e.text; return { value: undefined } })
  on('turn.abort', ($: any, e: any) => { w.aborts.push(e); return { value: undefined } })
  on('prompt.submit', ($: any, e: any) => { w.prompts.push(e); return { text: e.text, context: e.context, origin: e.origin } })
  on('tool.call', () => ({ result: { stdout: 'ran', stderr: '', interrupted: false } }))
  on('session.measure', ($: any, e: any) => ({ changed: e.changed }))
  on('turn.start', ($: any, e: any) => ({ turnId: e.turnId }))
  // The intent check: w.verdict is the model's JSON reply (object), a raw reply (string), or absent for an API error.
  on('model.complete', ($: any, e: any) => {
    w.judged.push(e)
    const usage = { input_tokens: 1, output_tokens: 1, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 }
    if (w.verdict === undefined) return { value: { isAnswered: false, reason: 'api-error', status: 429, error: 'rate_limit', usage } }
    return { value: { isAnswered: true, text: typeof w.verdict === 'string' ? w.verdict : JSON.stringify(w.verdict), usage } }
  })
  mock.env(on, init.env || { HOME: '/home/u' })
  ;(w as any).rateLimits = rateLimits
  return w
}

const settle = async () => { for (let i = 0; i < 20; i++) await Promise.resolve() }
const start = async ($: any) => { await $.session.start({ surface: 'terminal', isInteractive: true, cwd: '/work' }); await settle() }
const measure = async ($: any, w: World) =>
  $.session.measure({ context: {}, rateLimits: (w as any).rateLimits(), changed: ['rateLimits'] })
const person = ($: any, text: string) => $.prompt.submit({ text, wait: false, origin: { kind: 'composer' } })
const step = ($: any, turnId: string, index: number, agentId?: string) =>
  $.turn.step({ turnId, index, model: 'm', messageCount: 1, ...(agentId ? { agentId } : {}) })
const drain = async (s: any) => { const it = s[Symbol.asyncIterator](); let r; do { r = await it.next() } while (!r.done); return r.value }
// The main loop's next request: 'sent', or the reason it was held.
let turns = 0
const main = async ($: any, w: World) => { const n = w.sent!.length; const r = await drain(step($, `t${++turns}`, 0)); return w.sent!.length > n ? 'sent' : r.answer }
const SHARED = '/home/u/.claude/claude-statusline/usage.json'
const bash = ($: any, agentId?: string) => $.tool.call({ tool: 'Bash', command: 'ls', ...(agentId ? { agentId } : {}) })
const ctx = (w: World) => (w.prompts[w.prompts.length - 1].context || []).join('\n')

test('below the threshold tools run and a person prompt carries the usage line', async ($, on) => {
  const w = world(on, { pct: 50 })
  await start($)
  expect(await main($, w)).toBe('sent')
  await person($, 'hi')
  expect(ctx(w)).toMatch(/^\[usage\] 5h 50% \(resets \d\d:\d\d, \dh\d\dm left\) · 7d 41%$/)
})

test('crossing 85% pauses every loop and tells the person', async ($, on) => {
  const w = world(on, { pct: 50 })
  await start($)
  w.pct = 86
  await measure($, w)
  expect(JSON.stringify(w.appends)).toContain('reached the 85% pause rule')
  expect((w as any).status).toMatch(/Say you want to continue to resume\.$/)
  expect(JSON.stringify(w.appends)).toContain('is held back and not sent.')
  expect(await main($, w)).toBe('Paused by the usage guard at 5h 86%. Nothing was sent; say you want to continue.')
  expect((await bash($, 'a1')).deny).toBeUndefined() // a tool already asked for costs nothing: its result waits
})

test('a threshold crossed between measurements is caught before the next request', async ($, on) => {
  const w = world(on, { pct: 50 })
  await start($)
  w.pct = 90
  expect(await main($, w)).toMatch(/^Paused by the usage guard at 5h 90%/)
})

test('a non-person prompt does not resume; requests stay held', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  await $.prompt.submit({ text: '<task-notification>done</task-notification>', wait: false, origin: { kind: 'task-notification' } })
  expect(ctx(w)).toContain('Work is paused')
  expect(await main($, w)).toMatch(/^Paused by the usage guard/)
})

test('the person reply resumes and is not re-paused by the same rule', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  await person($, 'Resume: finish the tests only')
  expect(ctx(w)).toContain('The user resumed')
  expect((w as any).status).toBeUndefined()
  w.pct = 90
  await measure($, w)
  expect(await main($, w)).toBe('sent')
})

test('a higher pause rule still fires after a resume', async ($, on) => {
  const w = world(on, { pct: 86, config: '{"usage_guard":{"rules":[{"at":85,"action":"pause"},{"at":95,"action":"pause"}]}}' })
  await start($)
  await measure($, w)
  await person($, 'continue')
  w.pct = 96
  expect(await main($, w)).toMatch(/^Paused by the usage guard at 5h 96%/)
})

test('turning the guard off while paused lifts the pause', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  w.config = '{"usage_guard":{"enabled":false}}'
  await person($, 'ok')
  expect(await main($, w)).toBe('sent')
})

test('without usage data nothing is injected and nothing pauses', async ($, on) => {
  const w = world(on)
  await start($)
  await measure($, w)
  expect(await main($, w)).toBe('sent')
  await person($, 'hi')
  expect(ctx(w)).toBe('')
  expect(w.appends.length).toBe(0)
})

test('a note rule adds its message once crossed', async ($, on) => {
  const w = world(on, { pct: 72, config: '{"usage_guard":{"rules":[{"at":70,"action":"note","message":"Prefer cheap steps."}]}}' })
  await start($)
  await person($, 'hi')
  expect(ctx(w)).toContain('[usage guard 5h 70%] Prefer cheap steps.')
})

test('turn.step forwards the stream untouched when not paused', async ($, on) => {
  const w = world(on, { pct: 10 })
  await start($)
  await $.turn.start({ text: 'go', turnId: 't1' })
  const r = await drain(step($, 't1', 0))
  expect(r.answer).toBe('x')
  expect(w.aborts.length).toBe(0)
})

test('a window reset while paused keeps the pause until the person replies', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  w.pct = 3
  await measure($, w)
  expect(await main($, w)).toMatch(/^Paused by the usage guard/)
})

test('a slash command does not resume: it is held back with the reason', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  const r = await $.prompt.submit({ text: '/statusline-resets status', wait: false, origin: { kind: 'composer' }, command: { name: 'statusline-resets', args: 'status' } })
  expect(r.drop).toMatch(/^⏸ Usage guard: work is paused \(5h 86%, pause rule 85%, resets .*\)\. This command was not run\. To continue, say plainly/)
  expect(w.judged.length).toBe(0) // a slash command is never sent to the model
  expect(await main($, w)).toMatch(/^Paused by the usage guard/)
})

test('with no answer from the intent check, only the resume words continue; every other prompt is held back', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  for (const text of ['git status', 'run the tests', 'resume?', 'continue what?', 'please resume', 'resumed', 'ok', '']) {
    const r = await person($, text)
    expect(r.drop).toMatch(/This prompt was not sent: the intent check got no answer from haiku, so only a prompt that starts with "resume", "continue", or "override" continues, e\.g\. "resume: finish the PR"\.$/)
  }
  expect(w.prompts.length).toBe(0) // none reached the model
  expect((w as any).status).toMatch(/^⏸ Usage guard/) // the pause stands
  expect(await main($, w)).toMatch(/^Paused by the usage guard/)
  await person($, 'override - ship it')
  expect(ctx(w)).toContain('The user resumed')
  expect(await main($, w)).toBe('sent')
})

test('resume_words in the config replace the defaults', async ($, on) => {
  const w = world(on, { pct: 86, config: '{"usage_guard":{"resume_words":["Proceed"]}}' })
  await start($)
  await measure($, w)
  expect((await person($, 'resume')).drop).toMatch(/only a prompt that starts with "proceed" continues/) // no verdict: words decide
  await person($, 'proceed, carefully')
  expect(ctx(w)).toContain('The user resumed')
})

test('an agent notification during a pause still enters, so its report is kept, but requests stay held', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  const r = await $.prompt.submit({ text: '<task-notification>report</task-notification>', wait: false, origin: { kind: 'task-notification' } })
  expect(r.drop).toBeUndefined()
  expect(ctx(w)).toContain('Work is paused')
  expect(await main($, w)).toMatch(/^Paused by the usage guard/)
})

test('on Windows the config is read from USERPROFILE even when HOME is set', async ($, on) => {
  const w = world(on, { pct: 90, config: '{"usage_guard":{"enabled":false}}', configPath: 'C:/Users/u/.claude/statusline.json',
    env: { OS: 'Windows_NT', HOME: '/c/msys/home/u', USERPROFILE: 'C:/Users/u' } })
  await start($)
  expect(await main($, w)).toBe('sent')
})

const GO = { intent: 'continue', reason: 'explicit go-ahead after the pause' }

test('the intent check resumes on a confident "continue" verdict, and is sent the prompt, the pause and the schema', async ($, on) => {
  const w = world(on, { pct: 86, verdict: GO })
  await start($)
  await measure($, w)
  await person($, "ok I've seen it, carry on with the PR")
  expect(w.judged.length).toBe(1)
  expect(w.judged[0]).toMatchObject({ model: 'haiku', effort: 'low', timeoutMs: 10000 })
  expect(w.judged[0].prompt).toContain("ok I've seen it, carry on with the PR")
  expect(w.judged[0].prompt).toContain('reached the 85% pause rule')
  expect(w.judged[0].system).toContain('They need not mention the pause')
  expect(w.judged[0].schema.required).toEqual(['reason', 'intent'])
  expect(ctx(w)).toContain('The user resumed')
  expect(await main($, w)).toBe('sent')
})

test('a verdict of "other" holds the prompt back and says why', async ($, on) => {
  const w = world(on, { pct: 86, verdict: { intent: 'other', reason: 'a new task on its own' } })
  await start($)
  await measure($, w)
  const a = await person($, 'run the tests')
  expect(a.drop).toMatch(/This prompt was not sent: it does not read as a clear go-ahead \(a new task on its own\)\. To continue, say plainly that you want to go on despite the pause/)
  w.verdict = { ...GO } // even a resume word is the model's call while it answers
  w.verdict.intent = 'other'
  expect((await person($, 'resume?')).drop).toMatch(/clear go-ahead/)
  expect(w.prompts.length).toBe(0)
  expect(await main($, w)).toMatch(/^Paused by the usage guard/)
})

test('resume_model in the config sets the model', async ($, on) => {
  const w = world(on, { pct: 86, verdict: { intent: 'continue', reason: 'r' },
    config: '{"usage_guard":{"resume_model":"sonnet"}}' })
  await start($)
  await measure($, w)
  await person($, 'go on')
  expect(w.judged[0].model).toBe('sonnet')
  expect(ctx(w)).toContain('The user resumed')
})

test('an unreadable verdict counts as no answer: the resume words decide', async ($, on) => {
  const w = world(on, { pct: 86, verdict: 'sure, continue!' })
  await start($)
  await measure($, w)
  expect((await person($, 'go on')).drop).toMatch(/got no answer from haiku/)
  await person($, 'resume: finish')
  expect(ctx(w)).toContain('The user resumed')
})

test('no intent check runs when nothing is paused', async ($, on) => {
  const w = world(on, { pct: 50, verdict: GO })
  await start($)
  await measure($, w)
  await person($, 'hi')
  expect(w.judged.length).toBe(0)
})

test('the 7d window pauses too, at 96% with 5h low (the 2026-12-27 loss)', async ($, on) => {
  const w = world(on, { pct: 38, week: 95 })
  await start($)
  expect(await main($, w)).toBe('sent')
  w.week = 96
  expect(await main($, w)).toMatch(/^Paused by the usage guard at 7d 96%/)
  expect(JSON.stringify(w.appends)).toMatch(/7d usage 96% reached the 96% pause rule \(resets \w{3} \d\d:\d\d, [45]d\d+h left\)/)
})

test('a subagent request waits in place, unsent, and goes out once the person continues', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  w.onSleep = async () => { expect(w.sent!.length).toBe(0); if (w.slept === 3) await person($, 'continue') }
  const r = await drain(step($, 'a-turn', 4, 'a1'))
  expect(w.slept).toBe(3)
  expect(r.answer).toBe('x') // the real answer: nothing was made up for the agent
  expect(w.sent!.map((e) => e.agentId)).toEqual(['a1'])
})

test('a go-ahead for 5h does not let a request past a due 7d rule', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  w.week = 97
  await person($, 'continue')
  expect(await main($, w)).toMatch(/at 7d 97%/)
})

test('what one session reads after a response reaches the others: an idle one stops before its first request', async ($, on) => {
  const w = world(on, { pct: 7 })
  await start($)
  w.files![SHARED] = JSON.stringify({ five_hour: { pct: 86, resetsAt: RESET, at: Date.now() } }) // another process wrote it
  expect(await main($, w)).toMatch(/at 5h 86%/)
})

test('a session on an API key neither reads nor writes the shared reading', async ($, on) => {
  const w = world(on)
  await start($)
  const other = JSON.stringify({ five_hour: { pct: 99, resetsAt: RESET, at: Date.now() } })
  w.files![SHARED] = other
  expect(await main($, w)).toBe('sent')
  expect(w.files![SHARED]).toBe(other)
})

test('a response shares its reading', async ($, on) => {
  const w = world(on, { pct: 50, week: 60 })
  await start($)
  await drain(step($, 'a-turn', 0, 'a1')) // a subagent's response counts as well
  expect(Object.keys(w.files!).filter((f) => f.startsWith('/home/u/.claude/'))).toEqual([SHARED])
  const s = JSON.parse(w.files![SHARED])
  expect([s.five_hour.pct, s.seven_day.pct]).toEqual([50, 60])
})

test('with nobody to ask (claude -p) the main loop waits too', async ($, on) => {
  const w = world(on, { pct: 86 })
  await $.session.start({ surface: null, isInteractive: false, cwd: '/work' }); await settle()
  w.onSleep = async () => { if (w.slept === 2) await person($, 'continue') }
  expect(await main($, w)).toBe('sent')
  expect(w.slept).toBe(2)
})

// ---- ways past a pause, each found by review ----
test('a session whose own reading is old never lowers the shared one: only a response makes a reading news', async ($, on) => {
  const w = world(on, { pct: 10, week: 80 })
  await start($)
  const old = JSON.stringify({ seven_day: { pct: 97, resetsAt: WEEK, at: Date.now() - 10 * 60e3 } })
  w.files![SHARED] = old
  expect(await main($, w)).toMatch(/at 7d 97%/)
  await measure($, w) // the held turn ends, and is measured
  expect(w.files![SHARED]).toBe(old)
})

test('a usage pause takes over from a compact pause, which holds no requests', async ($, on) => {
  const w = world(on, { pct: 50 })
  w.context = { tokens: 95000, window: 1e6, breakdown: { autoCompactThreshold: 100000, isAutoCompactEnabled: true, apiUsage: null } }
  await start($)
  expect((await bash($)).deny).toMatch(/^COMPACT PAUSE/)
  w.pct = 96
  w.onSleep = async () => { expect(w.sent!.length).toBe(0); await person($, 'continue') }
  await drain(step($, 'a-turn', 1, 'a1'))
  expect(w.slept).toBe(1)
})

test('during a usage pause no compaction is sent: an agent waits with it, the main loop skips it', async ($, on) => {
  const w = world(on, { pct: 86 })
  const ran: any[] = []
  on('session.compact', ($: any, e: any) => { ran.push(e); return { skip: 'reached the engine' } })
  await start($)
  await measure($, w)
  expect((await $.session.compact({ trigger: 'auto' } as any)).skip).toMatch(/^Usage guard/)
  expect((await $.session.compact({ trigger: 'precompute' } as any)).skip).toMatch(/^Usage guard/)
  w.onSleep = async () => { expect(ran.length).toBe(0); await person($, 'continue') }
  await $.session.compact({ trigger: 'auto', agentId: 'a1' } as any)
  expect([w.slept, ran.length]).toEqual([1, 1])
})

test('a hold that cannot wait still sends nothing', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  w.onSleep = () => { throw new Error('no sleep here') }
  const r = await drain(step($, 'a-turn', 1, 'a1'))
  expect(r.answer).toMatch(/^Paused by the usage guard/)
  expect(w.sent!.length).toBe(0)
})

test('a turn that is made to go on after its paused answer waits instead of answering in a loop', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  expect((await drain(step($, 't9', 0))).answer).toMatch(/^Paused/)
  w.onSleep = async () => { await person($, 'continue') }
  expect((await drain(step($, 't9', 1))).answer).toBe('x')
  expect(w.slept).toBe(1)
})

test('two sessions that share at once: the slower one merges the higher reading instead of overwriting it', async ($, on) => {
  const w = world(on, { pct: 84 })
  await start($)
  let once = false
  w.onWrite = (e) => { // another session writes 86% between our read and our write
    if (e.path === SHARED && !once) { once = true; w.files![SHARED] = JSON.stringify({ five_hour: { pct: 86, resetsAt: RESET, at: Date.now() } }) }
  }
  expect(await main($, w)).toBe('sent')
  expect(JSON.parse(w.files![SHARED]).five_hour.pct).toBe(86)
  expect(await main($, w)).toMatch(/at 5h 86%/)
})
