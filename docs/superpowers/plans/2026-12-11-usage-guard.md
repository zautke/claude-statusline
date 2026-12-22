# Usage Guard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Inject 5h usage into every user prompt and hard-pause all agents at configurable usage thresholds, resuming on the user's reply.

**Architecture:** Extends the plugin's existing mod (`hooks/register.js`). Pure rule logic in `hooks/usage-guard.js`; engine wiring (`tool.call` deny in every loop, `prompt.submit` context and resume, `session.measure` trigger, `turn.step` abort fallback) in `register.js`. Config lives in `statusline.json` under `usage_guard`.

**Tech Stack:** Claude Code mod API (JS module, Claude Code 2.1.345 types), `claude plugin test` (`claude-code/testing`), existing bash/pwsh test scripts.

**Spec:** `docs/superpowers/specs/2026-12-11-usage-guard-design.md` (includes the Fable review). Reviewed draft code: scratchpad `draft/hooks/{usage-guard,register}.js` — copy, do not rewrite.

## Global Constraints

- Defaults when `usage_guard` is absent: `{ enabled: true, inject: true, rules: [{ at: 85, action: 'pause' }] }`.
- Actions: `note` (adds `message` to context once crossed) and `pause`. `at` in (0, 100].
- Invalid config falls back to defaults, never to "off"; explicit `rules: []` is honoured.
- Only the person's typed prompt (origin kind `composer`, `bridge`, `sdk`, no slash command) resumes a pause.
- Same behaviour on macOS and Windows: no shell or Python dependency in the guard.
- Commits: Conventional Commits. Version: `.claude-plugin/plugin.json` and marketplace stay three-number; merge to `development` bumps 3.1.0 → 3.2.0 with a CHANGELOG entry.

## Review Focus

- Usage absent (API key login, before the first response): no context line, never a pause, no errors.
- User resumes at 90% with rules 85 and 95: no re-pause until 95 or the window resets.
- A background agent's task-notification arrives mid-pause: no resume, tools stay denied.
- Config edited to `enabled:false` mid-pause: pause lifts on the next prompt.
- Window resets while paused: still paused until the user replies (the user decides).

---

### Task 1: Rule logic

**Files:**
- Create: `hooks/usage-guard.js` (copy of reviewed draft)
- Test: `tests/usage-guard.test.ts`

**Interfaces:**
- Produces: `DEFAULTS`; `loadConfig(raw: string) -> { enabled, inject, rules[] }`; `fiveHour(rateLimits) -> SessionRateLimit|undefined`; `resume(rule, win, now) -> { at, until }`; `duePause(win, rules, resumed, now) -> rule|undefined`; `dueNotes(win, rules) -> rule[]`; `resetText(resetsAt, now) -> string`; `usageLine(rateLimits, now) -> string`.

- [ ] **Step 1: Write failing tests** `tests/usage-guard.test.ts` importing `../hooks/usage-guard.js`:
  - `loadConfig('')` and `loadConfig('{bad')` equal `DEFAULTS`; BOM-prefixed JSON parses; all-invalid rules → default pause; `rules: []` → `[]`; rules sorted by `at`.
  - `duePause({percentUsed:86,resetsAt:R}, [85 pause, 95 pause], undefined, now)` → 85 rule; at 96 → 95 rule; with `resumed={at:85,until:t(R)}` at 90 → undefined, at 96 → 95 rule; after `until` passes → 85 rule again.
  - `dueNotes` returns crossed notes only; `usageLine([{kind:'five_hour',percentUsed:62,resetsAt:...},{kind:'seven_day',percentUsed:41}], now)` matches `/^5h 62% \(resets \d\d:\d\d, \dh\d\dm left\) · 7d 41%$/`; `usageLine([])` is `''`.
- [ ] **Step 2:** `claude plugin test .` — expect failure (module missing).
- [ ] **Step 3:** Copy `draft/hooks/usage-guard.js` into `hooks/`.
- [ ] **Step 4:** `claude plugin test .` — PASS.
- [ ] **Step 5:** Commit `feat(usage-guard): rule logic and config loading`.

### Task 2: Engine wiring

**Files:**
- Modify: `hooks/register.js` (replace with reviewed draft)
- Test: `tests/usage-guard-mod.test.ts`

**Interfaces:**
- Consumes: Task 1 exports.
- Produces: hooks on `session.start`, `session.measure`, `turn.start`, `turn.step`, `tool.call`, `prompt.submit`.

- [ ] **Step 1: Write failing mod tests** (style of `tests/statusline-resets.test.ts`; stub `$.session.usage` / `session.measure` rate limits and `$.fs.read` config):
  - below threshold: a Bash `tool.call` passes; a person prompt gets context `[usage] 5h 50% …`.
  - measure at 86%: a system notice containing `reached the 85% pause rule` is appended; `tool.call` (main and `agentId:'a1'`) answers `{ deny }` starting `USAGE PAUSE`.
  - a non-person prompt (task-notification origin) while paused: tools still denied, context contains `Work is paused`.
  - person prompt while paused: context contains `The user resumed`; next `tool.call` passes at 90%.
  - config `{"usage_guard":{"enabled":false}}` read while paused: pause lifts.
  - no rate limits: no context line, no pause, no throw.
- [ ] **Step 2:** `claude plugin test .` — the new tests fail.
- [ ] **Step 3:** Copy `draft/hooks/register.js` over `hooks/register.js`; keep the existing `/statusline-resets` code byte-identical.
- [ ] **Step 4:** `claude plugin test .` — all mod tests PASS (old resets tests included); `claude plugin validate .` shows only the known reserved-name error.
- [ ] **Step 5:** Commit `feat(usage-guard): pause all agents and inject usage via the mod`.

### Task 3: Config, docs, CI, release prep

**Files:**
- Modify: `statusline.example.json` (add `usage_guard` with a 70% note and 85% pause), `README.md` (Usage guard section: what it does, config keys, defaults, resume behaviour, needs Claude Code 2.1.345+), `.github/workflows/ci.yml` (plugin job pin 2.1.322 → 2.1.345, both lines), `CHANGELOG.md`.

- [ ] **Step 1:** Add the example key; run `bash tests/test-package.sh` and `pwsh -File tests/test-package.ps1` — both renderers still render with it (they ignore unknown keys).
- [ ] **Step 2:** README section + CI pin + CHANGELOG `Unreleased` entry.
- [ ] **Step 3:** All suites: `for t in tests/*.sh; do bash "$t"; done`, `claude plugin test .`, every JSON parses (`jq empty`).
- [ ] **Step 4:** Commit `docs(usage-guard): config example, README, CI pin`.

### Task 4: Live verification

- [ ] **Step 1:** Load the worktree plugin in a real session (`claude --plugin-dir <worktree>`), config with a `pause` rule just below current 5h usage; send a prompt that spawns a subagent doing several tool calls.
- [ ] **Step 2:** Observe: notice + bar line, subagent ends with a report, main stops; reply "continue" → work resumes, no re-pause. Capture evidence (transcript excerpts) into the PR.
- [ ] **Step 3:** Restore config; record the run in the kb run ledger.
