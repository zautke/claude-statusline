---
name: configure-statusline
description: Configures, previews, resets, installs, or uninstalls the claude-statusline Claude Code status line, including segment order, visibility, labels, indicator lengths, terminal fitting, and the 5h/7d reset times (on/off, clock or countdown, the /statusline-resets command, the ctrl+x r key, click to toggle). Use for requests such as "make my Claude status bars shorter", "show Fable usage", "make the status line fit my split pane", "show reset times", "hide the reset times", or "show a countdown to when my 5h limit resets".
compatibility: Requires bash and jq; Fable refresh additionally requires curl and Claude Code OAuth credentials.
---

# Configure Claude Code Status Line

Operate on the active profile only: `${CLAUDE_CONFIG_DIR:-$HOME/.claude}`. Preserve unrelated settings and refuse to replace a non-claude-statusline `statusLine.command` unless user explicitly requests force.

## Install

1. Resolve this skill's plugin root by walking up from `skills/configure-statusline`.
2. Run the installer from that root: `bash <plugin-root>/scripts/install.sh` on macOS/Linux, `pwsh -NoProfile -File <plugin-root>/scripts/install.ps1` on Windows. Pass `--force` / `-Force` only when the user explicitly asks to replace a non-claude-statusline command.
3. The installer copies the stable launcher to `<config-dir>/claude-statusline/` and points `statusLine` at it. The launcher finds the installed plugin version on every render, so plugin updates need no settings edit. It also enables `claude-statusline@claude-statusline`.
4. Commands pointing at a `claude-statusline` or legacy `braisenly-statusline` clone or plugin cache path, or legacy `bash ~/.claude/statusline-dispatcher.sh` are claude-statusline-owned and safe to migrate.
5. Do not copy renderer scripts outside the plugin; only the launcher lives outside it.
6. Upgrading from 2.0.0: `claude plugin update` does not add the `ctrl+x r` binding or the click handler; re-run the installer once. When running it outside this skill, take the path from `installed_plugins.json`, never a glob over the plugin cache (old versions stay there side by side): bash `bash "$(jq -r '.plugins["claude-statusline@claude-statusline"] | (map(select(.scope == "user")) + .)[0].installPath' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/installed_plugins.json")/scripts/install.sh"`; PowerShell 7 (pwsh; not Windows PowerShell 5.1) `$p = (Get-Content -Raw "$($env:CLAUDE_CONFIG_DIR ?? "$HOME\.claude")\plugins\installed_plugins.json" | ConvertFrom-Json).plugins.'claude-statusline@claude-statusline' | Sort-Object -Stable { $_.scope -ne 'user' } | Select-Object -First 1; pwsh -NoProfile -File (Join-Path $p.installPath 'scripts\install.ps1')`.

## Configure

Edit `statusline.json` atomically. Start from `statusline.example.json` when absent. Apply only requested fields.

- `segments`: unique ordered subset of `model`, `profile`, `cwd`, `context`, `compact`, `disk`, `tmp`, `five_hour`, `seven_day`, `fable`. Omission hides a segment.
- `labels`: string labels keyed by segment.
- `widths`: integer indicator lengths from 1 through 128.
- `fit`: `rows` (1 or 2, default 1), `reserve` cells (0 through 200) held back from the `COLUMNS` budget, `min_bar_cells` (1 through 128), `ladder` (ordered subset of the exclusion steps below). Fit order at every render with `rows: 1`: full bars; bars shrink uniformly down to the floor (default 3 cells, drawn in eighths); the `compact` label shortens (`compact_int`, `compact_word`, `compact_no_count`); bars drop and percentages take the bar heat colour; ladder steps apply one at a time until the line fits; then the floor. With `rows: 2` a second aligned row (labels and bars above, values below) is tried before any shrinking, and the ladder first runs with bars kept at the largest size that fits before bars drop. Rows are space-padded to the budget once any fitting engages.
- Ladder steps, default order: `compact_int`, `compact_word`, `compact_no_count`, `resets`, `disk_label`, `compact_short`, `ctx_int`, `no_parens`, `disk_int`, `ctx_no_total`, `no_free`, `fable_short`, `disk_value`, `ctx_no_used`, `fable_label`, `fable_segment`, `seven_label`, `five_label`, `ctx_label`, `compact_label`, `compact_segment`, `seven_segment`, `five_segment`. Unknown names reject the config.
- `indicator`: `{"enabled": true, "done_seconds": 3}`, the default. The status dot after the last segment: grey at rest, red while a mutating action is pending (reset-time click, `/statusline-resets` or its chord, terminal resize), green for `done_seconds` (1 to 3600) once it completes. It stands 10 cells apart, narrows to 4 before any bar shrinks and to 0 only before a segment would be dropped, and is never dropped itself. Its own glyph needs `lab/radial/fonts/StatuslineDot.ttf` (macOS, Linux) or the current `StatuslineRingsWin.ttf` (Windows); otherwise `⬤` is drawn.
- `compact_guard`: `{"enabled": true, "rules": [{"at": 7, "action": "pause"}]}`, the default. `at` is the percentage left until auto-compact. Actions: `pause` (freeze as `usage_guard` does), `directive` (`message` goes to the main agent) and `script` (`run`: a program path or an argument list, no shell, JSON on stdin). Details: `/statusline-help compact`.
- `labels.compact`: replaces the default text, which names the token count where auto-compact fires (`compact @ 367.0K`) and narrows in five steps.
- `displayCompactionWhenAutoIsOff`: boolean, default `true`. The `compact` segment (percentage left until auto-compact fires) reads `(OFF)` while Claude Code's auto-compact is off; `false` hides it then. It never affects the segment while auto-compact is on, and it does not turn auto-compact itself on or off.
- Percentages always take the gradient colour of their bar tip. `thresholds` and `colors` from older configs are ignored; remove them when touching the file.
- `fable`: model display name, refresh interval of at least 60 seconds, and maximum stale interval of at least 60 seconds.
- `resets`: boolean, default `true`, or one boolean per slot, `{"five_hour": true, "seven_day": false}` (a missing key means shown). Shows when the 5h and 7d limits reset, after each slot's `(pct%)`. `false` hides the reset text.
- `resets_format`: `clock` (default) or `countdown`, case-sensitive. Any other value rejects the config.
- `style`: `bar` (default) or `ring`, case-sensitive. `ring` draws every indicator as a fixed-width ring glyph in the heat colour instead of a bar. Rings never shrink: the fit walks the whole ladder with rings on before it drops them.
- `ring`: object with `mode` and `grey`; any other value of either rejects the config.
  - `mode` `slice8`: Nerd Fonts pie (`md-circle_slice_1..8`, empty circle at 0 %), 9 steps, 1 cell. Needs a Nerd Font v3 in the terminal, e.g. `VictorMono Nerd Font Mono` or `Cascadia Code NF`; without one each ring shows as a replacement box.
  - `mode` `unicode`: `○◔◑◕●`, 5 steps, 1 cell, works with ordinary fonts such as Cascadia Mono.
  - `mode` `color`: the same ring as `lab5` for Windows Terminal, 101 steps, 2 cells, grey track and heat colour baked into the font. Needs `lab/radial/fonts/StatuslineRingsWin.ttf` installed (per user is enough) and `Statusline Rings Win` in the profile's `font.face` list, e.g. `VictorMono Nerd Font Mono, Statusline Rings Win`; no restart. `NO_COLOR` gets the `unicode` ring. Not for iTerm2.
  - `mode` `lab5`: 101-step ring with a grey track, 2 cells. Needs the laboratory font `Statusline Rings Lab5` (`lab/radial/fonts/StatuslineRingsLab5.ttf`) installed and listed in the terminal's font list. Windows Terminal colours it wrongly (left half grey, right half heat colour, at every percentage), so use `color` there.
  - `mode` `auto` (default): on Windows, inside Windows Terminal `color` when the profile's `font.face` (or the profile defaults') lists `Statusline Rings Win`, else `slice8` when it names a Nerd Font, otherwise `unicode`; outside Windows Terminal `unicode`. On macOS and Linux `lab5`, or `unicode` inside Windows Terminal (WSL).
  - `grey`: integer 0 through 255, default 76, the grey of `lab5`'s empty track.
  - In `slice8` and `unicode` only 0 % shows the empty glyph and only 100 % the full one.

Report an exact validation error before changing invalid input. Keep existing values not mentioned by user.

## Reset times

Each 5h and 7d slot can show when its limit resets, from the `rate_limits.*.resets_at` the status line receives; a window that is absent shows nothing. The time is rounded up to the next whole minute, in the local time zone.

- `clock` (default): 5h shows `10:40p` (12-hour `h:MM` then `a` or `p`; midnight `12:00a`); 7d shows `F20|2:00p` (day code, day of month, then the same 12-hour time). Day codes: `M` Mon, `T` Tue, `W` Wed, `R` Thu, `F` Fri, `Sa` Sat, `Su` Sun.
- `countdown`: `2h13m`, under an hour `42m`, a day or more `4d6h`.
- Ladder: `resets` is the first default step, so a narrow line drops the reset text from both slots before anything else. A custom `fit.ladder` is used as written. Whenever you touch a `statusline.json` whose `fit.ladder` lacks `resets`, offer the user the choice: add `"resets"` at the front of the ladder, or set `"resets": false`. Do not add it without asking.

Four ways to toggle, all rewriting only `resets` / `resets_format` in `statusline.json` (other keys are kept, a missing file is created, an invalid one is refused untouched):

1. `/statusline-resets [5h|7d] [toggle|on|off]`, or `clock`, `countdown`, `status`: answers instantly, no model turn; no argument toggles both slots, `5h` or `7d` only that one. Needs Claude Code 2.1.286 or later.
2. `ctrl+x r`: installed by the installer into `keybindings.json` (`Chat` context). Same requirement. A chord already bound to something else is left alone with a warning.
3. The band above the prompt: `5h N%` and `7d N%` buttons drawn by the plugin's mod once usage figures arrive; a plain click toggles that slot in fullscreen rendering (`/tui fullscreen`), Enter on a focused button elsewhere. Needs Claude Code 2.1.345 or later.
4. The `N%` inside the 5h or 7d parentheses is a link that toggles that slot. Tell the user to just click the band buttons (3) instead: Claude Code opens links only with Ctrl (Cmd on macOS) held and refuses buttons in the status line. The link needs a terminal with hyperlink support; no link is drawn under tmux, WSL or `NO_COLOR`, or when the config dir is neither `~/.claude` nor `~/.claude-<name>`, and it works only after the installer registered the `claude-statusline://` handler. On Windows the installer adds `claude-statusline` to Windows Terminal's `safeUriSchemes` (it prints the file it edited); `-W` / `--no-wt-scheme` skips that and prints the line to add by hand.

On older clients, or when none of the four works, edit `statusline.json` directly or run `scripts/resets-toggle.sh` (`pwsh -NoProfile -File scripts/resets-toggle.ps1` on Windows) with `--get`, `--set on|off|toggle` (`--slot 5h|7d` for one slot), or `--format clock|countdown`; `--format` also turns reset times on.

Countdown only stays current if the status line refreshes. When the status line is claude-statusline's own, selecting `countdown` sets `statusLine.refreshInterval` to 60 when none is set, and leaving `countdown` removes a `refreshInterval` of exactly 60 (even one the user set); any other value is kept. When the status line is not ours, nothing in `settings.json` is touched, and the user must set `statusLine.refreshInterval` to 60 or less themselves. When a toggle actually changes `statusline.json` and the status line is ours, it also bumps the `# bsl-cols=` nonce so Claude Code redraws at once.

Uninstall: `bash <plugin-root>/scripts/install.sh --uninstall` (`pwsh -NoProfile -File <plugin-root>/scripts/install.ps1 --uninstall` on Windows; short form `-U`). It removes only what the installer added: the `ctrl+x r` entry, the click handler and its marker, our Windows Terminal `safeUriSchemes` entry (Windows only; kept if `-W` is passed to `--uninstall`, and kept while another profile's handler remains), the launcher directory, an owned `statusLine`, and the `enabledPlugins` entry. If another profile (`~/.claude` or `~/.claude-<name>`) still has the click handler installed, the handler moves to that profile's launcher instead of being removed.

## Terminal resize

Claude Code 2.1.326 and later re-runs the status line on terminal resize natively (debounced, ~1 s), so no watcher is needed and none is installed. The old `fit.resize_watch` setting and the `resize-watch` sidecar were removed in 2.4.0; a `resize_watch` key left in `statusline.json` is ignored. Treat the ` # bsl-cols=<n>` suffix as claude-statusline-owned when inspecting or migrating `statusLine.command` (the resets toggle still uses it to force an immediate redraw). For idle redraws (countdown timers), see the resets section on `statusLine.refreshInterval`.

## Preview and verify

Pipe representative Claude status JSON into `scripts/statusline-dispatcher.sh` with `CLAUDE_STATUSLINE_DISABLE_REFRESH=1`. Show rendered line. Then run `bash tests/test-statusline.sh`.

## Reset or uninstall

- Reset: remove only active profile's `statusline.json`; built-in defaults resume.
- Uninstall: run `install --uninstall` (see Reset times) rather than hand-editing; it removes the owned `statusLine`, the keybinding, the click handler, the launcher, and the plugin entry. Then remove active profile's `statusline.json`. Preserve every unrelated setting.
