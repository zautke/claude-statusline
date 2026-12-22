# Usage guard — design (draft for review, 2026-12-11)

## Intent
Make the model aware of the Claude subscription's rolling 5-hour usage, and let the user bind usage
thresholds to deterministic actions enforced by the harness, not by model goodwill. The user's own rule:
at 85% of the 5h window, pause the main agent and every running subagent, tell the user, and wait for the
user's reply. A graceful pause beats hitting the hard limit mid-task, which breaks in-flight work and forces
costly backtracking.

## Goals
- Every user prompt carries one line of usage context: `5h 62% (resets 18:40, 2h05m left) · 7d 41%`.
- A configurable ruleset in the existing config SSoT (`$CLAUDE_CONFIG_DIR/statusline.json`, key `usage_guard`).
- `pause` action: hard, deterministic stop of all agents; a user-visible notice that asks how to proceed.
- The user's reply after a pause is heeded: it resumes work, and the model is told the user resumed.
- Works identically on macOS (largo) and Windows (adagio): no bash/pwsh/python dependency.

## Non-goals / anti-goals
- Not a token budgeter or cost estimator. Not 7d enforcement (the ruleset is 5h-only for now).
- Anti-goal: a pause that silently loses subagent progress. Anti-goal: auto-resume without the user.
- Anti-goal: re-pausing on every call after the user chose to continue in the same window.

## Constraints (verified 2026-12-10/11)
- Settings hooks receive no usage data; only the statusline stdin carries `rate_limits` (code.claude.com/docs/en/statusline).
- The plugin already ships a mod (`hooks/register.js`, needs Claude Code >= 2.1.286). The mod API exposes
  usage directly: `$.session.usage()` (free) and the `session.measure` event, which fires after each main
  turn and whenever a rate-limit window moves a whole point (`SessionRateLimit { kind, percentUsed, resetsAt ISO }`).
- A mod's `classic.PreToolUse` result is allow/ask/deny + updatedInput + additionalContext only: no `continue:false`.
- `$.turn.abort({ turnId })` cancels only the main loop's running turn (running tools stopped).
- Plugin hooks run inside subagents (hooks docs). `$.session.append({ message: { type: 'system', ... } })`
  shows a notice the model never reads.

## Approaches
1. **Extend the existing mod (chosen).** One JS file, same behaviour on both OSes, usage pushed by the engine.
2. Settings command hooks as `.sh` + `.ps1` twins reading a statusline-written cache. One `hooks.json` cannot pick
   a shell per OS (Windows would need Git Bash, banned on adagio); two scripts to keep in sync; usage only as
   fresh as the last statusline render. Rejected.
3. Hooks poll `api/oauth/usage` themselves. A network call per tool call against a rate-limited endpoint. Rejected.

## Design
Config (defaults apply when the key is absent; an invalid key falls back to defaults, never to "off"):
```json
"usage_guard": { "enabled": true, "inject": true,
  "rules": [ { "at": 70, "action": "note", "message": "Prefer cheap steps; avoid new subagents." },
             { "at": 85, "action": "pause" } ] }
```
Default rules: `[{ "at": 85, "action": "pause" }]`.

Behaviour:
- `prompt.submit` (person's prompts only): re-read config; if paused, acknowledge the pause rule for this window,
  clear the pause and add "user resumed after pause at X%, follow their instruction"; add the usage line; add each
  crossed `note` rule's message.
- `session.measure`: when `rateLimits` changed and not paused, find the highest crossed, unacknowledged pause rule
  for the current window (key = action@at@resetsAt) and start a pause: toast + system notice
  `⏸ Usage guard: 5h usage 86% reached the 85% pause rule (resets 18:40, 1h12m left). Every agent has been told
  to stop and report. Reply with how you want to proceed; your reply resumes work.`
- `classic.PreToolUse` while paused (every loop): deny with "make no more tool calls; write a short progress
  report (done, left, how to resume); stop". Subagents end with a report, so progress is kept. Fallback: on the
  main loop's 3rd denied call, `$.turn.abort` its turn.
- A new window (new `resetsAt`) re-arms every rule. A higher pause rule (e.g. 95) can fire after the user
  resumed past 85 in the same window.

Files: `hooks/usage-guard.js` (pure logic), `hooks/register.js` (wiring), `statusline.example.json` (example key),
both renderers' `valid_config` accept the new key, `tests/usage-guard.test.ts` (`claude plugin test`), README section.

## Open for the builder / to verify first
- Does `classic.PreToolUse` from a mod fire inside foreground and background subagents and Workflow agents?
- Does `session.measure` move on subagent responses (usage is account-wide; it reports the last response's headers)?
- Pause triggered while the session is idle: the next prompt counts as the user's acknowledgement. Acceptable?
- Release: feature branch `feat/usage-guard` off `development`, draft PR, merge to development as 3.2.0.

## Review (Fable, 2026-12-11)
Evidence: `claude-code.d.ts` of Claude Code 2.1.345 (line numbers below), `claude plugin validate`, `node --check`.
Verified correct as drafted: `session.start`; `session.measure` `e.changed` / `e.rateLimits` (17631-17667) and
`SessionRateLimit` (17984-18000); `turn.start` `e.agentId` / `e.turnId` (21964-21987); `next({ ...e, context })`
(14269-14277); `$.session.usage()` free without a breakdown (3941-3950); system notice shape, one text block
(16660-16670); `$.turn.abort({ turnId })` main loop only (4162-4177); `$.env.get` literal names (5273-5287);
`$.fs.read` absolute path (4660-4680).

- **blocker** — `prompt.submit` returned early on `if (e.origin)`: `origin` is always present (an object with
  `kind`), so no prompt was ever injected and no reply ever resumed a pause; tools stayed denied for good.
  Evidence: 14297-14302, 13920-14009. Changed: the person's prompt is `origin.kind` of `composer`, `bridge` or `sdk`.
- **blocker** — `classic.PreToolUse` input is `ToolCallEnvelope` only, with no `agent_id` (1896, 20782), so every
  subagent's denied call counted as the main loop's and the third one aborted the main turn. Changed: the deny
  moved to `tool.call`, whose input carries `agentId` (392-402, 20794) and whose `{ deny }` is typed (20835-20844).
  It fires in subagents, teammates, workflow agents and engine forks (398-399) and above every `classic.PreToolUse`.
- **major** — the abort fallback counted denied calls: three parallel calls in one step aborted the turn before the
  model could write its report. Changed: counts the main turn's model requests while paused (`turn.step`, an async
  generator as `validate` requires; 6956-6963), reset at each main `turn.start`; abort on the third.
- **major** — rules 85 and 95, usage jumps to 96: resuming acknowledged 95 only, so 85 paused again at once.
  The `resetsAt` string key also re-armed on any change of the timestamp. Changed: one `resumed = { at, until }`
  (rules up to `at` stay quiet until that window's reset time); `ruleKey` and the `acked` set are gone.
- **major** — `enabled: false` set while paused left `paused` standing and every tool denied. Changed: cleared.
- **major** — a pause could be missed during a long subagent run: `session.measure` is documented for "each
  main-thread turn, and when a rate-limit window moves a whole point" (6861-6862), with no word on whose response
  moves it. Changed: `tool.call` also reads `$.session.usage()` (free) before each call when not paused. The
  `changed.includes('rateLimits')` filter is dropped: a resumed session already past the rule now pauses too.
- **major** — a guard hook that fails is skipped and the tool runs (5826-5827, 5851-5853). Changed: `tool.call`
  has a `.catch` that still denies while paused.
- **minor** — denied background agents report back as `task-notification` prompts, which start main turns during
  the pause. Dropping them would lose the reports, so those prompts (and schedules, plugins) get one context line:
  paused, call no tools. A slash command no longer counts as the user's reply.
- **minor** — the toast lasted 4 s (20724-20728). Changed: a keyed line on the notification bar for as long as the
  pause stands (20729-20746), removed on resume; the transcript notice is kept.
- **minor** — config: a UTF-8 byte-order mark (Windows editors) or a rules array with only invalid entries silently
  lost the user's rules or the pause. Changed: the mark is stripped; all-invalid falls back to the default pause;
  an explicit `[]` is honoured.
- **minor (scope)** — "both renderers' `valid_config` accept the new key" needs no work: the bash check
  (`scripts/statusline-command.sh` 30-46) tests known keys only and ignores others; the PowerShell renderer was
  not read in full. `$.agent.list()` plus TaskStop is not a better stop: TaskStop ends an agent without a report,
  and workflow agents are in no list (398). `$.session.send({ to: { agentId } })` (4104-4105) could nudge agents,
  but the deny already reaches each at its next call.
- **Not verified live**: whether `session.measure` fires on subagent responses, and the whole flow in a running
  session. `claude plugin validate` loads the module and lists its hooks; its one error is the reserved plugin
  name `claude-statusline`, which the shipped plugin already has. No `tests/usage-guard.test.ts` was written.
- Idle-time pause (open question 3): acceptable as drafted; the next typed prompt is the acknowledgement.
