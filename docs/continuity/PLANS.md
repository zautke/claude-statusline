# PLANS

## Goal

A Claude Code status line (bash + PowerShell) that fits any terminal width while keeping the most information possible, with a configurable segment set that downstream features can extend.

## Phases

| Phase | Status | Evidence |
|---|---|---|
| 1. Terminal width detection and COLUMNS-aware fit | done 2026-10-15 | PR #2, kb `research/statusline/...` |
| 2. Bars shrink to floor, then drop; heat-colored percentages | done 2026-10-15 | PR #2 |
| 3. 16-step exclusion ladder, atoms per segment, `fit.ladder` | done 2026-10-15 | PR #2 (commit 3fcf63c and after) |
| 4. Two-row stacked layout, opt-in `fit.rows: 2` | done 2026-10-15 | PR #2 (abd71b4, 62fb2aa) |
| 5. Resize watcher, opt-in `fit.resize_watch` | done 2026-10-15 | PR #2 (71fc132, f48fe1e) |
| 6. Bash 3.2 compatibility | done 2026-10-16 | PR #4 |
| 7. Release 1.1.0 in both repos, tags | done 2026-10-16 | PR #6, #7; braisenly-plugins PR #5; tags `braisenly-statusline@1.1.0` |
| 8. Port into braisenly-plugins mirror | done 2026-10-15, superseded 2026-10-21 | braisenly-plugins PR #5; removed by #6/#7 |
| 9. Coalesce: this repo is the only source and its own marketplace | done 2026-10-20 | PR #10 (`942fc99`) |
| 10. Rename to claude-statusline, Claude Code only | done 2026-10-20 | PR #10 (`1cc440b`); repo renamed |
| 11. Stable launcher; `/drift-control` import plus `.ps1` twin | done 2026-10-20 | PR #10 (`942fc99`, `49d4ea5`) |
| 12. Fit margin `COLUMNS-4`; pwsh parity; twin tests with the ladder map | done 2026-10-20 | PR #10 (`1c1b8b5`, `e39a69a`) |
| 13. Release 2.0.0, hosts on `main` | done 2026-10-21 | #11, tag `claude-statusline@2.0.0` |
| 14. Public release: professional README with animated width-shrink demo, all platforms, full config reference | in progress 2026-11-09 | branch `docs/public-readme` |
| 15. Simplify / de-over-engineer the codebase, behaviour-preserving | in progress 2026-11-09 | branch `refactor/simplify-codebase` |
| 16. Switch repo visibility to public | done 2026-11-25 | user decision; Actions restored |
| 17. Remove the resize watcher (upstream re-renders on resize) | done 2026-11-25 | PR #21, 2.4.0 |
| 18. Token count in decimal units, like Claude Code | done 2026-11-17; live-verified 2026-12-07/08 | PR #20; kb run ledger |

## Current facts

- Claude Code exports `COLUMNS`/`LINES` (v2.1.153+); the renderer reads the pty width directly first. Since Claude Code 2.1.326 a terminal resize re-runs the status line (anthropics/claude-code#107291; #76988 closed); the resize watcher was removed in 2.4.0.
- Tokens are shown in decimal units (1000), matching Claude Code's own counter and `/context`; disk sizes stay binary.
- Default is one row. `fit.rows: 2` stacks labels+bars over values with aligned separators; leading pad uses U+2800 because Claude Code trims leading whitespace per row.
- Versioning: plugins follow the external mandate, per kb addendum 2026-10-16: plain SemVer, tag `claude-statusline@X.Y.Z` (until 1.1.0, `braisenly-statusline@X.Y.Z`).
- Identity: `claude-statusline@claude-statusline`, marketplace in this repo (`source: "."`), Claude Code only. `config/identity.env` is the SSoT for scripts and tests.
- `statusLine` runs the installer-owned launcher `<config-dir>/claude-statusline/scripts/statusline-launch.{sh,ps1}`, which resolves the installed version from `installed_plugins.json` on every render.
- Claude Code shows the status line `COLUMNS - 4` cells wide (measured on 2.1.306); the budget is `COLUMNS - STATUS_LINE_AREA_HORIZONTAL_MARGIN_CELLS - fit.reserve`.

- Public-facing README must be generated from source truth; demo frames are real renderer output (`scripts/demo/render-demo.sh`), never hand-drawn.

## Non-goals

- Branch name on row 2 (natural next step, not requested).
- Ambiguous-width symbols (U+2600–27BF), zero-width joiners, emoji modifiers in width counting.
- Removing the drift tooling; only the statusline segment was retired. Drift now lives here.
- Codex, Copilot and Agent Plugins manifests (user decision 2026-10-20: Claude Code only).
- Wiring the drift hook in 2.0.0 (deferred by the user 2026-10-21; open in TASKS).

## Radial indicators (opened 2026-11-13, revised 2026-11-14)

| Phase | Status | Evidence |
|---|---|---|
| R1. Feasibility research and first design (single-glyph ring, no track) | done 2026-11-13; **superseded** by the track requirement | PR #17, `docs/superpowers/specs/2026-11-13-radial-indicators-design.md` |
| R2. Spike: foreground ring in iTerm2 and the real status line | done 2026-11-14 | kb ledger Part A |
| R3. Laboratory: neutral empty track + coloured fill, theme-independent | in progress; E-001…E-005 done, mechanism and grey rule confirmed on iTerm2, six themes | kb `projects/claude-statusline/laboratory/claude-statusline-radial-indicators-laboratory-ledger-append-only`; `lab/radial/` at `e56988c` |
| R3b. Live trial in the user's status line; cell-fitted ring with notches (E-008); gradient along the arc tried and rejected (E-009) | done 2026-11-15; user approved the solid-colour ring; shipped as experimental `style: ring` in 3.1.0 (PR #17); live on largo through the installed launcher since 2026-12-08 | `f6bc23f` on `feat/radial-indicators`; kb ledger L-001, E-008, E-009 |
| R4. Background discovery (E-006), cell-geometry input, Windows Terminal, ssh sessions, `NO_COLOR` form | not started | |
| R5. Revise design doc and plan from the ledger; build (`style: bar \| ring`, 202-glyph font, grey rule, installers, tests, README) | not started; the plan of 2026-11-14 (`756a397`) is stale | |
| R6. Agentic configuration skill packaged with the public release | not started; depends on R3–R4 | user goal 2026-11-14 |

Current facts: two codepoints per ring in two cells (remainder in neutral grey, arc in `heat_rgb`), no overlap, notches at arc start and tip; the font must match the terminal font's cell width; grey from the WCAG contrast-ratio formula at ratio 1.75 against the background; default style stays `bar`. Non-goals: pixel-graphics protocols; colour fonts (iTerm2 discards their colours); anything that depends on glyph draw order; a dithered gradient along the arc (rejected by the user 2026-11-15).
