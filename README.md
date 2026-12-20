# Claude Status Line

Claude Code plugin with configurable Bash and PowerShell status-line renderers, a configuration skill, a usage guard, the `/statusline-help` manual, and the `/drift-control` menu. This repository is the plugin's only source and its own marketplace.

## Install

```bash
claude plugin marketplace add zautke/claude-statusline
claude plugin install claude-statusline@claude-statusline
```

Then point the status line at the stable launcher. Run the installer of the installed version (the plugin cache keeps old versions side by side, so look its path up in `installed_plugins.json` rather than globbing the cache), or ask the `configure-statusline` skill to install it:

```bash
# macOS / Linux
bash "$(jq -r '.plugins["claude-statusline@claude-statusline"] | (map(select(.scope == "user")) + .)[0].installPath' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/installed_plugins.json")/scripts/install.sh"
```

```powershell
# Windows, PowerShell 7 (pwsh); Windows PowerShell 5.1 cannot parse ?? or Sort-Object -Stable
$p = (Get-Content -Raw "$($env:CLAUDE_CONFIG_DIR ?? "$HOME\.claude")\plugins\installed_plugins.json" | ConvertFrom-Json).plugins.'claude-statusline@claude-statusline' | Sort-Object -Stable { $_.scope -ne 'user' } | Select-Object -First 1
pwsh -NoProfile -File (Join-Path $p.installPath 'scripts\install.ps1')
```

Add installer flags after the command, for example `--uninstall`.

The installer copies a small launcher to `~/.claude/claude-statusline/` and sets `statusLine.command` to it. On each render the launcher reads `installed_plugins.json` and runs the installed version's renderer, so `claude plugin update` reaches the status line without another settings edit. If the plugin is not installed, the status line shows `claude-statusline: not installed`.

### Upgrading from 2.0.0

`claude plugin update` brings the new renderer and the `/statusline-resets` command, but not the `ctrl+x r` key binding or the click handler. Re-run the installer (the command above) once after updating to get them. If your `statusline.json` sets `fit.ladder`, add `"resets"` at the front of it, or set `"resets": false`; otherwise a narrow line drops other segments before the new reset text.

## Help

`/statusline-help` prints a man-page-style manual for the plugin, without starting a model turn: an index, then one topic per feature (`install`, `config`, `resets`, `guard`, `fable`, `drift`). Each page fits the terminal: it is wrapped to the terminal's width and cut to its height, and longer topics continue on numbered pages (`/statusline-help guard 2`). Needs Claude Code 2.1.345 or later.

## Configure

The `ctx` segment counts what Claude Code counts above the prompt: input, cache reads and writes, and the last response's output. It shows the count in K or M (`ctx 361.6K/1M (36%)`), the units the fit ladder is sized for.

Per-profile configuration lives at `${CLAUDE_CONFIG_DIR:-~/.claude}/statusline.json`. Start from `statusline.example.json`; omitting the file uses defaults. Segment order controls output order and omitted segments are hidden.

Fable usage is read from a machine-global cache. Refresh runs detached and uses `CLAUDE_CODE_OAUTH_TOKEN`, macOS Keychain service `Claude Code-credentials`, then the active profile's `.credentials.json`. Tokens are never cached or logged.

## Usage guard

Needs Claude Code 2.1.345 or later. The plugin's mod watches the subscription's rolling 5-hour usage and acts on it, on macOS and Windows alike (no shell or Python involved):

- **Usage in context.** Each prompt you type carries one line for the model, such as `5h 62% (resets 18:40, 2h05m left) · 7d 41%`. Nothing is added without a subscription or before the session's first response.
- **Pause.** When 5h usage reaches a `pause` rule, every tool call in every loop (the main agent, subagents, background and workflow agents) is refused with an instruction to stop and write a short progress report. A notice in the transcript and a line pinned under the prompt say so: `⏸ Usage guard: 5h usage 86% reached the 85% pause rule. Say you want to continue to resume.` If the main agent keeps calling tools, its turn is aborted on its third request.
- **Resume.** A small model reads each prompt you type while paused and judges, in natural language, whether it plainly means "go on despite the pause". It returns an intent and a confidence; only `continue` at or above `resume_confidence` (default 0.9) lifts the pause. "I've seen the pause, go ahead with the PR" or "resume" resumes; a question ("should I continue?"), a new task that does not acknowledge the pause ("run the tests"), hedged or conditional wording ("continue if it's cheap") and anything unclear do not. Every other prompt you type while paused, slash commands included, is held back and never sent, and you see the verdict and how to continue: `This prompt was not sent: it does not read as a clear go-ahead (other, confidence 0.92: New task that does not acknowledge the pause or say to resume.)`. Doubt keeps the pause. If the model cannot answer (an API error, a time-out after 10 seconds, a rate limit, an unreadable reply), the resume words decide instead: a prompt whose first word is `resume`, `continue` or `override`, with no question in its first sentence, so you are never locked out. On resume the model is told you resumed and follows your instruction. That rule and any lower one stay quiet until the 5h window resets; a higher `pause` rule can still fire. An agent's notification still reaches the model during a pause, so its report is not lost, but tools stay refused. Each judged prompt costs one small completion, billed to the session like any other request.
- **Notes.** A `note` rule adds its `message` to the model's context once usage passes it.

Configure it in `statusline.json`. Without the key the guard is on, with one rule: pause at 85%. A key the guard cannot read falls back to that default, never to off.

```json
"usage_guard": {"enabled": true, "inject": true,
  "rules": [{"at": 70, "action": "note", "message": "Prefer cheap steps."},
            {"at": 85, "action": "pause"}]}
```

| Key | Default | Meaning |
|---|---|---|
| `enabled` | `true` | `false` turns the guard off; read at each prompt, so it also lifts a pause in progress |
| `inject` | `true` | Add the usage line to each prompt |
| `rules[].at` | | 5h usage percentage, above 0 and up to 100 |
| `rules[].action` | | `note` or `pause` |
| `rules[].message` | | Text a `note` rule adds |
| `resume_model` | `"haiku"` | Model that judges a prompt typed during a pause (an alias or a full id) |
| `resume_confidence` | `0.9` | Least confidence, above 0 and up to 1, for a `continue` verdict to resume |
| `resume_words` | `["resume", "continue", "override"]` | Used only when the model gives no verdict: words that, first in a prompt, end a pause; single words of letters, any case |

## Reset times

Each 5h and 7d slot shows when its limit resets (clock values below are UTC; you see your local time):

```text
5h [██░░░░░░░░░░] (20%) ↻10:13p ● 7d [████░░░░░░░░] (30%) ↻M16|2:00a clock (default)
5h [██░░░░░░░░░░] (20%) ↻2h13m ● 7d [████░░░░░░░░] (30%) ↻4d6h       countdown
```

- `clock`: 5h as 12-hour local time, `↻h:MM` then `a` or `p` (`↻9:05a`, `↻10:13p`, midnight `↻12:00a`); 7d as day code, day of month and the same 12-hour time, `↻F20|2:00p`. Day codes: `M T W R F Sa Su` (Mon to Sun, `R` is Thursday). Reset times are rounded up to the next minute.
- `countdown`: `↻2h13m`, `↻42m`, `↻4d6h`. When the status line is claude-statusline's own, selecting it sets `statusLine.refreshInterval` to 60 if none is set, and leaving it removes a `refreshInterval` of exactly 60 (any other value is kept). With any other status line, set `refreshInterval` to 60 or less yourself.
- The `resets` fit-ladder step drops the reset text first when the line does not fit. It is first only in the default ladder: a custom `fit.ladder` is used as written, so add `"resets"` at its front (or set `"resets": false`).
- Config keys in `statusline.json`: `resets` (bool, default `true`) and `resets_format` (`clock` or `countdown`).

Four ways to toggle, all writing only those two keys:

| How | Does | Needs |
| --- | --- | --- |
| `/statusline-resets [toggle\|on\|off\|clock\|countdown\|status]` | Instant, no model turn | Claude Code 2.1.345 or later |
| `ctrl+x r` | Same as `/statusline-resets toggle`; bound by the installer in `keybindings.json` | Claude Code 2.1.345 or later |
| Click a `5h N%` or `7d N%` button in the band above the prompt | Toggles on/off; a plain click in fullscreen rendering (`/tui fullscreen`), Enter on a focused button elsewhere | Claude Code 2.1.345 or later; shown once the first usage figures arrive |
| Ctrl/Cmd+click on the `N%` inside the 5h or 7d parentheses | Toggles on/off | A terminal with hyperlink support and a registered handler (below); no link under tmux, WSL or `NO_COLOR`, or when the config dir is neither `~/.claude` nor `~/.claude-<name>` |

On older Claude Code, edit `statusline.json` or run `scripts/resets-toggle.sh` (`resets-toggle.ps1` on Windows) with `--get`, `--set on|off|toggle` or `--format clock|countdown`.

Click handler by OS (registered by the installer; the `claude-statusline://` URL is validated by full match and passed as a quoted argument, never interpolated into a shell command):

- **Windows**: a `HKCU\Software\Classes\claude-statusline` registry entry, and `claude-statusline` added to Windows Terminal `safeUriSchemes` (the installer prints the settings file it edited; `-W` / `--no-wt-scheme` skips it and prints the line to add yourself).
- **macOS**: a small applet, `~/Applications/claude-statusline-toggle.app`.
- **Linux**: `~/.local/share/applications/claude-statusline-toggle.desktop`, set as the `x-scheme-handler/claude-statusline` default through `xdg-mime` (skipped when `xdg-mime` is missing).
- **WSL and tmux**: no click; use the command or the key.

Remove all of it by running `bash scripts/install.sh --uninstall` (`pwsh -NoProfile -File scripts/install.ps1 --uninstall` on Windows) from the plugin directory, or by adding `--uninstall` to the install command under Install. It removes only what the installer added: the key binding, the click handler, our Windows Terminal `safeUriSchemes` entry (Windows only; kept if you pass `-W` to `--uninstall`, and kept while another profile's handler remains), the launcher directory, an owned `statusLine`, and the plugin entry. When another profile (`~/.claude` or `~/.claude-<name>`) still has the click handler installed, the handler moves to that profile instead of being removed.

## Checks

```bash
bash tests/test-package.sh
bash tests/test-launch.sh
bash tests/test-statusline.sh
bash tests/test-drift-control.sh
claude plugin validate . --strict
```

```powershell
pwsh -NoProfile -File tests/test-package.ps1
pwsh -NoProfile -File tests/test-launch.ps1
pwsh -NoProfile -File tests/test-statusline.ps1
pwsh -NoProfile -File tests/test-drift-control.ps1
```
