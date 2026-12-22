import { expect, mock, test } from 'claude-code/testing'
// @ts-ignore: plain JS module of this plugin
import { helpPage, TOPICS, RESERVE_ROWS, DEFAULT_ROWS } from '../hooks/help.js'

const topics = Object.keys(TOPICS)
const sizes = [[80, 24], [40, 24], [206, 44], [120, 15], [60, 12], [80, 13], [80, 12], [26, 14]]

test('every page of every topic fits the terminal: no line wider, no page taller', () => {
  const bad: string[] = []
  for (const [cols, rows] of sizes) for (const t of topics) {
    const first = helpPage(t === 'index' ? '' : t, cols, rows)
    const pages = Number((first.split('\n')[0].match(/\(\d+\/(\d+)\)/) || [0, 1])[1])
    for (let n = 1; n <= pages; n++) {
      const lines = helpPage(t === 'index' ? `${n}` : `${t} ${n}`, cols, rows).split('\n')
      if (lines.length > Math.max(1, rows - RESERVE_ROWS)) bad.push(`${t} ${n} at ${cols}x${rows}: ${lines.length} lines`)
      lines[0] = 'claude-statusline: ' + lines[0] // the label Claude Code puts before a plugin's answer
      for (const l of lines) if ([...l].length > Math.max(20, cols - 6)) bad.push(`${t} ${n} at ${cols}x${rows}: ${l}`)
    }
  }
  expect(bad).toEqual([]) // one assertion: thousands of them outlast the 5 s limit on a busy machine
})

test('paging covers every line of a topic exactly once, in order', () => {
  const body = (t: string, n: number) => helpPage(`${t} ${n}`, 80, 20).split('\n').slice(1).filter((l: string) => !l.startsWith('-- more'))
  const pages = Number(helpPage('guard', 80, 20).split('\n')[0].match(/\(1\/(\d+)\)/)![1])
  expect(pages > 1).toBe(true)
  const all = Array.from({ length: pages }, (_, i) => body('guard', i + 1)).flat()
  expect(all.join('\n')).toBe(helpPage('guard', 80, 200).split('\n').slice(1).join('\n'))
  expect(helpPage('guard', 80, 20)).toContain('-- more: /statusline-help guard 2 --')
})

test('a wrapped "term   text" line hangs its continuation under the text', () => {
  const lines = helpPage('config', 50, 200).split('\n')
  const i = lines.findIndex((l: string) => l.startsWith('  fit.ladder         '))
  expect(i > 0).toBe(true)
  expect(lines[i + 1].startsWith(' '.repeat(21)) && lines[i + 1][21] !== ' ').toBe(true)
})

test('a terminal too short for a header, a footer and one line gets one line saying how many rows it needs', () => {
  expect(helpPage('guard', 80, 11)).toBe('Too short to show help: needs 12 rows.')
  expect(helpPage('', 80, 5)).toBe('Too short to show help: needs 12 rows.')
  expect(helpPage('guard', 80, 12).split('\n').length).toBe(3) // header, one line, footer
})

test('index lists every topic; a bad topic names the valid ones; page numbers clamp', () => {
  const idx = helpPage('', 80, DEFAULT_ROWS)
  for (const t of topics.filter((t) => t !== 'index')) expect(idx).toContain(`  ${t} `)
  expect(idx.split('\n')[0]).toBe('statusline-help') // the index fits a 24-row, 80-column terminal on one page
  expect(idx.split('\n').length <= DEFAULT_ROWS - RESERVE_ROWS).toBe(true)
  expect(idx).toContain('  install   install, update, uninstall') // a line that fits keeps its column alignment
  expect(helpPage('nope', 80, 24)).toBe('No help topic "nope". Topics: install, config, resets, guard, compact, fable.')
  const last = Number(helpPage('guard', 80, 20).split('\n')[0].match(/\(1\/(\d+)\)/)![1])
  expect(helpPage('guard 99', 80, 20)).toBe(helpPage(`guard ${last}`, 80, 20))
  expect(helpPage('GUARD', 80, 200)).toBe(helpPage('guard', 80, 200))
})

test('/statusline-help registers, measures the terminal, and answers for the person alone', async ($, on) => {
  const regs: any[] = []
  const runs: string[][] = []
  on('session.start', () => ({ cwd: '/work' }))
  on('command.register', ($: any, e: any) => (regs.push(e), { value: undefined }))
  on('process.run', ($: any, e: any) => {
    runs.push([...e.argv])
    return { value: e.argv[0] === 'bash' && e.argv[1] === '-c' ? { exitCode: 0, stdout: '20 80\n', stderr: '' } : { exitCode: 0, stdout: '', stderr: '' } }
  })
  on('session.usage', () => ({ value: { startedAt: 0, context: {}, rateLimits: [] } }))
  mock.env(on, { HOME: '/home/u' })
  await $.session.start({ surface: 'terminal', isInteractive: true, cwd: '/work' })
  expect(regs.find((r) => r.name === 'statusline-help')).toMatchObject({ argumentHint: '[topic] [page]', immediate: true })
  const r = await $.command.run({ command: 'statusline-help', args: 'guard' })
  expect(r.text).toBe(helpPage('guard', 80, 20))
  expect(runs.some((a) => a[0] === 'bash' && a[1] === '-c')).toBe(true)
})

test('/statusline-help falls back to 24 rows when the height cannot be read', async ($, on) => {
  on('session.start', () => ({ cwd: '/work' }))
  on('command.register', () => ({ value: undefined }))
  on('process.run', () => ({ value: { exitCode: 1, stdout: '', stderr: '' } }))
  mock.env(on, { OS: 'Windows_NT', USERPROFILE: 'C:/Users/u' })
  await $.session.start({ surface: 'terminal', isInteractive: true, cwd: '/work' })
  const r = await $.command.run({ command: 'statusline-help', args: 'config' })
  expect(r.text).toBe(helpPage('config', 80, DEFAULT_ROWS))
})
