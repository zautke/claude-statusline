// claude-statusline mod: the usage band above the prompt (plain-click 5h/7d buttons that toggle the reset times); the
// immediate /statusline-resets command. It answers itself (no model turn) by
// running the resets-toggle twin script for this platform; the immediate /statusline-help manual (help.js), paged
// to the terminal's height; and the usage guard (5h usage in context, pause rules).
// Needs Claude Code 2.1.345 or later (plugin.json engines): the guard hooks events older builds do not know.
// Command names must equal RESETS_COMMAND_NAME / HELP_COMMAND_NAME in config/identity.env (tests/test-package.sh).

import { helpPage, DEFAULT_ROWS } from './help.js'
import { DEFAULTS, loadConfig, fiveHour, resume, duePause, dueNotes, resetText, usageLine, wantsResume,
  INTENT_SCHEMA, INTENT_SYSTEM, intentPrompt, readIntent } from './usage-guard.js'

const USAGE = 'Usage: /statusline-resets [toggle|on|off|clock|countdown|status]'
const FLAGS = new Map([
  ['', ['--set', 'toggle']],
  ['toggle', ['--set', 'toggle']],
  ['on', ['--set', 'on']],
  ['off', ['--set', 'off']],
  ['clock', ['--format', 'clock']],
  ['countdown', ['--format', 'countdown']],
  ['status', ['--get']],
])

const BAND_SLOTS = [['five_hour', '5h'], ['seven_day', '7d']]

async function runToggle($, flags) {
  const argv = (await $.env.get('OS')) === 'Windows_NT'
    ? ['pwsh', '-NoProfile', '-NonInteractive', '-File', $.plugin.root + '/scripts/resets-toggle.ps1', ...flags]
    : ['bash', $.plugin.root + '/scripts/resets-toggle.sh', ...flags]
  return $.process.run(argv)
}

// The terminal's height, read from the tty of the nearest ancestor that has one (Claude Code's own), as the
// renderer reads the live width; the command's presentation carries the width but not the height.
const TTY_ROWS = 'p=$PPID; for i in 1 2 3 4 5; do t=$(ps -o tty= -p "$p" 2>/dev/null | tr -d " "); ' +
  '[ -n "$t" ] && [ -r "/dev/$t" ] && stty size <"/dev/$t" 2>/dev/null && exit 0; ' +
  'p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d " "); [ -n "$p" ] || break; done; exit 1'

async function terminalRows($) {
  try {
    const r = (await $.env.get('OS')) === 'Windows_NT'
      ? await $.process.run(['pwsh', '-NoProfile', '-NonInteractive', '-Command', '$Host.UI.RawUI.WindowSize.Height'])
      : await $.process.run(['bash', '-c', TTY_ROWS])
    const rows = Number(r.stdout.trim().split(/\s+/)[0])
    return r.exitCode === 0 && rows > 0 ? rows : DEFAULT_ROWS
  } catch { return DEFAULT_ROWS }
}

// ---- usage guard: 5h usage into context, and a hard pause at a configured threshold ----
// ponytail: state lives in module variables, so a mod reload forgets a pause in progress; move to $.state if that bites.
let guard = DEFAULTS
let paused // { rule, win } while a pause stands unanswered
let resumed // { at, until }: what the user's last reply to a pause allowed (usage-guard.js resume)
let mainTurn // the main loop's running turn, for the abort fallback
let mainSteps = 0 // main-loop model requests since its first denied call
let mainDenied = false // the main loop has had a call denied in this pause
const PERSON = ['composer', 'bridge', 'sdk'] // prompt origins that are the person's own (PromptOrigin)
const DENY = (p) => `USAGE PAUSE: 5h usage is ${p.win.percentUsed}% (pause rule ${p.rule.at}%). Make no more tool calls. ` +
  'Write a short progress report (what is done, what is left, how to resume), then stop. The user decides when to continue.'

const wordList = (w) => w.map((x) => `"${x}"`).join(w.length > 2 ? ', ' : ' or ').replace(/, ([^,]*)$/, ', or $1')

// The reason shown for a prompt held back during a pause: what holds it, what the check made of it, and the way past.
const HELD = (p, v, command) => `⏸ Usage guard: work is paused (5h ${p.win.percentUsed}%, pause rule ${p.rule.at}%, ` +
  `${resetText(p.win.resetsAt, Date.now())}). ${command ? 'This command was not run.' : 'This prompt was not sent'}` +
  (command ? '' : v.fallback
    ? `: the intent check got no answer from ${guard.resumeModel}, so only a prompt that starts with ${wordList(guard.resumeWords)} ` +
      `continues, e.g. "${guard.resumeWords[0]}: finish the PR".`
    : `: it does not read as a clear go-ahead (${v.intent}, confidence ${v.confidence.toFixed(2)}${v.reason ? `: ${v.reason}` : ''}).`) +
  (command || !v.fallback ? ' To continue, say plainly that you want to go on despite the pause, e.g. "I\'ve seen the pause, continue with the PR".' : '')

// Whether a prompt typed during pause `p` means "go on". A small model judges it (INTENT_SYSTEM) and must say
// "continue" with at least the configured confidence; doubt keeps the pause. With no usable verdict (an API error,
// a timeout, a rate limit, an unreadable reply) the resume words decide, so a failing model never locks the person out.
async function judgeResume($, text, p) {
  let r
  try {
    r = await $.model.complete({ model: guard.resumeModel, system: INTENT_SYSTEM, prompt: intentPrompt(text, p, Date.now()),
      schema: INTENT_SCHEMA, effort: 'low', maxTokens: 300, timeoutMs: 10000 })
  } catch {}
  const v = readIntent(r)
  if (!v) return { resume: wantsResume(text, guard.resumeWords), fallback: true }
  return { resume: v.intent === 'continue' && v.confidence >= guard.resumeConfidence, ...v }
}

async function readGuard($) {
  // Windows resolves the profile from USERPROFILE, as Claude Code and the PowerShell renderer do; Git Bash's HOME differs.
  const home = (await $.env.get('OS')) === 'Windows_NT'
    ? (await $.env.get('USERPROFILE')) || (await $.env.get('HOME'))
    : (await $.env.get('HOME')) || (await $.env.get('USERPROFILE'))
  const dir = (await $.env.get('CLAUDE_CONFIG_DIR')) || `${home}/.claude`
  try { guard = loadConfig(await $.fs.read(`${dir}/statusline.json`)) } catch { guard = DEFAULTS }
}

function endPause($) {
  paused = undefined
  $.ui.status(undefined)
}

// Starts a pause when a pause rule is due. `paused` is set before the first await, so two callers cannot both start one.
async function checkPause($, rateLimits) {
  if (!guard.enabled || paused) return
  const win = fiveHour(rateLimits)
  const rule = duePause(win, guard.rules, resumed, Date.now())
  if (!rule) return
  paused = { rule, win }
  mainSteps = 0
  mainDenied = false
  const head = `⏸ Usage guard: 5h usage ${win.percentUsed}% reached the ${rule.at}% pause rule`
  $.ui.status(`${head}. Say you want to continue to resume.`) // pinned until then (a toast lasts 60 s at most)
  $.ui.toast(`${head}.`)
  await $.session.append({ message: { type: 'system', content: [{ type: 'text', text:
    `${head} (${resetText(win.resetsAt, Date.now())}). Every agent has been told to stop and report. ` +
    'To continue, say plainly that you want to go on despite the pause, and how, e.g. "I\'ve seen the pause, continue with the PR". ' +
    'Any other prompt (a question, a new task, anything unclear) is held back and not sent.' }] } }).catch(() => {})
}

export function register(on) {
  on('session.start', async ($, e, next) => {
    await readGuard($)
    runToggle($, ['--sync']).catch(() => {})
    try {
      await $.command.register({
        name: 'statusline-resets',
        description: 'Toggle the 5h/7d reset times on the status line',
        argumentHint: '[toggle|on|off|clock|countdown|status]',
        immediate: true,
      })
    } catch {}
    try {
      await $.command.register({
        name: 'statusline-help',
        description: 'Manual for claude-statusline: status line, reset times, usage guard, drift control',
        argumentHint: '[topic] [page]',
        immediate: true,
      })
    } catch {}
    return next(e)
  })

  on('command.run', { command: 'statusline-resets' }, async ($, e) => {
    const flags = FLAGS.get((e.args || '').trim().toLowerCase())
    if (!flags) return { text: USAGE }
    try {
      const r = await runToggle($, flags)
      if (r.exitCode === 0) return { text: r.stdout.trim() }
      return { text: r.stderr.trim() || `claude-statusline: toggle failed (exit ${r.exitCode})` }
    } catch (err) {
      return { text: 'claude-statusline: toggle failed: ' + (err && err.message ? err.message : String(err)) }
    }
  })

  on('command.run', { command: 'statusline-help' }, async ($, e) =>
    ({ text: helpPage(e.args, e.presentation?.columns, await terminalRows($)), isTextDisplayOnly: true }))

  // The band above the prompt: one button per usage window, labelled as its status line slot ("5h 17%"), that toggles
  // the reset times as /statusline-resets does. A status-line link opens only on Ctrl/Cmd+click; a band Button takes
  // a plain click in the fullscreen terminal (Enter once focused, elsewhere).
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey) return next(e)
    const { rateLimits } = await $.session.usage()
    const shown = BAND_SLOTS.map(([kind, label]) => [label, (rateLimits || []).find((w) => w.kind === kind)]).filter(([, w]) => w)
    if (!shown.length) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const press = () => runToggle($, ['--set', 'toggle'])
      .then((r) => $.ui.toast(r.exitCode === 0 ? r.stdout.trim() : r.stderr.trim() || `claude-statusline: toggle failed (exit ${r.exitCode})`))
      .catch((err) => $.ui.toast('claude-statusline: toggle failed: ' + (err && err.message ? err.message : String(err))))
    return h(Box, null, ...shown.flatMap(([label, w], i) => [
      ...(i ? [h(Text, null, ' ')] : []),
      h(Button, { key: 'bsl-' + label, onPress: press }, `${label} ${Math.round(w.percentUsed)}%`),
    ]))
  })

  on('session.measure', async ($, e, next) => {
    const r = await next(e)
    try { await $.ui.invalidate('ui.render') } catch {}
    await checkPause($, e.rateLimits)
    return r
  })

  on('turn.start', ($, e, next) => {
    if (e.agentId === undefined) { mainTurn = e.turnId; mainSteps = 0; mainDenied = false }
    return next(e)
  })

  // Fallback for a main loop that keeps calling tools after the deny: counted from its first denied call (a request
  // made before it knew of the pause does not count), it gets two requests to report and stop by itself.
  // turn.step streams, so its hook is an async generator that forwards the stream.
  on('turn.step', async function* ($, e, next) {
    if (paused && mainDenied && e.agentId === undefined && ++mainSteps > 2 && mainTurn) $.turn.abort({ turnId: mainTurn }).catch(() => {})
    return yield* next(e)
  })

  // Every tool call in every loop (main, subagents, background and workflow agents). `tool.call`, not
  // `classic.PreToolUse`: only its input says which loop is calling (e.agentId), and a deny here comes first.
  // The usage read is free ($.session.usage() without a breakdown) and catches a threshold crossed during a
  // long subagent run, whether or not session.measure fires for it.
  on('tool.call', async ($, e, next) => {
    if (!paused) try { await checkPause($, (await $.session.usage()).rateLimits) } catch {}
    if (!paused) return next(e)
    if (e.agentId === undefined) mainDenied = true
    return { deny: DENY(paused) }
  }).catch(($, e, next) => (paused && !next.called ? { deny: DENY(paused) } : next(e))) // a failed guard still holds a pause

  on('prompt.submit', async ($, e, next) => {
    // While paused, only the person's own typed prompt that clearly means "go on" resumes (judgeResume: a small model's
    // verdict at the configured confidence, or the resume words when it cannot answer). Every other typed prompt,
    // slash commands included, is held back with the reason. Anyone else's prompt (a finished agent's notification,
    // a schedule, a plugin) still enters, so no report is lost, but only learns that work is held: tools stay denied.
    const typed = PERSON.includes(e.origin?.kind)
    if (typed) await readGuard($)
    if (!guard.enabled) {
      if (paused) endPause($) // turned off in the config while paused: never leave tools denied
      return next(e)
    }
    if (paused && typed) {
      const p = paused
      if (e.command) return { drop: HELD(p, {}, true) }
      const v = await judgeResume($, e.text, p)
      if (!v.resume) return { drop: HELD(p, v, false) }
    }
    const person = typed && !e.command
    const context = [...(e.context || [])]
    if (!person) {
      if (!paused) return next(e)
      context.push(`[usage guard] Work is paused at ${paused.win.percentUsed}% of the 5h limit until the user replies. Do not call tools or start agents; note this briefly and stop.`)
      return next({ ...e, context })
    }
    if (paused) {
      resumed = resume(paused.rule, paused.win, Date.now())
      context.push(`[usage guard] The user resumed after a usage pause at ${paused.win.percentUsed}% (rule ${paused.rule.at}%). Follow their instruction on how to proceed.`)
      endPause($)
    }
    const { rateLimits } = await $.session.usage()
    if (guard.inject && rateLimits.length) context.push(`[usage] ${usageLine(rateLimits, Date.now())}`)
    for (const n of dueNotes(fiveHour(rateLimits), guard.rules)) if (n.message) context.push(`[usage guard ${n.at}%] ${n.message}`)
    return next({ ...e, context })
  }).catch(($, e, next) => (paused && PERSON.includes(e.origin?.kind) && !next.called
    ? { drop: HELD(paused, { fallback: true }, !!e.command) } : next(e))) // a failed guard still holds a pause
}
