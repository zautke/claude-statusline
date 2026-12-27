// claude-statusline mod: the /statusline-help manual. Pure: register.js measures the terminal and prints.
// Each topic is a short man page; a page never holds more lines than the terminal can show under the prompt.

export const RESERVE_ROWS = 9 // the command's echo, the prompt box, the status line and the mode line
export const DEFAULT_ROWS = 24 // when the terminal height cannot be read
const TIP = 'Run /statusline-help <topic> for a topic.'
const MAX_WIDTH = 100 // past this, lines get hard to read
const GUTTER = 6 // Claude Code indents command output ("  ⎿  ")
const LABEL = 'claude-statusline: '.length // and names the plugin before the first line

export const TOPICS = {
  index: `NAME
  claude-statusline - status line, usage guard, reset-time controls
SYNOPSIS
  /statusline-help [topic] [page]
TOPICS
  install   install, update, uninstall
  config    statusline.json: segments, labels, widths, fitting
  resets    5h/7d reset times: /statusline-resets, ctrl+x r, click
  guard     usage guard: 5h usage in context, note and pause rules
  compact   compact guard: act on the context left before auto-compact
  fable     Fable usage segment and its credentials
SEE ALSO
  /statusline-resets   skill configure-statusline`,

  install: `NAME
  install - plugin, status line launcher, key binding, click handler
INSTALL
  claude plugin marketplace add zautke/claude-statusline
  claude plugin install claude-statusline@claude-statusline
  Then run the installer, or ask the configure-statusline skill to:
    bash <plugin>/scripts/install.sh
    pwsh -NoProfile -File <plugin>/scripts/install.ps1   (Windows)
  It copies a launcher to ~/.claude/claude-statusline/ and points statusLine.command at it, so plugin updates need no settings edit.
OPTIONS
  -c, --config-dir DIR  profile to install into (default ~/.claude)
  -f, --force           replace a status line that is not ours
  -U, --uninstall       remove only what the installer added
  -W, --no-wt-scheme    Windows: leave Windows Terminal settings alone
  -h, --help            show the installer's help
UPDATE
  claude plugin update claude-statusline@claude-statusline, then restart Claude Code. Coming from 2.0.0, re-run the installer once for the ctrl+x r binding and the click handler.`,

  config: `NAME
  statusline.json - per-profile configuration
FILE
  \${CLAUDE_CONFIG_DIR:-~/.claude}/statusline.json. Start from the plugin's statusline.example.json; with no file, defaults apply.
KEYS
  segments           order and visibility: model profile cwd context compact disk tmp five_hour seven_day fable
  labels             text per segment, e.g. {"five_hour": "5h"}; one for compact replaces "compact @ 367.0K"
  widths             bar length per segment, 1-128
  fit.rows           1, or 2 for two aligned rows before shrinking
  fit.reserve        cells held back from the terminal width, 0-200
  fit.min_bar_cells  smallest bar before bars drop, 1-128 (default 3; a cell shows eighths)
  fit.ladder         what to drop, in order, when the line is too long: compact_int compact_word compact_no_count resets disk_label compact_short ctx_int no_parens disk_int ctx_no_total no_free fable_short disk_value ctx_no_used fable_label fable_segment seven_label five_label ctx_label compact_label compact_segment seven_segment five_segment
  displayCompactionWhenAutoIsOff  true (default): the compact slot reads (OFF) while Claude Code's auto-compact is off; false: it is hidden then
  fable, resets, resets_format, usage_guard, compact_guard: see those topics.
EDITING
  Ask the configure-statusline skill ("show Fable usage", "fit my split pane"), or edit the file. An invalid file is refused with the exact error; an unknown ladder step rejects the config.`,

  resets: `NAME
  reset times - when the 5h and 7d limits reset, on the status line
SYNOPSIS
  /statusline-resets [5h|7d] [toggle|on|off]
  /statusline-resets clock|countdown|status
  ctrl+x r      same as toggle; bound by the installer
  click         just click 5h N% or 7d N% above the prompt (no Ctrl or Cmd): toggles that slot
  link          the N% in the status line is a link; Claude Code opens links only with Ctrl/Cmd held
FORMATS
  clock      5h 10:13p; 7d F20|2:00p (day code, day of month, 12-hour time with a or p, local time). Day codes M T W R F Sa Su (R is Thursday).
  countdown  2h13m, 42m, 4d6h. Sets statusLine.refreshInterval to 60 when the status line is ours and none is set.
FIT
  On a narrow line the "resets" fit step drops them first (in the default ladder).
CONFIG
  resets         true | false (default true), or per slot {"five_hour": true, "seven_day": false}
  resets_format  clock | countdown (default clock)
NO CLICK
  Under tmux, WSL or NO_COLOR, or with a config dir other than ~/.claude or ~/.claude-<name>: use the band, the command or the key.
OLDER CLAUDE CODE
  Run scripts/resets-toggle.sh (resets-toggle.ps1 on Windows) with --get, --set on|off|toggle (--slot 5h|7d for one), or --format clock|countdown.`,

  guard: `NAME
  usage guard - usage in the model's context; pause before the 5h or 7d limit
DESCRIPTION
  Each prompt you type carries one line for the model:
    [usage] 5h 62% (resets 18:40, 2h05m left) · 7d 41%
  At a pause rule no further model request is sent by any agent (main, subagents, background, workflow). Each freezes where it stands and goes on from there later; nothing is lost. A line pinned under the prompt says so. All sessions share the newest reading, so all of them stop.
RESUME
  A small model (resume_model, default haiku) judges each prompt you type while paused. Say in any words that work should go on, and it does: "continue", "do it", "continue, and fix the tests first". You need not mention the pause. A question, a task on its own, "not yet" and "continue tomorrow" are held back, never sent, and you see why. Slash commands are held. With no verdict (API error, time-out, rate limit), a prompt starting with resume, continue or override resumes instead. That rule and lower ones stay quiet, in this session, until their window resets. Without a person (claude -p), work waits for the reset.
CONFIG
  "usage_guard": {"enabled": true, "inject": true, "rules": [
    {"at": 70, "action": "note", "message": "Prefer cheap steps."},
    {"at": 85, "action": "pause"},
    {"at": 96, "window": "7d", "action": "pause"}]}
  enabled   false turns it off, and lifts a pause in progress
  inject    add the [usage] line to each prompt
  rules     at: usage %, above 0 and up to 100; window: 5h (default) | 7d; action: note | pause; message: what a note tells the model
  resume_model       model that judges prompts during a pause (default haiku)
  resume_words       fallback with no verdict (default resume, continue, override)
  Without the key: pause at 85% and 95% of 5h, 96% and 98% of 7d. Rules without a 7d one keep the 7d pauses. A key that cannot be read falls back to that default, never to off. Read at each prompt.
REQUIRES
  Claude Code 2.1.345 or later.`,

  compact: `NAME
  compact guard - act before auto-compact replaces the conversation with a summary
DESCRIPTION
  Rules on the percentage left until auto-compact, the number in the compact slot. Default: pause at 7%.
ACTIONS
  pause      the usage guard's freeze: every tool call in every agent is refused, each is told to report and stop, and only a plain go-ahead resumes (see guard). /compact, /clear and /autocompact still run, and end the freeze once there is room again. If one large result jumps past the rule straight to auto-compact, that compaction is skipped and work freezes instead.
  directive  message reaches the main agent after its next tool call, or with your next prompt; work goes on.
  script     run is started once, with JSON on stdin: event, at, percent_left, tokens, threshold, session_id. Work goes on; a failure is shown.
CONFIG
  "compact_guard": {"enabled": true, "rules": [
    {"at": 20, "action": "directive", "message": "Write the handoff."},
    {"at": 10, "action": "script", "run": ["uv", "run", "~/save.py"]},
    {"at": 7, "action": "pause"}]}
  enabled   false turns it off, and lifts a pause in progress
  rules     at: % left, above 0 and up to 100; run: a program path, or a list with its arguments (no shell; ~/ is your home)
  A rule fires once, then again after there was room. resume_model and resume_words come from usage_guard. Without the key, or when it cannot be read: pause at 7%.
LIMITS
  Watches the main conversation, not subagents' own contexts. Does nothing while auto-compact is off. A resumed session is watched from its first response.
REQUIRES
  Claude Code 2.1.345 or later.`,

  fable: `NAME
  fable - Fable model usage segment
DESCRIPTION
  Shows Fable usage from a machine-wide cache. A detached refresh runs every fable.refresh_seconds; a cache older than fable.max_stale_seconds is not shown. Add "fable" to segments.
CREDENTIALS
  CLAUDE_CODE_OAUTH_TOKEN, then the macOS Keychain item "Claude Code-credentials", then the profile's .credentials.json. Tokens are never cached or logged.
CONFIG
  "fable": {"model": "Fable", "refresh_seconds": 600, "max_stale_seconds": 86400}
  model              the name shown
  refresh_seconds    60 or more (default 600)
  max_stale_seconds  60 or more (default 86400)`
}

// Wraps one line at width, leaving a line that fits as written (its column alignment intact). A "term   text" line
// keeps its term and hangs the rest under the text; any other continuation keeps the line's indent, as man does.
const cells = (t) => [...t].length
function wrapLine(line, width) {
  if (cells(line) <= width) return [line]
  const col = (line.match(/^ *\S.*?\S? {2,}(?=\S)/) || [''])[0].length
  const hang = col > 0 && col <= width / 2
  const lead = hang ? line.slice(0, col) : line.match(/^ */)[0]
  const cont = hang ? ' '.repeat(col) : lead
  const room = Math.max(1, width - cont.length) // a word longer than a line is cut, so no line wraps in the terminal
  const words = line.slice(lead.length).split(/ +/).flatMap((w) => w.match(new RegExp(`.{1,${room}}`, 'gu')) || [''])
  const out = []
  let cur = lead
  for (const word of words) {
    const sep = cur === lead || cur === cont ? '' : ' '
    if (cells(cur) + sep.length + cells(word) > width && cur.trim()) { out.push(cur); cur = cont + word }
    else cur += sep + word
  }
  out.push(cur)
  return out
}

// Parses "[topic] [page]" and returns the page text, wrapped to columns and cut to fit rows.
export function helpPage(args, columns, rows) {
  const [first = '', second = ''] = (args || '').trim().toLowerCase().split(/\s+/)
  const named = first && !/^\d+$/.test(first)
  const topic = named ? first : 'index'
  const want = Number(named ? second || 1 : first || 1)
  if (!TOPICS[topic]) return `No help topic "${first}". Topics: ${Object.keys(TOPICS).filter((t) => t !== 'index').join(', ')}.`
  const width = Math.min(MAX_WIDTH, Math.max(20, (columns || 80) - GUTTER))
  const lines = TOPICS[topic].split('\n').flatMap((l) => wrapLine(l, width))
  const name = topic === 'index' ? '' : ` ${topic}`
  const head = (n, pages) => `statusline-help${name}` + (pages > 1 ? ` (${n}/${pages})` : '')
  const more = (n) => `-- more: /statusline-help${name} ${n} --`
  // The first line follows Claude Code's label; with under 16 cells left beside it, the label keeps a line to itself.
  const opening = (t) => (width - LABEL >= 16 ? wrapLine(t, width - LABEL) : ['', ...wrapLine(t, width)])
  const edges = opening(head(99, 99)).length + Math.max(wrapLine(more(99), width).length, wrapLine(TIP, width).length) // the most rows they take
  const size = (rows || DEFAULT_ROWS) - RESERVE_ROWS - edges
  if (size < 1) return opening(`Too short to show help: needs ${RESERVE_ROWS + edges + 1} rows.`).join('\n')
  const pages = Math.ceil(lines.length / size)
  const n = Math.min(Math.max(1, want || 1), pages)
  const foot = n < pages ? more(n + 1) : topic === 'index' ? TIP : ''
  return [...opening(head(n, pages)), ...lines.slice((n - 1) * size, n * size), ...(foot ? wrapLine(foot, width) : [])].join('\n')
}
