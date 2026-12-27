// claude-statusline mod: the usage band above the prompt (plain-click 5h/7d buttons that toggle the reset times); the
// immediate /statusline-resets command. It answers itself (no model turn) by
// running the resets-toggle twin script for this platform; the immediate /statusline-help manual (help.js), paged
// to the terminal's height; the usage guard (usage in context, pause rules on the 5h and 7d windows); and the compact guard (rules on the
// context left before auto-compact), which shares the usage guard's freeze.
// Needs Claude Code 2.1.345 or later (plugin.json engines): the guard hooks events older builds do not know.
// Command names must equal RESETS_COMMAND_NAME / HELP_COMMAND_NAME in config/identity.env (tests/test-package.sh).

import { helpPage, DEFAULT_ROWS } from './help.js'
import { DEFAULTS, loadConfig, parseShared, mergeUsage, usageOf, isDead, resume, duePause, dueNotes, resetText, usageLine, wantsResume,
  INTENT_SCHEMA, INTENT_SYSTEM, intentPrompt, readIntent } from './usage-guard.js'
import { loadConfig as loadCompact, DEFAULTS as COMPACT_DEFAULTS, PASSING_COMMANDS, reading, ledger } from './compact-guard.js'

const USAGE = 'Usage: /statusline-resets [5h|7d] [toggle|on|off], or [clock|countdown|status]'
const FLAGS = new Map([
  ['', ['--set', 'toggle']],
  ['toggle', ['--set', 'toggle']],
  ['on', ['--set', 'on']],
  ['off', ['--set', 'off']],
  ['clock', ['--format', 'clock']],
  ['countdown', ['--format', 'countdown']],
  ['status', ['--get']],
])

// "[5h|7d] [action]" as toggle-script flags; undefined when it is not one. Only on, off and toggle take a slot.
function resetsFlags(args) {
  const words = (args || '').trim().toLowerCase().split(/\s+/).filter(Boolean)
  const slot = ['5h', '7d'].includes(words[0]) ? words.shift() : ''
  const flags = FLAGS.get(words.join(' '))
  if (!slot || !flags) return flags
  return flags[0] === '--set' ? [...flags, '--slot', slot] : undefined
}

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

// ---- the guards: usage into context, and a hard pause at a configured threshold of usage or of context left ----
// A usage pause holds model requests (turn.step), the only thing that spends: every agent stops where it stands, with
// nothing lost and nothing sent, and goes on from there. A compact pause is about the main context: it refuses tools.
// ponytail: state lives in module variables, so a mod reload forgets a pause in progress; move to $.state if that bites.
let guard = DEFAULTS
let compact = COMPACT_DEFAULTS
let home = '' // the person's home directory, and the cache the status line reads
let cacheDir = ''
// While a pause stands unanswered: { rule, win } from the usage guard, or { compact: true, rule, left } from the
// compact guard, whose `level` is what must be exceeded for the pause to be moot.
let paused
let resumed = {} // by window name, { at, until }: what the user's replies to usage pauses allowed (usage-guard.js resume)
let sharedFile = '' // the reading every session of this config directory shares (usage-guard.js mergeUsage)
let hasPerson = true // someone can answer a pause; without one (claude -p) it lasts until the window resets
let mainTurn // the main loop's running turn, for the abort fallback
let mainSteps = 0 // main-loop model requests since its first denied call
let mainDenied = false // the main loop has had a call denied in this pause
const PERSON = ['composer', 'bridge', 'sdk'] // prompt origins that are the person's own (PromptOrigin)
const DENY = (p) => `COMPACT PAUSE: ${p.left}% of the context is left before auto-compact (pause rule ${p.rule.at}%). Make no more tool calls. ` +
  'Write a short progress report (what is done, what is left, how to resume), then stop. The user decides when to continue.'

const wordList = (w) => w.map((x) => `"${x}"`).join(w.length > 2 ? ', ' : ' or ').replace(/, ([^,]*)$/, ', or $1')

// The reason shown for a prompt held back during a pause: what holds it, what the check made of it, and the way past.
const HELD = (p, v, command) => (p.compact
  ? `⏸ Compact guard: work is paused (${p.left}% left until auto-compact, pause rule ${p.rule.at}%). `
  : `⏸ Usage guard: work is paused (${usageOf(p.win)}, pause rule ${p.rule.at}%, ${resetText(p.win.resetsAt, Date.now())}). `) +
  `${command ? 'This command was not run.' : 'This prompt was not sent'}` +
  (command ? '' : v.fallback
    ? `: the intent check got no answer from ${guard.resumeModel}, so only a prompt that starts with ${wordList(guard.resumeWords)} ` +
      `continues, e.g. "${guard.resumeWords[0]}: finish the PR".`
    : `: it does not read as a clear go-ahead${v.reason ? ` (${v.reason})` : ''}.`) +
  (command || !v.fallback ? ' To continue, say plainly that you want to go on despite the pause, e.g. "I\'ve seen the pause, continue with the PR".' : '')

// Whether a prompt typed during pause `p` asks for work to go on. A small model judges it (INTENT_SYSTEM). With no usable
// verdict (an API error, a timeout, a rate limit, an unreadable reply) the resume words decide, so a failing model never
// locks the person out.
async function judgeResume($, text, p) {
  let r
  try {
    r = await $.model.complete({ model: guard.resumeModel, system: INTENT_SYSTEM, prompt: intentPrompt(text, p, Date.now()),
      schema: INTENT_SCHEMA, effort: 'low', maxTokens: 300, timeoutMs: 10000 })
  } catch {}
  const v = readIntent(r)
  if (!v) return { resume: wantsResume(text, guard.resumeWords), fallback: true }
  return { resume: v.intent === 'continue', ...v }
}

async function readGuard($) {
  // Windows resolves the profile from USERPROFILE, as Claude Code and the PowerShell renderer do; Git Bash's HOME differs.
  home = (await $.env.get('OS')) === 'Windows_NT'
    ? (await $.env.get('USERPROFILE')) || (await $.env.get('HOME'))
    : (await $.env.get('HOME')) || (await $.env.get('USERPROFILE'))
  sharedFile = `${(await $.env.get('CLAUDE_CONFIG_DIR')) || `${home}/.claude`}/claude-statusline/usage.json`
  cacheDir = `${(await $.env.get('XDG_CACHE_HOME')) || `${home}/.cache`}/claude-statusline/compact`
  const dir = (await $.env.get('CLAUDE_CONFIG_DIR')) || `${home}/.claude`
  let raw = ''
  try { raw = await $.fs.read(`${dir}/statusline.json`) } catch {}
  guard = loadConfig(raw)
  compact = loadCompact(raw)
}

function endPause($) {
  paused = undefined
  $.ui.status(undefined)
}

// Starts pause `p`. It is set before the first await, so two callers cannot both start one.
async function startPause($, p) {
  paused = p
  mainSteps = 0
  mainDenied = false
  const head = p.compact ? `⏸ Compact guard: ${p.left}% left until auto-compact reached the ${p.rule.at}% pause rule`
    : `⏸ Usage guard: ${usageOf(p.win).replace(' ', ' usage ')} reached the ${p.rule.at}% pause rule`
  $.ui.status(`${head}. Say you want to continue to resume.`) // pinned until then (a toast lasts 60 s at most)
  $.ui.toast(`${head}.`)
  await $.session.append({ message: { type: 'system', content: [{ type: 'text', text:
    `${head}${p.compact ? '' : ` (${resetText(p.win.resetsAt, Date.now())})`}. ${p.compact ? 'Every agent has been told to stop and report. ' : 'Every agent is frozen where it stands: no request is sent, nothing is lost, and each goes on from there when you continue. '}` +
    (p.compact ? 'You can run /compact, /clear or /autocompact now. ' : '') +
    'To continue, say plainly that you want to go on despite the pause, and how, e.g. "I\'ve seen the pause, continue with the PR". ' +
    'Any other prompt (a question, a new task, anything unclear) is held back and not sent.' }] } }).catch(() => {})
}

// ---- compact guard ----
let room = {} // the last reading (compact-guard.js): { threshold, tokens, left }
let roomTokens = null // the free token figure that reading was made at; null before the first
let handed // what was last written for the status line, and where
const fired = ledger()
let directives = [] // texts waiting to reach the main agent
const pauseRules = () => compact.rules.filter((r) => r.action === 'pause')

// Hands Claude Code's own threshold to the status line, which is not told it: one small file per session, empty while
// auto-compact is off. ponytail: a killed session leaves its few bytes behind; sweep the folder if that ever adds up.
async function handOver($) {
  const file = `${cacheDir}/${await $.session.id()}`
  const text = room.isOff ? 'off' : String(room.threshold ?? '')
  const next = `${file}\n${text}`
  if (!cacheDir || handed === next) return
  handed = next
  await $.fs.write(file, text)
}

function runScript($, rule, sessionId) {
  const say = (why) => $.ui.toast(`Compact guard: ${rule.run[0]} failed: ${why}`)
  const stdin = JSON.stringify({ event: 'compact_guard', at: rule.at, percent_left: room.left, tokens: room.tokens,
    threshold: room.threshold, session_id: sessionId })
  $.process.run(rule.run.map((a) => a.replace(/^~(?=[\\/])/, home)), { stdin, timeoutMs: 600000 })
    .then((r) => { if (r.exitCode !== 0) say(`exit ${r.exitCode}${r.stderr.trim() ? `: ${r.stderr.trim().slice(0, 200)}` : ''}`) })
    .catch((err) => say(err && err.message ? err.message : String(err)))
}

// Reads the context, hands the threshold over, lifts a compact pause that has become moot and fires the rules that are
// due. The breakdown is an estimate made on this machine (no request), taken once per response, or when `fresh`. One at a
// time: a call that overlaps another waits for its reading, so none slips past a rule that is just being crossed.
let checking = Promise.resolve()
const checkContext = ($, free, fresh) => (checking = checking.catch(() => {}).then(() => readContext($, free, fresh)))

async function readContext($, free, fresh) {
  if (fresh || free.context.tokens !== roomTokens) {
    room = reading((await $.session.usage({ breakdown: 'summary' })).context)
    roomTokens = free.context.tokens // only now: a reading that failed is taken again at the next call
    await handOver($).catch(() => {})
  }
  const { left } = room
  fired.rearm(left)
  if (paused?.compact && (!compact.enabled || left === undefined || left > paused.level)) endPause($)
  if (!compact.enabled || left === undefined) return
  for (const rule of fired.due(left, compact.rules)) {
    if (rule.action === 'pause') continue
    fired.mark(rule)
    if (rule.action === 'directive') directives.push(`[compact guard: ${left}% left until auto-compact] ${rule.message}`)
    else runScript($, rule, await $.session.id())
  }
  const due = fired.due(left, pauseRules())
  if (due.length && !paused) await startCompactPause($, due)
}

// Freezes for `rules` (pause rules now due, or outrun by a compaction), naming the lowest. `left` is what to report: a
// compaction that is due means 0, whatever the last reading said; that reading still sets the level to be exceeded.
async function startCompactPause($, rules, left = room.left) {
  const rule = rules.reduce((a, b) => (b.at < a.at ? b : a))
  for (const r of rules) fired.mark(r, room.left)
  await startPause($, { compact: true, rule, left, level: Math.max(rule.at, room.left) })
}

const takeDirectives = () => { const d = directives; directives = []; return d }

// The usage windows as the best-informed session here knows them. `fresh`: a response of ours just ended, so our own
// figures are news, and are shared. A write lands only on the version that was read; when another session was faster, its
// reading is merged first, so no higher figure is lost. A reader can meet the file half written, and looks again.
async function readUsage($, fresh) {
  const own = (await $.session.usage()).rateLimits
  let windows = own
  for (let i = 0; sharedFile && i < 5; i++) {
    let version = 0
    let shared = {}
    try {
      version = (await $.fs.stat(sharedFile)).version ?? 0
      shared = parseShared(await $.fs.read(sharedFile))
    } catch {}
    if (version && i < 2 && !Object.keys(shared).length) continue
    const merged = mergeUsage(own, shared, Date.now(), fresh)
    windows = merged.windows
    if (!merged.share) break
    try {
      const r = await $.fs.write(sharedFile, JSON.stringify(merged.share), { ifVersion: version })
      if (!r || r.isSet !== false) break
    } catch {} // another session is writing
  }
  return windows
}

// Starts a pause when a usage pause rule is due.
async function checkPause($, fresh) {
  const rateLimits = await readUsage($, fresh)
  if (!guard.enabled || isHeld()) return // a compact pause refuses tools but lets requests go: this one replaces it
  const due = duePause(rateLimits, guard.rules, resumed, Date.now())
  if (due) await startPause($, due)
}

const isHeld = () => paused !== undefined && !paused.compact
let answered // the turn last ended with the paused answer below

// The answer of a request that was not sent, streamed as the model's would be.
async function* unsent(e) {
  const text = `Paused by the usage guard at ${usageOf(paused.win)}. Nothing was sent; say you want to continue.`
  yield { kind: 'text', index: 0, text }
  return { turnId: e.turnId, index: e.index, answer: text, toolUses: [], stopReason: 'end_turn', usage: null }
}

// Waits out a usage pause in place. A process sleep, because a hook's own time is limited and a call's is not.
const HOLD_SECONDS = 5
async function hold($, signal) {
  const isWindows = (await $.env.get('OS')) === 'Windows_NT'
  while (isHeld() && !(signal && signal.aborted)) {
    if (!hasPerson && isDead(paused.win, Date.now())) return endPause($)
    try {
      await $.process.run(isWindows ? ['pwsh', '-NoProfile', '-NonInteractive', '-Command', `Start-Sleep ${HOLD_SECONDS}`] : ['sleep', String(HOLD_SECONDS)])
    } catch { await $.clock.sleep(HOLD_SECONDS * 1000) }
  }
}

export function register(on) {
  on('session.start', async ($, e, next) => {
    await readGuard($)
    hasPerson = e.isInteractive !== false
    // An idle session's band follows what the others spend.
    if (hasPerson) try { $.clock.every(15000, () => { $.ui.invalidate('ui.render') }) } catch {}
    runToggle($, ['--sync']).catch(() => {})
    try { await checkContext($, await $.session.usage(), true) } catch {}
    try {
      await $.command.register({
        name: 'statusline-resets',
        description: 'Toggle the 5h/7d reset times on the status line',
        argumentHint: '[5h|7d] [toggle|on|off|clock|countdown|status]',
        immediate: true,
      })
    } catch {}
    try {
      await $.command.register({
        name: 'statusline-help',
        description: 'Manual for claude-statusline: status line, reset times, usage guard, Fable usage',
        argumentHint: '[topic] [page]',
        immediate: true,
      })
    } catch {}
    return next(e)
  })

  on('session.end', async ($, e, next) => {
    try { if (handed) { handed = undefined; await $.fs.remove(`${cacheDir}/${await $.session.id()}`) } } catch {}
    return next(e)
  })

  // An automatic compaction that outruns the pause rules (one large tool result can cross them all at once) is skipped,
  // and work freezes instead. After the go-ahead, or with no pause rule left to fire, it runs; so it does before the
  // first response (a resumed session), when there is no reading to tell a go-ahead from a fresh start.
  on('session.compact', async ($, e, next) => {
    if (isHeld() && e.trigger !== 'manual') { // a summary is a large request
      if (e.agentId === undefined && (hasPerson || e.trigger === 'precompute')) return { skip: 'Usage guard: work is paused' }
      await hold($, next.signal)
    }
    if (e.agentId !== undefined || e.trigger === 'precompute') return next(e)
    if (e.trigger === 'auto' && compact.enabled && room.left !== undefined) {
      const waiting = fired.waiting(pauseRules())
      if (waiting.length && !paused) await startCompactPause($, waiting, 0)
      if (paused && (paused.compact || waiting.length)) return { skip: 'Compact guard: work is paused before auto-compact' }
    }
    const r = await next(e)
    if (r.skip === undefined) {
      fired.rearm(undefined)
      if (paused?.compact) endPause($)
    }
    return r
  })

  on('command.run', { command: 'statusline-resets' }, async ($, e) => {
    const flags = resetsFlags(e.args)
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
  // that slot's reset time. A status-line link opens only on Ctrl/Cmd+click; a band Button takes
  // a plain click in the fullscreen terminal (Enter once focused, elsewhere).
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey) return next(e)
    const rateLimits = await readUsage($)
    const shown = BAND_SLOTS.map(([kind, label]) => [label, (rateLimits || []).find((w) => w.kind === kind)]).filter(([, w]) => w)
    if (!shown.length) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const press = (slot) => () => runToggle($, ['--set', 'toggle', '--slot', slot])
      .then((r) => $.ui.toast(r.exitCode === 0 ? r.stdout.trim() : r.stderr.trim() || `claude-statusline: toggle failed (exit ${r.exitCode})`))
      .catch((err) => $.ui.toast('claude-statusline: toggle failed: ' + (err && err.message ? err.message : String(err))))
    return h(Box, null, ...shown.flatMap(([label, w], i) => [
      ...(i ? [h(Text, null, ' ')] : []),
      h(Button, { key: 'bsl-' + label, onPress: press(label) }, `${label} ${Math.round(w.percentUsed)}%`),
    ]))
  })

  on('session.measure', async ($, e, next) => {
    const r = await next(e)
    try { await $.ui.invalidate('ui.render') } catch {}
    try { await checkPause($) } catch {}
    try { await checkContext($, e, true) } catch {}
    return r
  })

  on('turn.start', ($, e, next) => {
    if (e.agentId === undefined) { mainTurn = e.turnId; mainSteps = 0; mainDenied = false }
    return next(e)
  })

  // Every model request of every loop here (main, subagents, background and workflow agents) passes this point, and a
  // usage pause stops it here, before it is sent. An agent waits in place: answered instead, it would count as finished,
  // and a workflow would keep that empty answer. The main loop of a session with a person ends its turn, so that the
  // prompt is free. The usage is read before each request (another session may have spent) and after it (we did).
  // Fallback for a main loop that keeps calling tools after a compact pause's deny: counted from its first denied call
  // (a request made before it knew of the pause does not count), it gets two requests to report and stop by itself.
  // turn.step streams, so its hook is an async generator that forwards the stream.
  on('turn.step', async function* ($, e, next) {
    for (;;) { // again after a go-ahead: the other window may be due as well
      try { await checkPause($) } catch {}
      if (!isHeld()) break
      if (next.signal?.aborted) return yield* unsent(e)
      // Once per turn: a Stop hook that sends the turn on would otherwise get this answer in a tight loop.
      if (e.agentId === undefined && hasPerson && answered !== e.turnId) {
        answered = e.turnId
        return yield* unsent(e)
      }
      await hold($, next.signal)
    }
    if (paused && mainDenied && e.agentId === undefined && ++mainSteps > 2 && mainTurn) $.turn.abort({ turnId: mainTurn }).catch(() => {})
    const r = yield* next(e)
    try { await checkPause($, Boolean(r && r.usage)) } catch {} // a failed request brought no reading
    return r
  }).catch(async function* ($, e, next) { // a hold that fails must not let its request go
    return yield* isHeld() && !next.called ? unsent(e) : next(e)
  })

  // Every tool call in every loop (main, subagents, background and workflow agents). `tool.call`, not
  // `classic.PreToolUse`: only its input says which loop is calling (e.agentId), and a deny here comes first.
  // The context read is free ($.session.usage() without a breakdown). A usage pause lets tools run: they were asked for
  // before it, cost no tokens, and their results wait for the agent.
  on('tool.call', async ($, e, next) => {
    if (!paused) try { await checkContext($, await $.session.usage()) } catch {}
    if (!paused?.compact) {
      const r = await next(e)
      if (e.agentId !== undefined || r.deny !== undefined || !directives.length) return r
      return { ...r, context: [...(r.context || []), ...takeDirectives()] }
    }
    if (e.agentId === undefined) mainDenied = true
    return { deny: DENY(paused) }
  }).catch(($, e, next) => (paused?.compact && !next.called ? { deny: DENY(paused) } : next(e))) // a failed guard still holds a pause

  on('prompt.submit', async ($, e, next) => {
    // While paused, only the person's own typed prompt that clearly means "go on" resumes (judgeResume: a small model's
    // verdict, or the resume words when it cannot answer). Every other typed prompt,
    // slash commands included, is held back with the reason. Anyone else's prompt (a finished agent's notification,
    // a schedule, a plugin) still enters, so no report is lost, but only learns that work is held.
    const typed = PERSON.includes(e.origin?.kind)
    if (typed) await readGuard($)
    // A guard turned off in the config while paused never leaves tools denied.
    if (paused && !(paused.compact ? compact : guard).enabled) endPause($)
    if (typed) try { await checkContext($, await $.session.usage(), true) } catch {} // the window may have been changed
    if (paused && typed) {
      const p = paused
      if (e.command && p.compact && PASSING_COMMANDS.includes(e.command.name)) return next(e)
      if (e.command) return { drop: HELD(p, {}, true) }
      const v = await judgeResume($, e.text, p)
      if (!v.resume) return { drop: HELD(p, v, false) }
    }
    const person = typed && !e.command
    const context = [...(e.context || [])]
    if (!person) {
      if (!paused) return next(e)
      context.push(`${paused.compact ? `[compact guard] Work is paused at ${paused.left}% left until auto-compact` : `[usage guard] Work is paused at ${usageOf(paused.win)}`} until the user replies. Do not call tools or start agents; note this briefly and stop.`)
      return next({ ...e, context })
    }
    if (paused) {
      if (!paused.compact) resumed = { ...resumed, [paused.rule.window]: resume(paused.rule, paused.win, Date.now()) }
      context.push(paused.compact
        ? `[compact guard] The user resumed after a pause at ${paused.left}% left until auto-compact (rule ${paused.rule.at}%). Follow their instruction on how to proceed.`
        : `[usage guard] The user resumed after a usage pause at ${usageOf(paused.win)} (rule ${paused.rule.at}%). Follow their instruction on how to proceed.`)
      endPause($)
    }
    context.push(...takeDirectives())
    if (!guard.enabled) return next({ ...e, context })
    const rateLimits = await readUsage($)
    if (guard.inject && rateLimits.length) context.push(`[usage] ${usageLine(rateLimits, Date.now())}`)
    for (const n of dueNotes(rateLimits, guard.rules, Date.now())) if (n.message) context.push(`[usage guard ${n.window} ${n.at}%] ${n.message}`)
    return next({ ...e, context })
  }).catch(($, e, next) => (paused && PERSON.includes(e.origin?.kind) && !next.called
    ? { drop: HELD(paused, { fallback: true }, !!e.command) } : next(e))) // a failed guard still holds a pause
}
