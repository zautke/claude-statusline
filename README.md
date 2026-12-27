<div align="center">

<img src="docs/assets/hero.png" alt="claude-statusline at full width, half screen, split pane and ring style" width="100%">

# claude-statusline

**A status line for Claude Code that fits any pane. As the terminal narrows it drops detail one step at a time, and the line never wraps or gets cut off.**

[![CI](https://github.com/zautke/claude-statusline/actions/workflows/ci.yml/badge.svg?branch=development)](https://github.com/zautke/claude-statusline/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/version-3.6.0-f0a030)
![Claude Code](https://img.shields.io/badge/Claude%20Code-%E2%89%A5%202.1.345-0e2a35)
![Platforms](https://img.shields.io/badge/macOS%20%C2%B7%20Linux%20%C2%B7%20Windows-supported-3a85cc)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

</div>

---

Most status lines are written for one terminal width. Shrink the pane, split it, or open Claude Code on a laptop, and the line wraps, gets truncated mid-word, or loses whatever happened to be at the end. claude-statusline measures the space it has on every render. It then works through a fixed sequence of reductions, about twenty steps, and stops at the first one that fits. The most useful numbers stay on screen longest.

It ships as a Claude Code plugin: matching renderers in Bash and PowerShell, a usage guard that pauses agents before you hit your 5-hour or weekly limit, reset times you can toggle with one click, a configuration skill and a built-in manual.

## Contents

- [Highlights](#highlights)
- [Progressive exclusion](#progressive-exclusion)
- [Segments](#segments)
- [Install](#install)
- [Configure](#configure)
- [Auto-compact](#auto-compact)
- [Reset times](#reset-times)
- [Usage guard](#usage-guard)
- [Compact guard](#compact-guard)
- [Fable usage](#fable-usage)
- [Built-in manual](#built-in-manual)
- [Uninstall](#uninstall)
- [Requirements](#requirements)
- [Development](#development)

## Highlights

- **Progressive exclusion fitting.** The line is re-fitted on every render: bars shrink in proportion to each other, then drop, then labels, units and whole segments go in a fixed order you can configure. Claude Code 2.1.326 and later re-run the status line when the terminal is resized, so the line re-fits within a couple of seconds.
- **Width read from the terminal itself.** The renderer asks the terminal Claude Code runs in for its current width, because the `COLUMNS` value Claude Code passes can be one render behind after a resize.
- **Live subscription limits.** The 5-hour and 7-day usage windows come from Claude Code's own `rate_limits` data, each with its reset time as a clock time or a countdown.
- **Weekly Fable usage.** The model-scoped Fable allowance, which Claude Code does not pass to status lines, is fetched in the background and cached for the whole machine.
- **Usage guard.** Before 5-hour or weekly usage runs out, it freezes every agent of every session, with no work lost, and resumes only when you clearly ask it to. A small model reads your prompt to decide.
- **One-click toggles.** Click the `5h N%` or `7d N%` button in the band above the prompt: a plain click, no Ctrl or Cmd. Or press `ctrl+x r`, or run `/statusline-resets`. None of these starts a model turn.
- **Colour that carries meaning.** Bars run a green-to-red heat gradient cell by cell. When the bars are dropped, the percentages take the colour of the bar's tip, so the warning stays visible.
- **Two-row layout.** Optionally, labels and bars go on one row and values on the row below, aligned in columns, so the bars stay visible in narrower panes.
- **Ring style (experimental).** Two-cell radial gauges instead of bars. They are dropped last.
- **Matching behaviour on every platform.** The Bash renderer runs on macOS's stock Bash 3.2 and on GNU/Linux. The PowerShell 7 renderer behaves the same on Windows. CI runs both.
- **Survives plugin updates.** A small launcher looks up the installed plugin version on every render, so `claude plugin update` reaches the status line without editing `settings.json`.
- **No secrets stored.** The OAuth token used for the Fable lookup is read at request time, sent in a header, and never cached or logged.

## Progressive exclusion

This is the reason the project exists. Every render follows the pipeline below and stops at the first stage whose output fits the width it has:

```mermaid
flowchart LR
    A["Full bars<br>one row, then two rows"] -- "too wide" --> B["Shrink all bars by the<br>same ratio, down to<br>min_bar_cells"]
    B -- "too wide" --> G["Shorten the words of<br>the compact label"]
    G -- "too wide" --> C["Ladder with bars kept<br>two-row layout only"]
    C -- "too wide" --> D["Drop bars<br>percentages keep<br>the heat colour"]
    D -- "too wide" --> E["Exclusion ladder<br>one step at a time,<br>re-measured each step"]
    E -- "nothing left" --> F["Floor"]
```

The two-row stages apply only when `fit.rows` is `2`: labels and bars go on the top row, values below, aligned in columns. Bars are drawn in eighths of a cell on a grey track, so a 3-cell bar still has 24 levels. The shrink stage uses a binary search to find the largest common ratio, so every bar keeps its proportions. A bar configured below `min_bar_cells` is exempt from that floor. With the ring style, the whole ladder is walked with the rings kept before they are dropped.

### The ladder

After the bars are gone (steps 1 to 3 are tried before that), these steps are applied one at a time, in this order. Each one saves a few cells:

| # | Step | What it removes |
|---|---|---|
| 1 | `compact_int` | The decimal in the `compact` label (`compact @ 367.0K` becomes `compact @ 367K`) |
| 2 | `compact_word` | Shortens the word before the count (`cpt @ 367K`) |
| 3 | `compact_no_count` | The token count in the `compact` label (`compact`) |
| 4 | `resets` | Reset times on the 5h and 7d slots |
| 5 | `disk_label` | The `disk` label |
| 6 | `compact_short` | Shortens the `compact` label to `cpt` |
| 7 | `ctx_int` | Decimals in the context count (`413.6K` becomes `414K`) |
| 8 | `no_parens` | Parentheses around percentages |
| 9 | `disk_int` | Decimals in free disk space (`47.9G` becomes `48G`) |
| 10 | `ctx_no_total` | The context window size (`/1M`) |
| 11 | `no_free` | The word `free` |
| 12 | `fable_short` | Shortens the Fable label to its first letter (`F`) |
| 13 | `disk_value` | The free disk space value |
| 14 | `ctx_no_used` | The context token count |
| 15 | `fable_label` | The Fable label |
| 16 | `fable_segment` | The whole Fable segment |
| 17 | `seven_label` | The `7d` label |
| 18 | `five_label` | The `5h` label |
| 19 | `ctx_label` | The `ctx` label |
| 20 | `compact_label` | The `compact` label; when the slot reads `(OFF)`, the whole slot |
| 21 | `compact_segment` | The whole compact segment |
| 22 | `seven_segment` | The whole 7d segment |
| 23 | `five_segment` | The whole 5h segment |

The order is configurable through `fit.ladder`. Leave out a step and the renderer never takes it.

### See it happen

This is the actual renderer output for one session at shrinking terminal widths. Colour is off here; in a terminal the bars and percentages are heat-coloured:

```text
235  Opus 5.6 ● …/dev/acme-api ● ctx ████▉░░░░░░░ 413.6K/1M (41%) ● compact @ 467.0K █▍░░░░░░░░░░ (11%) ● disk ███████████░ 37.0G free ● 5h ████▋░░░░░░░ (39%) 1:20a ● 7d ██████▉░░░░░ (57%) R24|12:00a ● Fable █▊░░░░░░░░░░ (15%)
195  Opus 5.6 ● …/dev/acme-api ● ctx ██▌░░░ 413.6K/1M (41%) ● compact @ 467.0K ▋░░░░░ (11%) ● disk █████▌ 37.0G free ● 5h ██▍░░░ (39%) 1:20a ● 7d ███▍░░ (57%) R24|12:00a ● Fable ▉░░░░░ (15%)
165  Opus 5.6 ● …/dev/acme-api ● ctx █▎░ 413.6K/1M (41%) ● compact ▍░░ (11%) ● disk ██▊ 37.0G free ● 5h █▏░ (39%) 1:20a ● 7d █▊░ (57%) R24|12:00a ● Fable ▌░░ (15%)
140  Opus 5.6 ● …/dev/acme-api ● ctx 413.6K/1M (41%) ● compact (11%) ● disk 37.0G free ● 5h (39%) 1:20a ● 7d (57%) R24|12:00a ● Fable (15%)
112  Opus 5.6 ● …/dev/acme-api ● ctx 413.6K/1M (41%) ● cpt (11%) ● 37.0G free ● 5h (39%) ● 7d (57%) ● Fable (15%)
100  Opus 5.6 ● …/dev/acme-api ● ctx 414K/1M 41% ● cpt 11% ● 37.0G free ● 5h 39% ● 7d 57% ● Fable 15%
 88  Opus 5.6 ● …/dev/acme-api ● ctx 414K 41% ● cpt 11% ● 37G ● 5h 39% ● 7d 57% ● F 15%
 78  Opus 5.6 ● …/dev/acme-api ● ctx 41% ● cpt 11% ● 5h 39% ● 7d 57% ● F 15%
 68  Opus 5.6 ● …/dev/acme-api ● ctx 41% ● cpt 11% ● 5h 39% ● 7d 57%
 58  Opus 5.6 ● …/dev/acme-api ● 41% ● cpt 11% ● 39% ● 57%
 48  Opus 5.6 ● …/dev/acme-api ● 41% ● 39% ● 57%
 40  Opus 5.6 ● …/dev/acme-api ● 41%
```

With `"fit": {"rows": 2}`, bars survive in a 112-column pane:

```text
Opus 5.6 ● …/dev/acme-api ● ctx ██░░░       ● compact ▌░░░░ ● disk ████▋ ● 5h ██░░░ ● 7d ██▉░░ ● Fable ▊░░░░
         ●                ● 413.6K/1M (41%) ● (11%)         ● 37.0G free ● (39%)    ● (57%)    ● (15%)
```

Fitting does not stop at a few fixed breakpoints. The line is measured again after every step, down to the cell, so it fills the space it has.

## Segments

| Segment | Shows | Source |
|---|---|---|
| `model` | Model display name | Claude Code stdin |
| `profile` | Profile name, from `CLAUDE_PROFILE` or a `~/.claude-<name>` config directory | Environment |
| `cwd` | Working directory, shortened to `…/parent/dir` past 30 characters | Environment |
| `context` | Context bar, tokens used and window size, percentage. Counts the same tokens Claude Code shows above the prompt: input, cache reads and writes, and the last response's output | Claude Code stdin |
| `compact` | Percentage left until auto-compact fires; the bar starts full and green, then shrinks and reddens. `(OFF)` when auto-compact is off. See [Auto-compact](#auto-compact) | Claude Code stdin and settings |
| `disk` | Root volume bar and free space | `df` |
| `tmp` | `/tmp` bar and free space, shown only when `/tmp` is a tmpfs | `df` |
| `five_hour` | 5-hour usage bar, percentage, reset time | `rate_limits.five_hour` |
| `seven_day` | 7-day usage bar, percentage, reset time | `rate_limits.seven_day` |
| `fable` | Weekly Fable usage bar and percentage | OAuth usage endpoint, cached |

The order of `segments` is the order on screen. A segment that is not listed is hidden.

## Install

**1. Add the marketplace and install the plugin.**

```bash
claude plugin marketplace add zautke/claude-statusline
claude plugin install claude-statusline@claude-statusline
```

**2. Point the status line at the launcher.** You can ask Claude: *"install my status line"*. The bundled `configure-statusline` skill runs the installer. Or run the installer of the installed version yourself. The plugin cache keeps old versions side by side, so take the path from `installed_plugins.json` instead of using a glob.

macOS / Linux:

```bash
bash "$(jq -r '.plugins["claude-statusline@claude-statusline"] | (map(select(.scope == "user")) + .)[0].installPath' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/installed_plugins.json")/scripts/install.sh"
```

Windows (PowerShell 7, `pwsh`; Windows PowerShell 5.1 cannot parse `??` or `Sort-Object -Stable`):

```powershell
$p = (Get-Content -Raw "$($env:CLAUDE_CONFIG_DIR ?? "$HOME\.claude")\plugins\installed_plugins.json" | ConvertFrom-Json).plugins.'claude-statusline@claude-statusline' | Sort-Object -Stable { $_.scope -ne 'user' } | Select-Object -First 1
pwsh -NoProfile -File (Join-Path $p.installPath 'scripts\install.ps1')
```

The installer:

- copies a small launcher to `~/.claude/claude-statusline/` and sets `statusLine.command` to it;
- binds `ctrl+x r` in `keybindings.json` to toggle reset times;
- registers the `claude-statusline://` click handler for your OS (see [Reset times](#reset-times));
- enables the plugin for the active profile.

It works on the active profile only (`$CLAUDE_CONFIG_DIR`, default `~/.claude`). It will not overwrite a `statusLine` from another tool unless you pass `--force` (`-Force` on Windows). If the plugin is later removed, the status line shows `claude-statusline: not installed`; it does not fail silently.

> **Upgrading from 2.0.0?** `claude plugin update` brings the new renderer, but not the key binding or the click handler. Re-run the installer once.

## Configure

The settings live in one JSON file per profile: `${CLAUDE_CONFIG_DIR:-~/.claude}/statusline.json`. Without it, the defaults apply. Start from [`statusline.example.json`](statusline.example.json), or tell Claude what you want, for example *"make my status bars shorter"*, *"fit my split pane"* or *"show a countdown to my 5h reset"*. The `configure-statusline` skill edits the file for you, validates it, and leaves the keys you did not mention alone.

```json
{
  "segments": ["model", "profile", "cwd", "context", "compact", "disk", "tmp", "five_hour", "seven_day", "fable"],
  "labels":   {"five_hour": "5h", "seven_day": "7d", "fable": "Fable"},
  "widths":   {"context": 12, "compact": 12, "disk": 12, "tmp": 15, "five_hour": 12, "seven_day": 12, "fable": 12},
  "resets": true,
  "resets_format": "clock",
  "displayCompactionWhenAutoIsOff": true,
  "fit": {"reserve": 0, "min_bar_cells": 3, "rows": 1},
  "fable": {"model": "Fable", "refresh_seconds": 600, "max_stale_seconds": 86400},
  "usage_guard": {"enabled": true, "inject": true,
                  "rules": [{"at": 70, "action": "note", "message": "5h usage is high: prefer cheap steps."},
                            {"at": 85, "action": "pause"}, {"at": 95, "action": "pause"},
                            {"at": 96, "window": "7d", "action": "pause"}, {"at": 98, "window": "7d", "action": "pause"}]}
}
```

| Key | Default | Meaning |
|---|---|---|
| `segments` | all ten | Which segments to show, in order. Each name at most once |
| `labels` | `ctx`, `compact @ 367.0K`, `disk`, `/tmp`, `5h`, `7d`, `Fable` | Label text for each segment. One for `compact` replaces the text that names the token count |
| `widths` | `12` (`tmp`: `15`) | Full bar length in cells, 1–128 |
| `style` | `"bar"` | `"bar"` or `"ring"` |
| `ring.mode` | `"auto"` | `"color"`: the two-cell ring with a grey track in Windows Terminal, needs `lab/radial/fonts/StatuslineRingsWin.ttf` installed and `Statusline Rings Win` added to the profile's `font.face` list, e.g. `"VictorMono Nerd Font Mono, Statusline Rings Win"`. `"slice8"`: Nerd Font pie, one cell, 9 steps. `"unicode"`: `○◔◑◕●`, any font. `"lab5"`: two-cell ring with a grey track, needs the font in `lab/radial/`; use `color` in Windows Terminal. `"auto"`: in Windows Terminal `color` when the profile lists its font, else `slice8` with a Nerd Font; otherwise `unicode` on Windows and `lab5` elsewhere |
| `ring.grey` | `76` | Grey of the `lab5` track, 0–255; `color` has 76 built into its font |
| `resets` | `true` | Show reset times on the 5h and 7d slots; per slot: `{"five_hour": true, "seven_day": false}` |
| `resets_format` | `"clock"` | `"clock"` (`10:40p`, `F20\|2:00p`) or `"countdown"` (`2h13m`, `4d6h`) |
| `displayCompactionWhenAutoIsOff` | `true` | `false` hides the `compact` segment while auto-compact is off, instead of showing `(OFF)` |
| `fit.rows` | `1` | `2` allows the two-row layout |
| `fit.reserve` | `0` | Cells to leave free at the right edge, 0–200 |
| `fit.min_bar_cells` | `3` | Bars are not shrunk below this many cells. A cell shows eighths, so 3 cells have 24 levels |
| `fit.ladder` | as in the table above | The ladder steps, in order. An unknown step name makes the file invalid |
| `fable.model` | `"Fable"` | Prefix of the model name in the weekly-scoped limit to show |
| `fable.refresh_seconds` | `600` | How often to refresh in the background (at least 60) |
| `fable.max_stale_seconds` | `86400` | After this many seconds without a successful refresh, show `n/a` (at least 60) |
| `usage_guard` | pause at 85% and 95% of 5h, 96% and 98% of 7d | See [Usage guard](#usage-guard) |
| `compact_guard` | pause at 7% left | See [Compact guard](#compact-guard) |

The file is validated on every render. If it is invalid, the renderer uses the defaults rather than drawing a broken line.

## Auto-compact

The `ctx` segment measures the model's full context window. The `compact` segment counts down to auto-compact: its number is the percentage left, the same as Claude Code's own `N% until auto-compact`, and reaches 0% as compaction fires. Its bar or ring drains with the number: full and green at 100%, then the used part turns grey, clockwise from the top of the ring or from the right end of the bar, while the remaining part shrinks and changes from green to red.

The label names the token count where compaction fires, for example `compact @ 367.0K`, and narrows in five steps down to `cpt`. The count is Claude Code's own, which the plugin's mod passes to the status line; it is read again after every response and before every prompt. Until there is one (or on Claude Code older than 2.1.345) the label is `compact` and only the percentage is worked out: the renderer recovers the auto-compact window from the whole percentage Claude Code sends, and takes the point 33K tokens below it. It follows `/autocompact`, `--autocompact` and `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE`. The 33K was measured on Claude Code 2.1.354.

The segment reads `(OFF)` when Claude Code reports auto-compact off for the session, wherever that was set. Until the plugin has that report, it reads `(OFF)` when `DISABLE_AUTO_COMPACT` or `DISABLE_COMPACT` is set, or when `autoCompactEnabled` is `false` in the project's `.claude/settings.local.json`, its `.claude/settings.json` or your user settings; the first file that has the key decides. The `/config` toggle writes to your user settings. Managed settings and `--settings` are known only from the report.

If your `statusline.json` has its own `segments` or `fit.ladder`, add `compact` and its ladder steps to them; without `compact_int`, `compact_no_count` and `compact_word` the label stays long.

## Reset times

Each 5h and 7d slot shows when its window resets. The clock values below are in UTC; on your machine they are in local time.

```text
5h ██▍░░░░░░░░░ (20%) 10:13p ● 7d ███▋░░░░░░░░ (30%) M16|2:00a     clock (default)
5h ██▍░░░░░░░░░ (20%) 2h13m ● 7d ███▋░░░░░░░░ (30%) 4d6h          countdown
```

- **clock**: 5h as 12-hour local time, `10:13p` (hour without a leading zero, then `a` or `p`; midnight is `12:00a`, noon `12:00p`). 7d as day code, day of month and time, for example `F20|2:00p`. Day codes are `M T W R F Sa Su`, where `R` is Thursday. Times are rounded up to the next minute.
- **countdown**: `2h13m`, `42m`, `4d6h`. Choosing countdown sets `statusLine.refreshInterval` to 60 if none is set, so the countdown keeps ticking while Claude Code is idle. Switching back removes it only if it is still exactly 60.

The two slots are independent: `"resets": {"five_hour": true, "seven_day": false}` shows only the 5h time, and `true` or `false` sets both. There are four ways to toggle. All of them change only `resets` and `resets_format`:

| How | Does | Needs |
|---|---|---|
| `/statusline-resets [5h\|7d] [toggle\|on\|off]`, or `clock`, `countdown`, `status` | One slot, or both without `5h`/`7d`. Takes effect immediately, without a model turn | Claude Code 2.1.345 or later |
| `ctrl+x r` | Same as `/statusline-resets toggle`: hides both if either shows, else shows both | Claude Code 2.1.345 or later |
| Click `5h N%` or `7d N%` in the band above the prompt | Turns that slot's time on or off. Just click, no Ctrl or Cmd (outside fullscreen rendering: Enter on a focused button) | Claude Code 2.1.345 or later |
| The underlined `N%` in the 5h or 7d slot itself | Same. This one is a link, and Claude Code opens links only with Ctrl (Cmd on macOS) held | A terminal with hyperlink support (OSC 8) and the registered handler |

The click handler the installer registers depends on the OS:

- **macOS**: an applet, `~/Applications/claude-statusline-toggle.app`.
- **Windows**: an `HKCU\Software\Classes\claude-statusline` registry entry, and `claude-statusline` added to Windows Terminal's `safeUriSchemes`. Pass `-W` / `--no-wt-scheme` to skip the Windows Terminal edit; the installer then prints the line to add yourself.
- **Linux**: an `x-scheme-handler/claude-statusline` desktop entry, registered through `xdg-mime`.
- **tmux, WSL, `NO_COLOR`**: no link is drawn. Use the band, the command or the key.

Before a `claude-statusline://` URL reaches the handler, the whole URL is checked against the expected pattern. It is then passed as a quoted argument and never inserted into a shell command.

On Claude Code older than 2.1.345, edit `statusline.json` or run `scripts/resets-toggle.sh` (`resets-toggle.ps1` on Windows) with `--get`, `--set on|off|toggle` (`--slot 5h|7d` for one slot) or `--format clock|countdown`.

## Usage guard

Hitting the 5-hour or the weekly limit halfway through a task kills every agent at once and leaves the work half done. The usage guard stops all work before that happens, without losing any. It is built into the plugin's mod and works the same on macOS and Windows. It needs Claude Code 2.1.345 or later.

- **The model sees its usage.** Each prompt you type carries one line of context, for example `5h 62% (resets 18:40, 2h05m left) · 7d 41%`. This starts after the session's first response, and only on a subscription.
- **Notes.** A `note` rule adds its message to the model's context once usage passes its threshold.
- **Pause.** At a `pause` rule, no further model request is sent: not by the main agent, subagents, or background and workflow agents. Each agent freezes where it stands, with everything it knows, and goes on from there later. Tools already started finish, and their results wait. A notice is shown in the transcript and pinned under the prompt:
  `⏸ Usage guard: 7d usage 96% reached the 96% pause rule. Say you want to continue to resume.`
- **All sessions at once.** Claude Code tells a session only what its own last response reported, so an idle session can be hours behind. The mod keeps the newest reading of all sessions in `claude-statusline/usage.json` in the Claude config directory. Every session checks it before each request, so all of them stop, and the `5h` and `7d` slots and buttons show it too. Another computer's use is seen with the next response here, and a session that has just started sends one request before it knows any figure.
- **Resume when you say so.** While paused, a small model (`haiku` by default) reads each prompt you type and decides whether you want work to go on. You need not mention the pause, and anything else in the message is fine.
  - Resumes: *"continue"*, *"go ahead with the PR"*, *"continue, and fix the tests before you merge"*, *"do it"*.
  - Held back: a question (*"should I continue?"*), a task on its own (*"run the tests"*), since you may not have seen the pause, and *"not yet"* or *"continue tomorrow"*.

  A prompt that is held back is never sent to the model. Instead you see why, for example: `This prompt was not sent: it does not read as a clear go-ahead (…)`.
- **You are never locked out.** If the model cannot answer (an API error, a 10-second time-out, a rate limit, or an unreadable reply), the fallback is a prompt whose first word is `resume`, `continue` or `override`. Notifications from agents still get through during a pause, so their reports are not lost.

Your go-ahead counts for the session you give it in and for the window that paused it: that rule, and any lower one, stays quiet until the window resets. A higher rule, or one of the other window, still fires. Without a person to ask (`claude -p`), work waits until the window resets. Each prompt judged during a pause costs one small completion.

**Why these numbers.** After a pause only the requests already in flight still spend. Of 14,857 measured requests 99% ended within 67 seconds, and the fastest burn seen, ten agents in five sessions, was 2.2 points of the 5-hour window a minute and about an eighth of that on the weekly one. That is about 2.5 points of 5h and 0.3 points of 7d after the pause. So 96% is safe for 7d, but close for 5h: keep the first 5h stop lower, and lower still on a small plan.

| Key | Default | Meaning |
|---|---|---|
| `enabled` | `true` | `false` turns the guard off, and also lifts a pause in progress |
| `inject` | `true` | Add the usage line to each prompt |
| `rules[].at` | | Usage percentage of the window, above 0 and up to 100 |
| `rules[].window` | `"5h"` | `5h` or `7d` |
| `rules[].action` | | `note` or `pause` |
| `rules[].message` | | Text for a `note` rule |
| `resume_model` | `"haiku"` | The model that judges prompts during a pause: an alias or a full model ID |
| `resume_words` | `["resume", "continue", "override"]` | Fallback words, used only when the model gives no verdict |

Without a `usage_guard` key, the guard is on and pauses at 85% and 95% of 5h, and at 96% and 98% of 7d. Rules that name no `7d` window keep the two 7d pauses; an empty list means no rules at all. The model-scoped weekly limit (the `fable` slot) is not guarded: Claude Code does not report it to mods. If the key cannot be read, the guard uses that default; it never turns itself off.

## Compact guard

Auto-compact replaces the conversation with a summary, often in the middle of a task. The compact guard acts just before that. Its rules look at the percentage left until auto-compact, the number in the `compact` segment. By default it pauses at 7%.

```json
"compact_guard": {"enabled": true, "rules": [
  {"at": 20, "action": "directive", "message": "Write the handoff before going on."},
  {"at": 10, "action": "script", "run": ["uv", "run", "~/bin/save_session.py"]},
  {"at": 7, "action": "pause"}]}
```

| Action | What happens |
|---|---|
| `pause` | Every tool call in every agent is refused, each agent is told to report and stop, and only a clear go-ahead resumes. `/compact`, `/clear` and `/autocompact` still run, and the freeze ends once there is room again |
| `directive` | `message` reaches the main agent after its next tool call, or with your next prompt. Work goes on |
| `script` | `run` (a program path, or a list with its arguments; no shell) starts with JSON on standard input: `event`, `at`, `percent_left`, `tokens`, `threshold`, `session_id`. Work goes on, and a failure is shown |

- Each rule fires once, and again after the context had room in between.
- One large tool result can jump past the pause rule straight to auto-compact. That compaction is then skipped and work freezes instead; after your go-ahead it runs.
- `resume_model` and `resume_words` are read from `usage_guard`. `"enabled": false` turns the guard off. If the key cannot be read, the default applies.
- It watches the main conversation, not the subagents' own contexts, and does nothing while auto-compact is off. A resumed session is watched from its first response. It needs Claude Code 2.1.345 or later.

## Fable usage

Claude Code's status-line input includes the plan-wide 5-hour and 7-day windows, but not the model-scoped weekly Fable allowance. claude-statusline gets that figure from the same OAuth usage endpoint other usage tools use (see [`docs/fable-usage-evidence.md`](docs/fable-usage-evidence.md)):

- The request runs **in the background**, so it never delays a render. It sits behind a lock and backs off on failure, including honouring `Retry-After`.
- The result is **cached for the whole machine**, so several sessions and profiles share one request every `refresh_seconds`.
- The token is looked up in order: `CLAUDE_CODE_OAUTH_TOKEN`, then the macOS Keychain item `Claude Code-credentials`, then the active profile's `.credentials.json`. It is used only for the request, and is **never cached or logged**.
- After `max_stale_seconds` without fresh data, the segment shows `n/a` rather than an old figure.

## Built-in manual

```text
/statusline-help [topic] [page]
```

The manual opens instantly without a model turn, and is shown only to you, never to the model. Topics: `install`, `config`, `resets`, `guard`, `fable`. Each page is wrapped to the terminal's width and cut to its height, and longer topics continue on numbered pages (`/statusline-help guard 2`).

## Uninstall

```bash
bash scripts/install.sh --uninstall                       # macOS / Linux, from the plugin directory
pwsh -NoProfile -File scripts/install.ps1 --uninstall     # Windows
```

Uninstall removes only what the installer added: the key binding, the click handler, the Windows Terminal scheme entry, the launcher, a `statusLine` the plugin owns, and the plugin entry. If another profile still uses the click handler, the handler is moved to that profile instead of being deleted.

## Requirements

| | |
|---|---|
| Claude Code | 2.1.345 or later for the usage guard, `/statusline-help` and `/statusline-resets`. The status line alone works on earlier versions; re-fitting on resize needs 2.1.326 or later, and the `compact` segment 2.1.336 or later |
| macOS / Linux | `bash` (3.2 or later, so the stock macOS Bash works) and `jq`. The Fable segment also needs `curl` |
| Windows | PowerShell 7 (`pwsh`) |
| Fonts | Any monospace font with block elements. The ring style needs a Nerd Font for `slice8` or a font from `lab/radial/fonts/`: Lab5 for `lab5`, Win for `color` |

## Development

This repository is the plugin's only source, and it is also its own marketplace.

```text
.claude-plugin/   plugin.json and marketplace.json
scripts/          renderers (statusline-command.sh / .ps1), launcher, installer, resets toggle
hooks/            mod: usage guard (usage-guard.js), compact guard, /statusline-help, /statusline-resets
skills/           configure-statusline
config/           shared identity and constants for both renderers
tests/            shell, PowerShell and mod test suites
lab/radial/       ring-style experiments, fonts and evidence images
```

Run the checks:

```bash
bash tests/test-package.sh && bash tests/test-launch.sh && bash tests/test-statusline.sh
python3 tests/test_compact.py   # either renderer, picked by OS
python3 tests/resume_intent_eval.py   # asks the real model; run after changing the resume check
claude plugin validate . --strict
```

```powershell
pwsh -NoProfile -File tests/test-package.ps1
pwsh -NoProfile -File tests/test-launch.ps1
pwsh -NoProfile -File tests/test-statusline.ps1
```

CI runs the Bash suites on Ubuntu (GNU coreutils) and on macOS (BSD tools and `/bin/bash` 3.2). It runs the PowerShell suites on Windows, and checks the plugin with `claude plugin validate` and `claude plugin test`. The release history is in [`CHANGELOG.md`](CHANGELOG.md).

## License

[MIT](LICENSE) © Luke Zautke
