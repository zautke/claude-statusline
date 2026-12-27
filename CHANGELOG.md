# Changelog

All notable changes to claude-statusline (formerly braisenly-statusline) are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the plugin adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). Releases are tagged `claude-statusline@X.Y.Z`
(up to 1.1.0: `braisenly-statusline@X.Y.Z`).

## [Unreleased]

## [3.7.8] - 2026-12-27

### Added

- Usage guard rules take a `window`: `5h` (the default) or `7d`. The guard now pauses at 96% and 98% of the 7d window without any configuration (`fix/usage-guard-all-windows`)
  - 237 · [82d7c30](https://github.com/zautke/claude-statusline/commit/82d7c307a0a5e2d79676dec87ec8ef3777025279) fix(guard): guard the 7d window, freeze requests, share usage across sessions
  - 238 · [de36c73](https://github.com/zautke/claude-statusline/commit/de36c731487fb65f38200b0ca0b421207c21a318) fix(guard): close the ways past a usage pause that review found
  - 239 · [0cec9b9](https://github.com/zautke/claude-statusline/commit/0cec9b97894b02baa8873b095bd57244560b4350) fix(statusline): keep the colour reset when the PowerShell renderer reads usage.json
  - 240 · [34099fe](https://github.com/zautke/claude-statusline/commit/34099fe7baa890f51545cb9fb57d7c563ba3b59b) fix(guard): never lose a higher reading when sessions share at the same time
- One usage reading for all sessions: the mod shares what each response reports, every session checks it before each request, and the `5h` and `7d` slots and band buttons show it, so an idle session is no longer hours behind (`fix/usage-guard-all-windows`)

### Changed

- A usage pause holds model requests instead of refusing tool calls. Every agent, workflow agents included, freezes where it stands and goes on from there after your go-ahead: no tokens are spent on reports, no agent ends early, and no work is lost (`fix/usage-guard-all-windows`)
- A second 5h pause at 95%, for work that went on past the one at 85% (`fix/usage-guard-all-windows`)

### Fixed

- The 7d limit was never guarded: on 2026-12-27 the window went from 96% to 100% in 1 h 50 min with no pause, and every running agent died on the limit error (`fix/usage-guard-all-windows`)

## [3.7.7] - 2026-12-22

### Fixed

- The `compact` slot follows the session's live auto-compact state, which Claude Code reports, instead of only the settings files: `OFF` or the countdown is right after a change in `/config`, with managed settings and with `--settings` (`fix/compact-live-state`)
  - 233 · [25ed436](https://github.com/zautke/claude-statusline/commit/25ed436ce6e3d86c362927e6d767a2decb27937c) fix(compact): the slot follows the session's live auto-compact state
  - 234 · [3621729](https://github.com/zautke/claude-statusline/commit/36217293dd7b61bcf1834dfbe41c0d92b08adfb5) docs(changelog): link the live auto-compact fix

## [3.7.6] - 2026-12-22

### Added

- Rings in the PowerShell renderer (Windows), and `ring.mode` in both renderers: `color` (the two-tone two-cell ring of the macOS renderer, drawn from a colour font that Windows Terminal cannot recolour), `slice8` (Nerd Font pie, one cell, 9 steps), `unicode` (`○◔◑◕●`, any font), `lab5` (the two-cell laboratory ring) or `auto`, which picks `color` when the Windows Terminal profile lists `Statusline Rings Win`, else `slice8` with a Nerd Font (`feat/windows-rings`)
  - 227 · [a24678c](https://github.com/zautke/claude-statusline/commit/a24678c3ad86a5179c0579d5d3c22215b871e2a1) feat(statusline): rings on Windows, ring.mode slice8, unicode, lab5 or auto
  - 228 · [803f888](https://github.com/zautke/claude-statusline/commit/803f88850ee017c07ba75e393ddf6c89597c102d) fix(statusline): find Windows Terminal's settings without WT_SETTINGS_DIR
  - 230 · [fdfdf3f](https://github.com/zautke/claude-statusline/commit/fdfdf3f) feat(statusline): largo's two-tone ring in Windows Terminal, ring.mode color

## [3.7.5] - 2026-12-21

### Changed

- The arrow before the reset times is gone: `5h (20%) 10:13p` (`fix/bars-survive-narrow`)
  - 221 · [9904d8a](https://github.com/zautke/claude-statusline/commit/9904d8aebe83a86a2edf62b9092a5edf42c93168) fix(statusline): bars in eighths, down to 3 cells, and kept before the compact label's words
  - 222 · [9fed0b2](https://github.com/zautke/claude-statusline/commit/9fed0b2b58f130a3d883f6e0f3003fd54c28af88) fix(resets): 5h and 7d toggle independently, no arrow before the times
  - 224 · [71da130](https://github.com/zautke/claude-statusline/commit/71da1301fa7c5de28c3ed40393d43cdce3182886) test(resets): an unknown slot falls back to the whole default line
- Bars are drawn in eighths of a cell on a solid grey track, without brackets, and shrink to 3 cells instead of 5 (`fit.min_bar_cells`): a 3-cell bar shows 24 levels in the place of 5 (`fix/bars-survive-narrow`)
  - 220 · [80a832d](https://github.com/zautke/claude-statusline/commit/80a832d76e6bef693d65875c565a2886eee36ae3) docs(changelog): task bullet for fix/bars-survive-narrow

### Fixed

- The 5h and 7d reset times toggle independently: a click, a band button or `/statusline-resets 5h` changes only its own slot; `resets` also takes `{"five_hour": …, "seven_day": …}` (`fix/bars-survive-narrow`)
- Bars no longer vanish below about 200 columns, which the `compact` slot had caused since 3.7.0: its label is shortened before any bar is dropped (`fix/bars-survive-narrow`)

## [3.7.4] - 2026-12-21

### Fixed

- The `compact` label reads `compact @ 367.0K` and shows only the token count Claude Code itself reports; without a report it is `compact`, never a worked-out figure (`fix/compact-label-short`)
  - 216 · [958b72d](https://github.com/zautke/claude-statusline/commit/958b72d44b315d34d94f576e24a2be6848e74437) docs(changelog): task bullet for fix/compact-label-short
  - 217 · [14b8b39](https://github.com/zautke/claude-statusline/commit/14b8b396dc34689ed6c75f06608ea4f77a5dd940) fix(statusline): compact label is short and prints only the reported threshold

## [3.7.3] - 2026-12-21

### Added

- Compact guard: at 7% left before auto-compact (configurable) it freezes the session as the usage guard does, sends Claude a directive or runs a script; the `compact` label names the token count where auto-compact fires (`left before compact @ 367.0K`) and narrows in five steps (`feat/compact-guard-and-label`)
  - 202 · [1453b63](https://github.com/zautke/claude-statusline/commit/1453b6308a2c4facf1420f505ff83d108acf86ce) docs(changelog): task bullet for feat/compact-guard-and-label
  - 203 · [0535bfc](https://github.com/zautke/claude-statusline/commit/0535bfca6d030e111c6e9833c5f9fc4ef587e25f) docs(changelog): correct 3.7.0 to 3.7.2 entries
  - 204 · [0e12a8d](https://github.com/zautke/claude-statusline/commit/0e12a8d6aa75263b0d5c57ea130d6ae9f53c3a2b) feat(guard): compact guard freezes, instructs or runs a script before auto-compact
  - 205 · [8e0fcc5](https://github.com/zautke/claude-statusline/commit/8e0fcc5614c1b75c7754f127494c39187327409f) feat(statusline): compact label names the token count where auto-compact fires
  - 207 · [3f81102](https://github.com/zautke/claude-statusline/commit/3f81102e1049b9ea7a5664c0014df3a29b049009) test(statusline): the compact gauge shares the hue scale of the others, reversed
  - 208 · [fa20f58](https://github.com/zautke/claude-statusline/commit/fa20f581d8f94638221cd352c5811230c3423cb8) fix(guard): resume check judges the wish to go on, not its form; overlapping calls wait
  - 209 · [2138091](https://github.com/zautke/claude-statusline/commit/21380918106f77e32de0f641d07d1562d1aa8675) docs(changelog): resume check and hue test in 3.7.3
  - 210 · [5a8465d](https://github.com/zautke/claude-statusline/commit/5a8465d43a6451be1a28794b96a23fb551682d2a) test: help pages in one assertion, fewer hue renders
  - 211 · [31dea8a](https://github.com/zautke/claude-statusline/commit/31dea8a9f0b39fb277b35344bf85f0b57381ea6a) fix(guard): a failed context reading is taken again at the next call
  - 212 · [94dff9d](https://github.com/zautke/claude-statusline/commit/94dff9df8c51bedf2d6470f44eabca878544c9fa) docs(changelog): failed reading fix in 3.7.3
  - 213 · [e3c635e](https://github.com/zautke/claude-statusline/commit/e3c635e0a0e331d62c0ef901b67648d2c285e75e) feat(statusline): the compact label reads "left before compact @ 367.0K"

### Removed

- `usage_guard.resume_confidence`: the resume check no longer scores itself, its verdict decides; the key is ignored (`feat/compact-guard-and-label`)

### Fixed

- A reply that says to go on resumes a paused session whatever else it holds. The check demanded that it acknowledge the pause and took an added task or condition as doubt, which held back one such reply in three (`feat/compact-guard-and-label`)

## [3.7.2] - 2026-12-21

### Fixed

- The `compact` bar and ring drain with their number: full and green at 100% left, the used part grey (clockwise from the top of the ring, from the right end of the bar), the remaining part turning from green to red as it shrinks (`fix/compact-gauge-drains`)
  - 196 · [1919a58](https://github.com/zautke/claude-statusline/commit/1919a58ed74f3ff9158cd411d16358addb71aa79) docs(changelog): task bullet for fix/compact-gauge-drains
  - 197 · [7cd7941](https://github.com/zautke/claude-statusline/commit/7cd79410d7f85b59dae6ff9af01aa9ce35bc072e) fix(statusline): compact bar and ring drain with their number
  - 199 · [ff42613](https://github.com/zautke/claude-statusline/commit/ff426133a04a90ac1f8e14dda9ad993bf1f59afe) fix(statusline): draining ring empties clockwise from the top
  - 200 · [e15d59e](https://github.com/zautke/claude-statusline/commit/e15d59efeb2f05273ce35d58cb25094d2552858c) docs(changelog): ring direction in 3.7.2

## [3.7.1] - 2026-12-21

### Fixed

- The `compact` slot counts down: its number is the percentage left until auto-compact fires, the same figure as Claude Code's own indicator; the bar, ring and colour still fill and redden towards compaction (`fix/compact-percent-left`)
  - 192 · [fc47289](https://github.com/zautke/claude-statusline/commit/fc47289b41d350307c1d5c85e93d2c9410b7b968) docs(changelog): task bullet for fix/compact-percent-left
  - 193 · [35e6cca](https://github.com/zautke/claude-statusline/commit/35e6cca82b100899af9196bd2c49cd7e0f2a07cb) fix(statusline): compact slot counts down to auto-compact

## [3.7.0] - 2026-12-21

Tasks since 3.6.0: [README overhaul and drift-control removal](#361---2026-12-20), [12-hour reset clock and usage band](#362---2026-12-20), [PowerShell render time limit](#363---2026-12-20), [ctx percentage base](#364---2026-12-21), and the `compact` slot below.

### Added

- `compact` slot: how much of the context is used before auto-compact fires, `(OFF)` when auto-compact is off, hidden when off with `displayCompactionWhenAutoIsOff: false`; exclusion ladder steps `compact_short` (`cpt`), `compact_label`, `compact_segment` (`feat/compact-slot`)
  - 183 · [43d541b](https://github.com/zautke/claude-statusline/commit/43d541b1526caae19bc615e3bdd10d014eb00d56) docs(changelog): task bullet for feat/compact-slot
  - 184 · [30be205](https://github.com/zautke/claude-statusline/commit/30be2050356d786d728f0b161edc558f7f37deb1) feat(statusline): compact slot shows usage up to auto-compact
  - 185 · [6b5b3d7](https://github.com/zautke/claude-statusline/commit/6b5b3d71bee57c99298ff279731a6c4f2eb98321) docs(statusline): document the compact slot and run its tests in CI
  - 187 · [5678312](https://github.com/zautke/claude-statusline/commit/5678312b8c7b0dfff63e361eb2150e365c8cde9a) fix(statusline): cap the inferred compact window at the context size
  - 188 · [e0a6ac7](https://github.com/zautke/claude-statusline/commit/e0a6ac7494beb7b0f9f0b3899bd4e45488fbbfdb) docs(changelog): log the compact window cap under 3.7.0
  - 189 · [6b5a5e8](https://github.com/zautke/claude-statusline/commit/6b5a5e8b389089031ffdda56d4805b58ba361502) fix(statusline): count output tokens when the input rounds to 0%
  - 190 · [6e147b8](https://github.com/zautke/claude-statusline/commit/6e147b82ea154671f2c972dde22ed4f2ec048f30) docs(changelog): log the output token fix under 3.7.0

## [3.6.4] - 2026-12-21

### Fixed

- The ctx percentage is again `total_input_tokens` as a share of `context_window_size`, so `used/total (N%)` agrees with itself: since Claude Code 2.1.336 `used_percentage` is measured against the auto-compact window and showed 88% beside 352.9K/1M (`fix/ctx-pct-full-window`)
  - 179 · [ee0a2d9](https://github.com/zautke/claude-statusline/commit/ee0a2d9e95f577f239ce710c625597cf86419619) docs(changelog): task bullet for fix/ctx-pct-full-window
  - 180 · [aae8932](https://github.com/zautke/claude-statusline/commit/aae8932578f1da031dc0a1d0b4071e69ab1d4620) fix(statusline): ctx percentage is total_input_tokens of context_window_size

## [3.6.3] - 2026-12-20

### Fixed

- The PowerShell renderer (and so the launcher that runs it in-process) kills itself after a hard wall-clock limit (`CLAUDE_STATUSLINE_TIMEOUT_SEC`, default 20 s, 0 disables); hung renders no longer live for days (INC-2026-12-013) (`fix/inc-2026-12-013-statusline-timeout`)
  - 174 · [bc4191e](https://github.com/zautke/claude-statusline/commit/bc4191e702986bf6210cd366c8361d2aa4908531) docs(changelog): task bullet for fix/inc-2026-12-013-statusline-timeout
  - 175 · [79c6b18](https://github.com/zautke/claude-statusline/commit/79c6b18e5b34179e8f06e7ef63dace06e1503921) fix(statusline): hard wall-clock limit kills a hung render (INC-2026-12-013)
  - 176 · [b44a938](https://github.com/zautke/claude-statusline/commit/b44a93857bb2c0e7f48355c6ef75aa8b7c7e5794) fix(statusline): keep the 20 s default when CLAUDE_STATUSLINE_TIMEOUT_SEC is malformed

## [3.6.2] - 2026-12-20

### Added

- **Plain-click toggle in a band above the prompt.** The mod draws a row with a `5h N%` and a `7d N%` button. A plain click on either (fullscreen rendering), or Enter on a focused button, toggles the reset times as `/statusline-resets` does, and the status line redraws at once. The row appears once the first usage figures arrive and redraws when they change. A status-line link opens only on Ctrl/Cmd+click, so the plain click lives in the band.
- 12-hour reset clock, percent-only toggle link and plain-click usage band (`feat/click-percent-12h`)
  - 160 · [a40921d](https://github.com/zautke/claude-statusline/commit/a40921d886993be2021ba14a141974a239e28e45) wip(statusline): 12-hour reset clock, percent-only toggle link, plain-click usage band

### Changed

- **Reset times in 12-hour form.** The clock format prints `↻10:13p` for the 5h window and `↻M16|2:00a` for the 7d window: the hour without a leading zero, then `a` or `p`; midnight is `12:00a` and noon `12:00p`. Both renderers.
- **The toggle link covers only the percentage.** The Ctrl/Cmd+click link spans only the `N%` inside the 5h and 7d parentheses, not the whole slot. On a stacked line only the values row carries it.

### Removed

- **The click hint icons.** The `⊟◂` and `⊞◂` glyphs after the 5h and 7d slots, with their constants.

## [3.6.1] - 2026-12-20

### Removed

- The `/drift-control` command, its scripts, Textual menu, tmux popup, rubric, tests and docs, the `drift` help topic, and the legacy `drift` segment name in `statusline.json` (a config that still lists it is now invalid and falls back to the defaults). The last code state is kept on branch `parked/drift-control`.

### Changed

- readme overhaul (`docs/readme-overhaul`)
  - 160 · [d6b4bb2](https://github.com/zautke/claude-statusline/commit/d6b4bb20e3285a405ac9b99ee8afd0f7aae091c4) docs(readme): rewrite README with hero image and progressive-exclusion showcase
  - 161 · [869bbca](https://github.com/zautke/claude-statusline/commit/869bbca13aac9f2910177b75967406cdb0b70edd) docs(readme): quote Mermaid labels so GitHub renders the fit pipeline
  - 162 · [cd381b1](https://github.com/zautke/claude-statusline/commit/cd381b179527154ea6ee526ad10cf4bb6ae1503f) refactor(drift): remove the drift-control tooling from the plugin
  - 164 · [dad4594](https://github.com/zautke/claude-statusline/commit/dad459476cc1ab387f57557b76766ac54f3b13ba) chore(git): ignore .worktrees/ for in-repo worktrees
  - 165 · [a8cc70f](https://github.com/zautke/claude-statusline/commit/a8cc70f6cd62088ddb64d4b30bba3fd8edf36309) test(package): accept the build-stamped plugin version X.Y.Z+N on task branches

## [3.6.0] — 2026-12-11

### Changed

- The ctx count is shown in K and M units again (`361.6K`), as it was before 3.5.0, because the progressive-exclusion fit ladder is sized to the character for that form. The 3.5.0 calculation stays: the count is `total_input_tokens + total_output_tokens`, the figure Claude Code shows as "N tokens". Both renderers.

## [3.5.0] — 2026-12-11

### Fixed

- **The ctx count now reads exactly what Claude Code shows above the prompt ("N tokens").** It was `total_input_tokens` rounded to one decimal (`361.1K`), while Claude Code counts input, cache reads and writes **plus the last response's output**, in whole tokens (`361573`). The status line now prints `total_input_tokens + total_output_tokens` whole, in both renderers: `ctx 361573/1M (36%)`. The figure is from the last response, as Claude Code's own counter is. Only the `ctx_int` fit step shortens it, to `362K`, when the line does not fit. Without `total_output_tokens` (older Claude Code), the input alone is shown. Measured: for the request with 361,114 input and 459 output tokens, Claude Code showed 361573 and the status line now shows 361573.

## [3.4.0] — 2026-12-11

### Minor changes

- **Usage guard: a small model judges whether you mean to continue.** While paused, each prompt you type is sent to `resume_model` (default `haiku`) through `$.model.complete`, with a fixed instruction and a JSON schema, and comes back as `{intent: continue | other, confidence, reason}`. Only `continue` at or above `resume_confidence` (default 0.9) lifts the pause. A question, a new task that does not acknowledge the pause, hedged or conditional wording and anything unclear are held back with `{ drop }`, and the verdict with its reason is shown in their place. Slash commands are always held. When the model gives no usable verdict (an API error, a 10-second time-out, a rate limit, an unreadable reply), the resume words from 3.3.0 decide, so a failing model never locks you out. Live, with real Haiku: "run the tests" was held (other, 0.92); "should I continue?" was held (other, 0.97); "continue if it's not too expensive" was held (other, 0.88); "ok, I have seen the usage pause. Go ahead: …" resumed.

## [3.3.0] — 2026-12-11

### Minor changes

- **`/statusline-help [topic] [page]`** (mod, immediate, no model turn): a man-page-style manual for every plugin feature, with topics `install`, `config`, `resets`, `guard`, `fable` and `drift`, plus an index. Each page is wrapped to the terminal's width and cut to its height, so nothing scrolls off the top of the viewport. The height is read from the terminal Claude Code runs in (24 rows when it cannot be read), and longer topics continue on numbered pages. The text is shown to you only and is never sent to the model. New identity constant `HELP_COMMAND_NAME`.
- **Usage guard: only an explicit intent to continue lifts a pause.** Before, any typed prompt resumed, so a command typed without reading the pause notice would resume work and be acted on. Now, while paused, a typed prompt resumes only if its first word is `resume`, `continue` or `override` (any case), standing alone, with no question in its first sentence: `resume: finish the PR`. Every other typed prompt, slash commands included, is held back with `{ drop }`: it is never sent, and the reason, with the way to continue, is shown in its place. Any doubt keeps the pause. Agent notifications still enter, so a subagent's report is not lost, while tools stay refused. The list is configurable as `usage_guard.resume_words`; an invalid list falls back to the defaults. If the guard fails while paused, it still holds the prompt back.

## [3.2.0] — 2026-12-11

### Minor changes

- **Usage guard** (mod, Claude Code ≥ 2.1.345, declared as `engines` in plugin.json; `/statusline-resets` now needs it too): injects the 5-hour usage line into the model's context with each typed prompt, and enforces a configurable ruleset (`usage_guard` in `statusline.json`). The default rule pauses at 85%: every tool call in every loop is refused with a stop-and-report instruction, the pause is shown in the transcript and pinned under the prompt, and the person's next typed prompt resumes. `note` rules add a message to the context. Same behaviour on macOS and Windows. CI's mod tests move to Claude Code 2.1.345.

## [3.1.0] — 2026-11-25

### Minor changes

- Experimental **ring** indicator style for the bash renderer (`style: "ring"`, `ring.grey`, default 76): two code points in two cells — a neutral-grey remainder and the filled arc in the heat colour, with a notch at the fill boundary. Ships with the laboratory assets under `lab/radial/` (fontTools generators, `StatuslineRingsLab*` fonts, evidence images, iTerm2 grey-track rule). Laboratory-grade: the production font and the Windows Terminal round are still pending; the PowerShell renderer is unchanged. The ring drops last in the fit ladder.

## [2.4.0] — 2026-11-25

### Removed

- The `fit.resize_watch` setting and the `resize-watch` sidecar (`scripts/resize-watch.sh` / `resize-watch.ps1`), which rewrote `statusLine.command` in `settings.json` with a `# bsl-cols=N` nonce to force a redraw about two seconds after a terminal resize. Claude Code 2.1.326 (2026-11-16) re-runs the status line on terminal resize natively ([anthropics/claude-code#107291](https://github.com/anthropics/claude-code/issues/107291), closing [#76988](https://github.com/anthropics/claude-code/issues/76988)); measured re-render ~0.8–2.1 s after the resize with no watcher and no settings writes. A leftover `resize_watch` key in `statusline.json` is accepted and ignored. The ` # bsl-cols=<n>` nonce remains in use by the resets toggle. Requires Claude Code ≥ 2.1.326 for automatic refit on resize.

## [2.3.1] — 2026-11-17

### Patch changes

- The context segment counts tokens in decimal units, as Claude Code does: 182,832 tokens reads `182.8K` (was `178.5K`) and a 1,000,000-token window reads `1M` (was `953.7K`). The byte formatter, which divides by 1024, was being used for tokens. Disk sizes keep binary units. Both renderers.

## [2.3.0] — 2026-11-16

### Minor changes

- The 7d clock shows the reset's day of month and full time: day code, two-digit day of month, then `|HH:MM`, for example `↻Su22|14:00` (was `↻Su14`, whose hour read like a date). The 5h clock and both countdowns are unchanged.

## [2.2.0] — 2026-11-16

### Minor changes

- The 7d clock writes the weekend day codes in title case: `Sa` (Saturday) and `Su` (Sunday), for example `↻Sa14`. Weekdays stay one capital letter: `M T W R F`.

## [2.1.0] — 2026-11-11

### Minor changes

- Show when the 5h and 7d limits reset. New settings `resets` (on/off) and `resets_format` (`clock` or `countdown`). Clock shows the 5h slot as `↻HH:MM` (for example `↻22:40`) and the 7d slot as day code plus 24h hour (for example `↻F14`), with day codes M T W R F SA SU. Countdown shows `↻2h13m` or `↻4d6h`. A state glyph marks the toggle: `⊟◂` when the times are shown (click hides them), `⊞◂` when they are hidden (click shows them). `resets` is a new step in the fit ladder, so the times drop before anything else is cut.
- Toggle the reset times three ways: the `/statusline-resets` mod command (Claude Code 2.1.286 or later), the `ctrl+x r` keybinding, or Ctrl/Cmd+click on the 5h/7d slots (OSC 8 link). Each OS gets a URL handler for the click: a Windows registry entry plus the Windows Terminal `safeUriSchemes` setting, a macOS applet, and a Linux `xdg` handler. All three routes share `scripts/resets-toggle.{sh,ps1}`.
- The launcher accepts `-u|--url` and passes it to the installed `resets-toggle`.
- `install.{sh,ps1}` gained `--uninstall` and `-W|--no-wt-scheme` (skip the Windows Terminal scheme edit).
- CI runs `claude plugin test` and `claude plugin validate`.
- Upgrading from 2.0.0: `claude plugin update` brings the renderer and the command, but re-run the installer once to get the `ctrl+x r` key binding and the click handler. Use the installed version's installer, looked up in `installed_plugins.json`, not a glob over the plugin cache (which keeps 2.0.0 beside 2.1.0, so a glob runs the old installer):
  - bash: `bash "$(jq -r '.plugins["claude-statusline@claude-statusline"] | (map(select(.scope == "user")) + .)[0].installPath' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/installed_plugins.json")/scripts/install.sh"`
  - PowerShell 7 (pwsh; not Windows PowerShell 5.1): `$p = (Get-Content -Raw "$($env:CLAUDE_CONFIG_DIR ?? "$HOME\.claude")\plugins\installed_plugins.json" | ConvertFrom-Json).plugins.'claude-statusline@claude-statusline' | Sort-Object -Stable { $_.scope -ne 'user' } | Select-Object -First 1; pwsh -NoProfile -File (Join-Path $p.installPath 'scripts\install.ps1')`
- A custom `fit.ladder` is used as written and does not gain `resets`, which is first only in the default ladder. If your `statusline.json` sets `fit.ladder`, add `"resets"` at its front, or set `"resets": false`, so a narrow line drops the reset text before your other segments.
- `--uninstall` of the profile that holds the click handler moves the handler to another profile that still has it installed, instead of leaving that profile's links dead.

### Patch changes

- A click link without `&profile=` now always toggles `~/.claude`; it used to follow the `CLAUDE_CONFIG_DIR` of the environment the click handler ran in.
- The installers merge `statusLine` instead of replacing it, so a re-install keeps `refreshInterval` and keys such as `padding`.
- `install.ps1` stops with an error, and leaves no temp file, when it cannot replace a file held open by another program; it used to report success.
- The macOS click applet adds `/opt/homebrew/bin:/usr/local/bin` to its `PATH`, so a Homebrew `jq` is found.
- A Linux `--uninstall` also removes the `x-scheme-handler/claude-statusline` default from `mimeapps.list`.
- `resets-toggle.sh` warns when it cannot write `url-handler.log`, as the PowerShell twin does.

- PowerShell 7 turned ISO dates in JSON into `DateTime` values and rewrote them. The Fable cache, `install.ps1` and `resize-watch.ps1` now keep ISO dates verbatim.
- `install.ps1` now honours `--config-dir` and `--force`. It ignored both before.
- The installers write through a symlinked `settings.json` instead of replacing the link.
- The PowerShell renderer's model colour and bar gradient now match the Bash renderer.
- The Bash renderer's width count no longer depends on the locale: `cells()` counts bytes minus UTF-8 continuation bytes, so widths are right even when no UTF-8 locale can be switched on (the fit used to over-shrink there). Its strip loops now stop unless each pass shortens the string, so they always terminate. `LC_ALL` is no longer exported to child processes.

## [2.0.0] — 2026-10-21

### Breaking changes

- Renamed to `claude-statusline`: the plugin, the marketplace, and the repository `zautke/claude-statusline`. The install id is now `claude-statusline@claude-statusline`. Environment variables are now `CLAUDE_STATUSLINE_*` (were `BRAISENLY_STATUSLINE_*`).
- This is a Claude Code plugin only: no Codex, Copilot or Agent Plugins manifests ship.
- This repository is now the plugin's only source and its own marketplace. The copies in `zautke/braisenly-plugins` and dot-agents `profiles/` are retired. Installers and the resize watcher still treat commands under the old name as their own, so old installs migrate.

### Minor changes

- `statusLine.command` now points at a stable launcher in `<config-dir>/claude-statusline/`, which `install.{sh,ps1}` copies there. On every render the launcher runs the installed plugin version, so updates reach the status line without a settings edit. If the plugin is not installed, it prints `claude-statusline: not installed` and exits 0.
- Brought in `/drift-control` (command, scripts, Textual menu, tmux popup) from the marketplace copies. Its scripts find their siblings in their own directory instead of `~/.claude/scripts`. Rubric edits go to `~/.claude/state/drift/rubric.md`, which survives updates.
- Added `drift-control.ps1`, a PowerShell twin of `drift-control.sh` with the same arguments and output, so `/drift-control` runs on Windows without bash. Both twins gained `-n|--recent <N>`. The command runs the PowerShell twin on Windows and the bash twin elsewhere.
- Added `tests/test-statusline.ps1`, a PowerShell twin of `test-statusline.sh`. Both now test the exclusion ladder:
  - Each of the 16 steps must produce exactly its declared change.
  - Narrowing the window one column at a time must engage the steps in order: k steps at `L_k + margin` columns, k+1 one column narrower.
  - Every step must free at least one cell.

  Both twins also reject invalid segments, labels, widths and Fable intervals.
- Identity and regex constants live in `config/` (`identity.env`, `constants.{sh,ps1}`).

### Patch changes

- The fit budget is now `COLUMNS - 4 - fit.reserve` (was `- 3`). Claude Code draws the status line 2 cells in from each edge, so a row padded to `COLUMNS - 3` overflowed by one cell and was cut with an ellipsis. Found live on Claude Code 2.1.306, where a 52-column window shows 48 cells. The margin is the named constant `STATUS_LINE_AREA_HORIZONTAL_MARGIN_CELLS`.
- The PowerShell renderer now matches the Bash one. It honours `segments` (order and subset, including the `profile` segment), per-segment `labels` and `widths`, and `NO_COLOR`, and it validates the whole schema all-or-nothing. Before this, those settings had no effect on Windows. The Fable label now comes from `labels.fable`; `fable.model` only selects the usage limit.
- `tests/test-statusline.sh` used a fixed Fable `fetched_at` that had gone stale, so every Fable check saw `n/a`. It now writes a fresh timestamp.

## [1.1.0] — 2026-10-16

### Minor changes

- Fit the status line to the terminal on every render: the width comes from the Claude Code pty (falling back to `COLUMNS`), bars shrink by one shared ratio down to `fit.min_bar_cells`, then drop, then a 16-step exclusion ladder (`fit.ladder`) trims text until the line fits. Optional two-row aligned layout (`fit.rows: 2`). Percentages always take the bar's gradient colour; `thresholds` and `colors` are ignored. Optional resize watcher (`fit.resize_watch`) re-renders about two seconds after a pane resize by bumping a nonce on `statusLine.command`. The drift segment is retired; configs that still list it stay valid. Runs on Bash 3.2.

## [1.0.1] — 2026-09-22

### Patch changes

- Fix the Fable usage bar: stop retrying the usage endpoint on every render after a 429 (honor `Retry-After`), reclaim a refresh lock left by a killed refresh (including on Linux), and draw bars in whole cells so the fill is colored and has no gap before the track. The ctx and disk bars now default to 12 cells.

## [1.0.0] — 2026-09-20

- Initial release.

[Unreleased]: https://github.com/zautke/claude-statusline/compare/v3.7.8...HEAD
[3.7.8]: https://github.com/zautke/claude-statusline/releases/tag/v3.7.8
[3.7.7]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.7.6...claude-statusline@3.7.7
[3.7.6]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.7.5...claude-statusline@3.7.6
[3.7.5]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.7.4...claude-statusline@3.7.5
[3.7.4]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.7.3...claude-statusline@3.7.4
[3.7.3]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.7.2...claude-statusline@3.7.3
[3.7.2]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.7.1...claude-statusline@3.7.2
[3.7.1]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.7.0...claude-statusline@3.7.1
[3.7.0]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.6.4...claude-statusline@3.7.0
[3.6.4]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.6.3...claude-statusline@3.6.4
[3.6.3]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.6.2...claude-statusline@3.6.3
[3.6.2]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.6.1...claude-statusline@3.6.2
[3.6.1]: https://github.com/zautke/claude-statusline/compare/claude-statusline@3.6.0...claude-statusline@3.6.1
