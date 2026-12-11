import { expect, mock, test } from 'claude-code/testing'

const RESET = new Date(Date.now() + 2 * 3600e3).toISOString()
type World = { pct?: number; config?: string; appends: any[]; toasts: any[]; aborts: any[]; prompts: any[] }

// Stubs everything beneath the mod: usage, config file, notices, toasts, the prompt and tool bottoms.
function world(on: any, init: { pct?: number; config?: string } = {}): World {
  const w: World = { ...init, appends: [], toasts: [], aborts: [], prompts: [] }
  const rateLimits = () => (w.pct === undefined ? [] : [
    { kind: 'five_hour', percentUsed: w.pct, resetsAt: RESET },
    { kind: 'seven_day', percentUsed: 41 },
  ])
  on('session.start', () => ({ cwd: '/work' }))
  on('command.register', () => ({ value: undefined }))
  on('process.run', () => ({ value: { exitCode: 0, stdout: '', stderr: '' } }))
  on('session.usage', () => ({ value: { startedAt: 0, context: {}, rateLimits: rateLimits() } }))
  on('fs.read', () => (w.config === undefined ? { deny: 'ENOENT' } : { value: w.config }))
  on('session.append', ($: any, e: any, next: any) => { w.appends.push(e); return next(e) })
  on('ui.toast', ($: any, e: any) => { w.toasts.push(e); return { value: undefined } })
  on('ui.status', ($: any, e: any) => { (w as any).status = e.text; return { value: undefined } })
  on('turn.abort', ($: any, e: any) => { w.aborts.push(e); return { value: undefined } })
  on('prompt.submit', ($: any, e: any) => { w.prompts.push(e); return { text: e.text, context: e.context, origin: e.origin } })
  on('tool.call', () => ({ result: { stdout: 'ran', stderr: '', interrupted: false } }))
  on('session.measure', ($: any, e: any) => ({ changed: e.changed }))
  mock.env(on, { HOME: '/home/u' })
  ;(w as any).rateLimits = rateLimits
  return w
}

const settle = async () => { for (let i = 0; i < 20; i++) await Promise.resolve() }
const start = async ($: any) => { await $.session.start({ surface: 'terminal', isInteractive: true, cwd: '/work' }); await settle() }
const measure = async ($: any, w: World) =>
  $.session.measure({ context: {}, rateLimits: (w as any).rateLimits(), changed: ['rateLimits'] })
const person = ($: any, text: string) => $.prompt.submit({ text, wait: false, origin: { kind: 'composer' } })
const bash = ($: any, agentId?: string) => $.tool.call({ tool: 'Bash', command: 'ls', ...(agentId ? { agentId } : {}) })
const ctx = (w: World) => (w.prompts[w.prompts.length - 1].context || []).join('\n')

test('below the threshold tools run and a person prompt carries the usage line', async ($, on) => {
  const w = world(on, { pct: 50 })
  await start($)
  expect((await bash($)).deny).toBeUndefined()
  await person($, 'hi')
  expect(ctx(w)).toMatch(/^\[usage\] 5h 50% \(resets \d\d:\d\d, \dh\d\dm left\) · 7d 41%$/)
})

test('crossing 85% pauses every loop and tells the person', async ($, on) => {
  const w = world(on, { pct: 50 })
  await start($)
  w.pct = 86
  await measure($, w)
  expect(JSON.stringify(w.appends)).toContain('reached the 85% pause rule')
  expect((w as any).status).toMatch(/Reply to resume\.$/)
  const main = await bash($)
  const sub = await bash($, 'a1')
  expect(main.deny).toMatch(/^USAGE PAUSE/)
  expect(sub.deny).toMatch(/^USAGE PAUSE/)
})

test('a threshold crossed between measurements is caught at the next tool call', async ($, on) => {
  const w = world(on, { pct: 50 })
  await start($)
  w.pct = 90
  expect((await bash($, 'a1')).deny).toMatch(/^USAGE PAUSE/)
})

test('a non-person prompt does not resume; tools stay denied', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  await $.prompt.submit({ text: '<task-notification>done</task-notification>', wait: false, origin: { kind: 'task-notification' } })
  expect(ctx(w)).toContain('Work is paused')
  expect((await bash($)).deny).toMatch(/^USAGE PAUSE/)
})

test('the person reply resumes and is not re-paused by the same rule', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  await person($, 'carry on, finish the tests only')
  expect(ctx(w)).toContain('The user resumed')
  expect((w as any).status).toBeUndefined()
  w.pct = 90
  await measure($, w)
  expect((await bash($)).deny).toBeUndefined()
})

test('a higher pause rule still fires after a resume', async ($, on) => {
  const w = world(on, { pct: 86, config: '{"usage_guard":{"rules":[{"at":85,"action":"pause"},{"at":95,"action":"pause"}]}}' })
  await start($)
  await measure($, w)
  await person($, 'go on')
  w.pct = 96
  expect((await bash($)).deny).toMatch(/pause rule 95%/)
})

test('turning the guard off while paused lifts the pause', async ($, on) => {
  const w = world(on, { pct: 86 })
  await start($)
  await measure($, w)
  w.config = '{"usage_guard":{"enabled":false}}'
  await person($, 'ok')
  expect((await bash($)).deny).toBeUndefined()
})

test('without usage data nothing is injected and nothing pauses', async ($, on) => {
  const w = world(on)
  await start($)
  await measure($, w)
  expect((await bash($)).deny).toBeUndefined()
  await person($, 'hi')
  expect(ctx(w)).toBe('')
  expect(w.appends.length).toBe(0)
})

test('a note rule adds its message once crossed', async ($, on) => {
  const w = world(on, { pct: 72, config: '{"usage_guard":{"rules":[{"at":70,"action":"note","message":"Prefer cheap steps."}]}}' })
  await start($)
  await person($, 'hi')
  expect(ctx(w)).toContain('[usage guard 70%] Prefer cheap steps.')
})
