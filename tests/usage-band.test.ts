import { expect, mock, test } from 'claude-code/testing'

// The band above the prompt: a plain-click button per usage window that toggles the status line's reset times.
type Result = { exitCode: number; stdout: string; stderr: string }

const BAND = {
  plugin: 'claude-statusline',
  surface: 'terminal',
  component: 'AbovePrompt',
  props: { hasSurvey: false, isCollapsed: false, isWorking: false, maxRows: 10, bodyColumns: 80, scroll: { offset: 0, bodyRows: 10 } },
} as const

function stubs(on: any, opts: { limits?: any[]; os?: string } = {}) {
  const runs: string[][] = []
  on('session.usage', () => ({ value: { startedAt: 0, context: {}, rateLimits: opts.limits ?? [] } }))
  on('process.run', ($: any, e: any) => {
    runs.push([...e.argv])
    return { value: { exitCode: 0, stdout: 'Reset times off.\n', stderr: '' } as Result }
  })
  on('ui.toast', () => ({ value: undefined }))
  mock.env(on, opts.os ? { OS: opts.os } : {})
  return runs
}

const LIMITS = [
  { kind: 'five_hour', percentUsed: 17.4, resetsAt: '2999-01-01T00:00:00Z' },
  { kind: 'seven_day', percentUsed: 77, resetsAt: '2999-01-07T00:00:00Z' },
]

test('one button per window, labelled like the status line slot', async ($, on) => {
  stubs(on, { limits: LIMITS })
  const ui = await $.ui.mount(BAND)
  expect((await ui.find({ key: 'bsl-5h' }))?.text).toBe('5h 17%')
  expect((await ui.find({ key: 'bsl-7d' }))?.text).toBe('7d 77%')
  expect(await ui.findAll({ type: 'Button' })).toHaveLength(2)
  await ui.unmount()
})

test('a press toggles the reset times through the twin script', async ($, on) => {
  const runs = stubs(on, { limits: LIMITS })
  const ui = await $.ui.mount(BAND)
  await ui.press({ key: 'bsl-5h' })
  expect(runs.length).toBe(1)
  expect(runs[0][0]).toBe('bash')
  expect(runs[0][1]).toMatch(/\/scripts\/resets-toggle\.sh$/)
  expect(runs[0].slice(2)).toEqual(['--set', 'toggle', '--slot', '5h'])
  await ui.press({ key: 'bsl-7d' })
  expect(runs.length).toBe(2)
  expect(runs[1].slice(2)).toEqual(['--set', 'toggle', '--slot', '7d'])
  await ui.unmount()
})

test('on Windows the press runs the pwsh twin', async ($, on) => {
  const runs = stubs(on, { limits: LIMITS, os: 'Windows_NT' })
  const ui = await $.ui.mount(BAND)
  await ui.press({ key: 'bsl-7d' })
  expect(runs[0].slice(0, 4)).toEqual(['pwsh', '-NoProfile', '-NonInteractive', '-File'])
  expect(runs[0][4]).toMatch(/\/scripts\/resets-toggle\.ps1$/)
  expect(runs[0].slice(5)).toEqual(['--set', 'toggle', '--slot', '7d'])
  await ui.unmount()
})

test('a window missing from the usage gets no button', async ($, on) => {
  stubs(on, { limits: [LIMITS[1]] })
  const ui = await $.ui.mount(BAND)
  expect(await ui.find({ key: 'bsl-5h' })).toBeUndefined()
  expect((await ui.find({ key: 'bsl-7d' }))?.text).toBe('7d 77%')
  await ui.unmount()
})

test('no usage yet: no band row', async ($, on) => {
  stubs(on, { limits: [] })
  const ui = await $.ui.mount(BAND)
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  await ui.unmount()
})

test('a survey holds the band: no row', async ($, on) => {
  stubs(on, { limits: LIMITS })
  const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, hasSurvey: true } })
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  await ui.unmount()
})
