import { expect, mock, test } from 'claude-code/testing'
// @ts-ignore: plain JS module of this plugin
import { DEFAULTS, loadConfig, reading } from '../hooks/compact-guard.js'

const T = 100000 // auto-compact threshold used throughout: tokens / 1000 is the percentage used
const FILE = '/home/u/.cache/claude-statusline/compact/s1'

// Stubs everything beneath the mod. w.used is the share of the threshold in use; undefined = no response yet.
function world(on: any, init: any = {}): any {
  const w: any = { used: 50, threshold: T, appends: [], prompts: [], runs: [], files: {}, compacted: 0, breakdowns: 0, exit: 0, env: { HOME: '/home/u' }, ...init }
  const context = (e: any) => {
    const tokens = w.used === undefined ? undefined : w.used * 1000 - 400
    const apiUsage = tokens === undefined ? null : { input_tokens: tokens, output_tokens: 400, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 }
    if (e?.breakdown) w.breakdowns++
    return { window: 1000000, tokens, ...(e?.breakdown ? { breakdown: { autoCompactThreshold: w.threshold, isAutoCompactEnabled: w.threshold !== undefined, apiUsage } } : {}) }
  }
  const rateLimits = () => (w.usage ? [{ kind: 'five_hour', percentUsed: w.usage, resetsAt: new Date(Date.now() + 36e5).toISOString() }] : [])
  on('session.start', () => ({ cwd: '/work' }))
  on('session.end', () => ({ sessionId: 's1' }))
  on('session.id', () => ({ value: 's1' }))
  on('command.register', () => ({ value: undefined }))
  on('process.run', ($: any, e: any) => { w.runs.push(e); return { value: { exitCode: w.exit, stdout: '', stderr: 'boom', isStdoutTruncated: false, isStderrTruncated: false } } })
  on('session.usage', async ($: any, e: any) => { if (e?.breakdown && w.gate) await w.gate; if (e?.breakdown && w.broken) { w.broken = false; return { deny: 'unreadable' } } return { value: { startedAt: 0, context: context(e), rateLimits: rateLimits() } } })
  on('fs.read', () => (w.config === undefined ? { deny: 'ENOENT' } : { value: w.config }))
  on('fs.write', ($: any, e: any) => { w.files[norm(e.path)] = e.text; return { value: undefined } })
  on('fs.remove', ($: any, e: any) => { delete w.files[norm(e.path)]; return { value: undefined } })
  on('session.append', ($: any, e: any, next: any) => { w.appends.push(e); return next(e) })
  on('ui.toast', ($: any, e: any) => { w.toast = e.text; return { value: undefined } })
  on('ui.status', ($: any, e: any) => { w.status = e.text; return { value: undefined } })
  on('turn.abort', () => ({ value: undefined }))
  on('prompt.submit', ($: any, e: any) => { w.prompts.push(e); return { text: e.text, context: e.context, origin: e.origin } })
  on('tool.call', () => ({ result: { stdout: 'ran', stderr: '', interrupted: false } }))
  on('session.measure', ($: any, e: any) => ({ changed: e.changed }))
  on('session.compact', ($: any, e: any) => { w.compacted++; return { messages: e.messages } })
  on('model.complete', () => ({ value: { isAnswered: false, reason: 'api-error', status: 429, error: 'rate_limit', usage: {} } }))
  mock.env(on, w.env)
  w.context = context
  w.rateLimits = rateLimits
  return w
}
// Windows hands paths over with a drive letter and backslashes.
const norm = (p: string) => p.replace(/\\/g, '/').replace(/^[A-Za-z]:(?=\/home\/)/, '')
const settle = async () => { for (let i = 0; i < 40; i++) await Promise.resolve() }
const start = async ($: any) => { await $.session.start({ surface: 'terminal', isInteractive: true, cwd: '/work' }); await settle() }
const measure = async ($: any, w: any) => { await $.session.measure({ context: w.context(), rateLimits: w.rateLimits(), changed: ['context'] }); await settle() }
const person = ($: any, text: string, command?: any) => $.prompt.submit({ text, wait: false, origin: { kind: 'composer' }, ...(command ? { command } : {}) })
const bash = ($: any, agentId?: string) => $.tool.call({ tool: 'Bash', command: 'ls', ...(agentId ? { agentId } : {}) })
const compact = ($: any, trigger: string, agentId?: string) => $.session.compact({ trigger, messages: [{ role: 'user', text: 'x', toolUses: [], toolResults: [] }], ...(agentId ? { agentId } : {}) })
const rules = (...r: any[]) => JSON.stringify({ compact_guard: { rules: r } })

test('config: absent, unreadable or all-invalid means the default pause at 7%, never off', () => {
  for (const raw of ['', '{bad', '{"compact_guard":3}', rules({ at: 0, action: 'pause' }, { at: 5, action: 'directive' }, { at: 5, action: 'script', run: [] })])
    expect(loadConfig(raw)).toEqual(DEFAULTS)
  expect(DEFAULTS).toEqual({ enabled: true, rules: [{ at: 7, action: 'pause' }] })
  expect(loadConfig(rules()).rules).toEqual([])
  expect(loadConfig('{"compact_guard":{"enabled":false}}').enabled).toBe(false)
  expect(loadConfig(rules({ at: 9, action: 'script', run: '~/x.py' })).rules).toEqual([{ at: 9, action: 'script', run: ['~/x.py'] }])
})

test('the percentage left counts output tokens and rounds as Claude Code does', () => {
  const at = (tokens: number, output: number) => reading({ tokens, window: 1e6, breakdown: { autoCompactThreshold: 67000,
    apiUsage: { input_tokens: tokens, output_tokens: output, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 } } } as any)
  expect(at(64703, 4).left).toBe(3)
  expect(at(70000, 0).left).toBe(0)
  expect(reading({ window: 1e6, breakdown: { autoCompactThreshold: 67000, apiUsage: null } } as any)).toEqual({ threshold: 67000 })
  expect(reading({ tokens: 5, window: 1e6, breakdown: { isAutoCompactEnabled: false } } as any)).toEqual({ isOff: true })
  expect(reading({ tokens: 5, window: 1e6, breakdown: {} } as any)).toEqual({})
})

test('the threshold is handed to the status line, updated, and removed at the end', async ($, on) => {
  const w = world(on, { used: undefined })
  await start($)
  expect(w.files[FILE]).toBe('100000')
  w.threshold = 367000; w.used = 10
  await measure($, w)
  expect(w.files[FILE]).toBe('367000')
  w.threshold = undefined
  await measure($, w)
  expect(w.files[FILE]).toBe('off')
  await $.session.end({ reason: 'other' })
  expect(FILE in w.files).toBe(false)
})

test('at 7% left every loop is frozen and the person is told; at 8% nothing happens', async ($, on) => {
  const w = world(on, { used: 92 })
  await start($)
  await measure($, w)
  expect((await bash($)).deny).toBeUndefined()
  w.used = 93
  await measure($, w)
  expect((await bash($)).deny).toMatch(/^COMPACT PAUSE: 7% of the context is left before auto-compact \(pause rule 7%\)\. Make no more tool calls\./)
  expect((await bash($, 'a1')).deny).toMatch(/^COMPACT PAUSE/)
  expect(w.status).toBe('⏸ Compact guard: 7% left until auto-compact reached the 7% pause rule. Say you want to continue to resume.')
  expect(JSON.stringify(w.appends)).toContain('Every agent has been told to stop and report')
})

test('a crossing between measurements is caught at the next tool call, with one breakdown per response', async ($, on) => {
  const w = world(on)
  await start($)
  await bash($); await bash($); await bash($)
  const n = w.breakdowns
  await bash($)
  expect(w.breakdowns).toBe(n)
  w.used = 95
  expect((await bash($, 'a1')).deny).toMatch(/^COMPACT PAUSE/)
})

test('a call that overlaps the reading which crosses the rule waits for it, and is refused too', async ($, on) => {
  const w = world(on)
  await start($); await bash($)
  w.used = 94
  let open: any
  w.gate = new Promise((r) => { open = r })
  const first = bash($), second = bash($, 'a1')
  await settle()
  open()
  expect((await first).deny).toMatch(/^COMPACT PAUSE/)
  expect((await second).deny).toMatch(/^COMPACT PAUSE/)
})

test('a reading that fails is taken again at the next call, not replaced by the old one', async ($, on) => {
  const w = world(on)
  await start($); await bash($)
  w.used = 94; w.broken = true
  await bash($)
  expect((await bash($)).deny).toMatch(/^COMPACT PAUSE/)
})

test('a vague prompt is held, a go-ahead resumes, and the rule stays quiet until there is room again', async ($, on) => {
  const w = world(on, { used: 94 })
  await start($); await measure($, w)
  expect((await person($, 'run the tests')).drop).toMatch(/^⏸ Compact guard: work is paused \(6% left until auto-compact, pause rule 7%\)\. This prompt was not sent/)
  await person($, 'continue')
  expect(w.prompts[0].context.join('\n')).toContain('The user resumed after a pause at 6% left until auto-compact')
  w.used = 97; await measure($, w)
  expect((await bash($)).deny).toBeUndefined()
  expect((await compact($, 'auto')).skip).toBeUndefined() // resumed: compaction may run
  w.used = 20; await measure($, w)
  w.used = 94; await measure($, w)
  expect((await bash($)).deny).toMatch(/^COMPACT PAUSE/)
})

test('/compact, /clear and /autocompact pass during the freeze, other commands do not', async ($, on) => {
  const w = world(on, { used: 94 })
  await start($); await measure($, w)
  for (const name of ['compact', 'clear', 'autocompact']) expect((await person($, '/' + name, { name, args: '' })).drop).toBeUndefined()
  expect((await person($, '/review', { name: 'review', args: '' })).drop).toContain('This command was not run.')
})

test('the freeze ends once /compact ran, or a larger window left room', async ($, on) => {
  const w = world(on, { used: 94 })
  await start($); await measure($, w)
  await compact($, 'manual')
  expect(w.compacted).toBe(1)
  expect(w.status).toBeUndefined()
  w.used = 20; await measure($, w)
  w.used = 94; await measure($, w)
  expect((await bash($)).deny).toMatch(/^COMPACT PAUSE/)
  w.threshold = 367000
  await person($, 'now do the next thing')
  expect(w.prompts.length).toBe(1)
  expect((await bash($)).deny).toBeUndefined()
})

test('an automatic compaction that outruns the rule is skipped once and freezes; the go-ahead lets it run', async ($, on) => {
  const w = world(on, { used: 80 })
  await start($); await measure($, w)
  expect((await compact($, 'auto')).skip).toContain('Compact guard')
  expect(w.compacted).toBe(0)
  expect(w.status).toContain('Compact guard: 0% left until auto-compact reached the 7% pause rule') // not the outdated 20%
  expect((await bash($)).deny).toMatch(/^COMPACT PAUSE: 0% of the context/)
  expect((await compact($, 'auto')).skip).toContain('Compact guard') // still frozen
  expect((await person($, 'what now?')).drop).toMatch(/not sent/)
  await person($, 'continue')
  expect((await compact($, 'auto')).skip).toBeUndefined()
  expect(w.compacted).toBe(1)
})

test('with no reading yet (a resumed session) an automatic compaction runs, so a go-ahead can never loop', async ($, on) => {
  const w = world(on, { used: undefined })
  await start($)
  expect((await compact($, 'auto')).skip).toBeUndefined()
  expect(w.compacted).toBe(1)
})

test('manual, precomputed and subagent compactions, and a guard without a pause rule, are never skipped', async ($, on) => {
  const w = world(on)
  await start($)
  await compact($, 'precompute'); await compact($, 'auto', 'a1'); await compact($, 'manual')
  w.config = rules({ at: 9, action: 'directive', message: 'm' })
  await person($, 'hi')
  await compact($, 'auto')
  expect(w.compacted).toBe(4)
})

test('a directive reaches the main agent once, after its next tool call, and work goes on', async ($, on) => {
  const w = world(on, { config: rules({ at: 15, action: 'directive', message: 'Write the handoff now.' }) })
  await start($)
  w.used = 86
  expect((await bash($, 'a1')).context).toBeUndefined()
  expect((await bash($)).context).toEqual(['[compact guard: 14% left until auto-compact] Write the handoff now.'])
  expect((await bash($)).context).toBeUndefined()
  w.used = 95; await measure($, w)
  expect((await bash($)).deny).toBeUndefined()
})

test('a directive crossed at the end of a turn waits for the next prompt', async ($, on) => {
  const w = world(on, { config: rules({ at: 15, action: 'directive', message: 'Write the handoff now.' }) })
  await start($)
  w.used = 86; await measure($, w)
  await person($, 'hi')
  expect(w.prompts[0].context.join('\n')).toContain('Write the handoff now.')
})

test('a script runs once with the figures on stdin; a failure is shown', async ($, on) => {
  const w = world(on, { exit: 3, config: rules({ at: 10, action: 'script', run: ['uv', 'run', '~/save.py'] }) })
  await start($)
  w.used = 91; await measure($, w); await measure($, w)
  const runs = w.runs.filter((r: any) => (r.argv || r.command || [])[0] === 'uv')
  expect(runs.length).toBe(1)
  expect(runs[0].argv).toEqual(['uv', 'run', '/home/u/save.py'])
  expect(JSON.parse(runs[0].init?.stdin ?? runs[0].stdin)).toEqual({ event: 'compact_guard', at: 10, percent_left: 9, tokens: 91000, threshold: 100000, session_id: 's1' })
  expect(w.toast).toContain('exit 3')
  expect((await bash($)).deny).toBeUndefined()
})

test('off, or with auto-compact off, nothing fires; turning it off lifts the freeze', async ($, on) => {
  const w = world(on, { used: 94 })
  await start($); await measure($, w)
  w.config = '{"compact_guard":{"enabled":false}}'
  await person($, 'hello')
  expect((await bash($)).deny).toBeUndefined()
  expect((await compact($, 'auto')).skip).toBeUndefined()
  w.config = undefined; w.threshold = undefined; w.used = 99
  await person($, 'hello')
  expect((await bash($)).deny).toBeUndefined()
})

test('the two guards are independent: switching the usage guard off leaves the compact guard on', async ($, on) => {
  const w = world(on, { used: 94, usage: 99, config: '{"usage_guard":{"enabled":false}}' })
  await start($); await measure($, w)
  expect((await bash($)).deny).toMatch(/^COMPACT PAUSE/)
  await person($, 'continue')
  expect((await bash($)).deny).toBeUndefined()
})
