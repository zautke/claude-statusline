#!/usr/bin/env pwsh
# PowerShell twin of tests/test-statusline.sh: the same cases against scripts/statusline-command.ps1.
param(
    [Alias('h')][switch]$Help
)

function Usage { 'Usage: test-statusline.ps1 [-h|--help]' }
if ($Help) { Usage; exit 0 }
$ErrorActionPreference = 'Stop'
# The status dot has its own test (test_indicator.py); these compare the line and the files without it.
$env:CLAUDE_STATUSLINE_NO_INDICATOR = '1'

$Root = Split-Path -Parent $PSScriptRoot
$Renderer = Join-Path $Root 'scripts/statusline-command.ps1'
. (Join-Path $Root 'config/constants.ps1')
$margin = $STATUS_LINE_AREA_HORIZONTAL_MARGIN_CELLS
$Tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("bsl-statusline-" + [guid]::NewGuid())
$HomeDir = Join-Path $Tmp 'home'; $ConfigDir = Join-Path $Tmp 'config'; $CacheDir = Join-Path $Tmp 'cache'
$Work = Join-Path $HomeDir 'work'; $Cfg = Join-Path $ConfigDir 'statusline.json'; $Fable = Join-Path $CacheDir 'claude-statusline/fable.json'
foreach ($d in $Work, $ConfigDir, (Split-Path -Parent $Fable)) { New-Item -ItemType Directory -Force $d | Out-Null }

function Fail([string]$msg) { [Console]::Error.WriteLine("FAIL: $msg"); exit 1 }
function Set-Config([string]$json) { [IO.File]::WriteAllText($Cfg, $json) }

# Run the renderer in a child pwsh with an isolated home, config and cache; the cwd is pinned so ladder stages
# land on the same widths on every machine. Returns stdout with rows joined by "`n".
function Invoke-Renderer([string[]]$argv = @(), [string]$stdin = $payload, [hashtable]$extraEnv = @{}) {
    $psi = [System.Diagnostics.ProcessStartInfo]::new('pwsh')
    foreach ($a in @('-NoProfile', '-NonInteractive', '-File', $Renderer) + $argv) { $psi.ArgumentList.Add($a) }
    $psi.WorkingDirectory = $Work
    $psi.Environment['HOME'] = $HomeDir; $psi.Environment['USERPROFILE'] = $HomeDir
    $psi.Environment['CLAUDE_CONFIG_DIR'] = $ConfigDir; $psi.Environment['XDG_CACHE_HOME'] = $CacheDir
    $psi.Environment['CLAUDE_STATUSLINE_DISABLE_REFRESH'] = '1'
    $psi.Environment['NO_COLOR'] = '1'; $psi.Environment.Remove('COLUMNS') | Out-Null
    foreach ($k in 'DISABLE_COMPACT', 'DISABLE_AUTO_COMPACT', 'CLAUDE_AUTOCOMPACT_PCT_OVERRIDE') { $psi.Environment.Remove($k) | Out-Null }
    # Pinned "now" for the reset-time countdown (B-spec payload fixtures).
    $psi.Environment['CLAUDE_STATUSLINE_NOW'] = '1794427200'
    foreach ($k in $extraEnv.Keys) { if ($null -eq $extraEnv[$k]) { $psi.Environment.Remove($k) | Out-Null } else { $psi.Environment[$k] = [string]$extraEnv[$k] } }
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $p = [System.Diagnostics.Process]::Start($psi)
    $p.StandardInput.Write($stdin); $p.StandardInput.Close()
    $out = $p.StandardOutput.ReadToEnd(); [void]$p.StandardError.ReadToEnd(); $p.WaitForExit()
    return (($out -split "`r?`n") | Where-Object { $_ -ne '' }) -join "`n"
}
function Render([int]$cols) { Invoke-Renderer -extraEnv @{ COLUMNS = $cols } }
# Strip SGR and OSC 8 hyperlink sequences: what the terminal actually draws.
function Strip([string]$s) { ($s -replace "$([char]27)\[[0-9;]*m", '') -replace $ANSI_OSC8_HYPERLINK_SEQUENCE_ESC_RIGHT_BRACKET_8_PARAMS_URI_TERMINATED_BY_ST_OR_BEL, '' }
function Get-Cells([string]$s) {
    # Code points, not UTF-16 units: a supplementary-plane ring glyph is one surrogate pair and one cell.
    $n = 0; $p = Strip $s
    for ($i = 0; $i -lt $p.Length; $i++) {
        $cp = [char]::ConvertToUtf32($p, $i); if ($cp -gt 0xFFFF) { $i++ }
        $n += (($cp -ge 0x2E80 -and $cp -le 0xA4CF) -or ($cp -ge 0xAC00 -and $cp -le 0xD7A3) -or ($cp -ge 0xFF00 -and $cp -le 0xFF60)) ? 2 : 1
    }
    return $n
}
function Get-Rows([string]$s) { @($s -split "`n") }
function Assert-Fit([string]$label, [string]$out, [int]$budget) {
    foreach ($r in Get-Rows $out) { $n = Get-Cells $r; if ($n -gt $budget) { Fail "${label}: row overflows budget ${budget}: $n" } }
    $rows = Get-Rows $out
    if ($rows.Count -eq 2 -and (Get-Cells $rows[0]) -ne (Get-Cells $rows[1])) { Fail "${label}: stacked rows differ in width" }
}
# A bar without colour is the text between its label and the next space.
function Get-Bar([string]$s, [string]$after) { $i = $s.IndexOf($after); if ($i -lt 0) { return $null }; $rest = $s.Substring($i + $after.Length); return $rest.Substring(0, $rest.IndexOf(' ')) }

try {
    Set-Config '{"segments":["five_hour","fable","seven_day"],"labels":{"five_hour":"five","fable":"story","seven_day":"week"},"widths":{"five_hour":3,"fable":5,"seven_day":4}}'
    [IO.File]::WriteAllText($Fable, '{"used_percentage":42,"resets_at":"2026-09-21T00:00:00Z","model":"Fable","fetched_at":' + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + '}')
    $script:payload = '{"model":{"display_name":"Claude"},"context_window":{"used_percentage":25,"total_input_tokens":50400,"total_output_tokens":700,"context_window_size":200000},"rate_limits":{"five_hour":{"used_percentage":20,"resets_at":1794435180},"seven_day":{"used_percentage":30,"resets_at":1794794400}}}'
    $plain = Invoke-Renderer

    if ($plain -notlike '*five ▋░░*') { Fail 'missing custom five-hour label' }
    if ($plain -notlike '*story ██▏░░*') { Fail 'missing Fable segment' }
    if ($plain -notlike '*week █▎░░*') { Fail 'missing custom seven-day label' }
    if ($plain -like '*ctx *') { Fail 'hidden context segment rendered' }
    if ((Get-Bar $plain 'five ').Length -ne 3) { Fail "five-hour width mismatch: $((Get-Bar $plain 'five ').Length)" }
    if ((Get-Bar $plain 'story ').Length -ne 5) { Fail 'Fable width mismatch' }
    if ((Get-Bar $plain 'week ').Length -ne 4) { Fail 'seven-day width mismatch' }
    if ($plain -notlike '*five*story*week*') { Fail 'segment order mismatch' }

    Set-Config '{bad json'
    $fallback = Invoke-Renderer
    if ($fallback -notlike '*Claude*ctx*5h*7d*Fable*') { Fail "invalid config did not fall back to defaults: $fallback" }
    if ($fallback -match $ANSI_ESCAPE_SEQUENCE_START) { Fail 'NO_COLOR ignored: escape sequences in output' }

    # Terminal fit: budget is COLUMNS minus Claude Code's status-area margin.
    $wide = Render 400
    function Mask([string]$s) { $s -replace $DISK_FREE_ANY_NUMBER_THEN_UNIT_THEN_SPACE_FREE, 'N free' }
    if ((Mask $wide) -ne (Mask $fallback)) { Fail 'wide terminal changed the render' }
    $fullCells = Get-Cells $fallback
    Set-Config '{"fit":{"rows":2}}'
    $stk = Render ($fullCells - 10 + $margin)
    if ((Get-Rows $stk).Count -ne 2) { Fail "expected stacked layout, got $((Get-Rows $stk).Count) rows" }
    Assert-Fit 'stacked' $stk ($fullCells - 10)
    $r1, $r2 = Get-Rows $stk
    if ($r1 -notlike '*ctx ░░░░░░░░░░░░*' -and $r1 -notlike '*ctx ███░░░░░░░░░*') { Fail "stacked top row lost full ctx bar: $r1" }
    if ($r1.IndexOf('●') -ne $r2.IndexOf('●')) { Fail 'separator misaligned between rows' }
    if ($r2 -notlike '*51.1K/200K (25%)*') { Fail "stacked bottom row lost ctx values: $r2" }
    # The ctx count is Claude Code's own: input (with cache reads and writes) plus the last response's output, in K.
    $exact = Invoke-Renderer -stdin $payload.Replace('"total_output_tokens":700', '"total_output_tokens":1173') -extraEnv @{ COLUMNS = 300 }
    if ($exact -notlike '*51.6K/200K*') { Fail "ctx count is not input + output, exact: $exact" }
    $noOut = Invoke-Renderer -stdin $payload.Replace(',"total_output_tokens":700', '') -extraEnv @{ COLUMNS = 300 }
    if ($noOut -notlike '*50.4K/200K*') { Fail "ctx count without total_output_tokens: $noOut" }
    # The percentage is total_input_tokens of context_window_size (half up), never Claude Code's used_percentage, which since
    # 2.1.336 is measured against the auto-compact window and printed 88% beside 352.9K/1M.
    $cw = '{"model":{"display_name":"Claude"},"context_window":{"used_percentage":88,"total_input_tokens":352200,"total_output_tokens":700,"context_window_size":1000000}}'
    $full = Invoke-Renderer -stdin $cw -extraEnv @{ COLUMNS = 300 }
    if ($full -notlike '*352.9K/1M (35%)*') { Fail "ctx percentage not of context_window_size: $full" }
    $half = Invoke-Renderer -stdin $cw.Replace('352200', '245000') -extraEnv @{ COLUMNS = 300 }
    if ($half -notlike '*(25%)*') { Fail "ctx percentage 24.5 not rounded half up: $half" }
    $stkCells = Get-Cells $r1
    $shr = Render ($stkCells - 6 + $margin)
    Assert-Fit 'shrink' $shr ($stkCells - 6)
    if ((Get-Cells (Get-Rows $shr)[0]) -ne ($stkCells - 6)) { Fail 'shrunk rows not padded to budget' }
    $ctxbar = Get-Bar $shr 'ctx '
    if ($ctxbar.Length -ge 12 -or $ctxbar.Length -lt 3) { Fail "ctx bar not shrunk into range: $($ctxbar.Length)" }
    $lad = Render 90
    Assert-Fit 'ladder90' $lad (90 - $margin)
    if ((Get-Rows $lad).Count -ne 2 -or $lad -notlike '*█*') { Fail "bars dropped at 90 despite two rows: $lad" }
    if ((Get-Bar $lad 'five ').Length -lt 3 -and (Get-Bar $lad '5h ').Length -lt 3) { Fail 'bar below floor at 90' }
    if (-not ((Get-Rows $lad)[0].StartsWith([char]0x2800) -or (Get-Rows $lad)[1].StartsWith([char]0x2800))) { Fail 'row leading pad is plain whitespace (Claude Code trims it)' }
    Set-Config '{bad json'
    $lad60 = Render 60
    Assert-Fit 'ladder60' $lad60 (60 - $margin)
    if ($lad60 -like '*█*' -or $lad60 -like '*(*') { Fail "bars or parentheses survived at 60 single-row: $lad60" }
    if ($lad60 -notlike '*25%*') { Fail "ctx percentage dropped at 60: $lad60" }
    if (($lad60 -notlike '*30%*' -or $lad60 -notlike '*20%*') -and $lad60 -like '*42%*') { Fail "ladder order violated at 60: $lad60" }
    Set-Config '{"widths":{"fable":2},"fit":{"rows":1}}'
    $small = Render ($fullCells - 10 - 20 + $margin)
    if ($small -notlike '*ctx █*') { Fail "sub-floor bar blocked shrinking: $small" }
    Set-Config '{"labels":{"five_hour":"五時間"},"fit":{"rows":1}}'
    $wideCjk = Render 120
    if ((Get-Cells $wideCjk) -gt (120 - $margin)) { Fail "wide label overflowed by display width: $(Get-Cells $wideCjk)" }
    if ($wideCjk -notlike '*五時間*') { Fail 'wide label missing' }
    $flr = Render 30; if ((Get-Rows $flr).Count -gt 2) { Fail 'floor emitted too many rows' }
    Set-Config '{bad json'
    $one = Render ($fullCells - 10 + $margin)
    if ((Get-Rows $one).Count -ne 1) { Fail 'fit.rows=1 still stacked' }
    Assert-Fit 'rows1' $one ($fullCells - 10)
    Set-Config '{"fit":{"reserve":20,"rows":1}}'
    $res = Render ($fullCells - 10 + $margin + 20)
    Assert-Fit 'reserve' $res ($fullCells - 10)
    if ($res -eq $fallback) { Fail 'reserve not applied' }
    Set-Config '{"fit":{"rows":1,"ladder":["ctx_label"]}}'
    $cl = Render 90
    if ($cl -like '*ctx*' -or $cl -notlike '*(25%)*' -or $cl -notlike '*Fable*') { Fail "custom ladder not honoured: $cl" }
    Set-Config '{"labels":{"five_hour":"custom"},"fit":{"rows":false}}'
    if ((Render 400) -like '*custom*') { Fail 'boolean fit.rows did not reject the config' }
    Set-Config '{"fit":{"ladder":["bogus"],"rows":2}}'
    $bad = Render 90
    if ((Get-Rows $bad).Count -ne 1 -or $bad -notlike '*Fable*') { Fail "invalid ladder did not fall back to defaults: $bad" }
    # Negatives on the rest of the schema: each rejects the whole file (PASS = defaults render, custom label absent).
    foreach ($badCfg in '{"segments":["model","model"],"labels":{"five_hour":"custom"}}', '{"segments":["nope"],"labels":{"five_hour":"custom"}}',
                        '{"labels":{"five_hour":7}}', '{"widths":{"fable":0},"labels":{"five_hour":"custom"}}', '{"widths":{"fable":2.5},"labels":{"five_hour":"custom"}}',
                        '{"fable":{"refresh_seconds":10},"labels":{"five_hour":"custom"}}',
                        '{"resets":"yes","labels":{"five_hour":"custom"}}', '{"resets":1,"labels":{"five_hour":"custom"}}',
                        '{"resets_format":"Clock","labels":{"five_hour":"custom"}}', '{"resets_format":"relative","labels":{"five_hour":"custom"}}',
                        '{"resets_format":["clock"],"labels":{"five_hour":"custom"}}', '{"fit":{"ladder":["Resets"]},"labels":{"five_hour":"custom"}}') {
        Set-Config $badCfg
        $o = Render 400
        if ($o -like '*custom*' -or $o -notlike '*Claude*ctx*5h*') { Fail "invalid config accepted: $badCfg -> $o" }
    }
    # Positive control for the negatives above: the valid forms of the same keys keep the config.
    Set-Config '{"resets":true,"resets_format":"countdown","fit":{"ladder":["resets"]},"labels":{"five_hour":"custom"}}'
    if ((Render 400) -notlike '*custom*') { Fail 'valid resets config rejected' }

    # ---- reset times on the 5h/7d slots: formats, glyph, placement. Two slots only, 400 columns (flat, unfitted). ----
    function Pay($five, $seven) {
        $f = if ($null -ne $five) { ",`"resets_at`":$five" } else { '' }; $s = if ($null -ne $seven) { ",`"resets_at`":$seven" } else { '' }
        '{"rate_limits":{"five_hour":{"used_percentage":20' + $f + '},"seven_day":{"used_percentage":30' + $s + '}}}'
    }
    function Rr([string]$extra, [string]$pay, [int]$cols = 400, [hashtable]$envx = @{}) {
        Set-Config ('{"segments":["five_hour","seven_day"]' + ($extra ? ",$extra" : '') + '}')
        $e = @{ COLUMNS = $cols }; foreach ($k in $envx.Keys) { $e[$k] = $envx[$k] }
        Invoke-Renderer -stdin $pay -extraEnv $e
    }
    function Want([string]$label, [string]$got, [string]$want) { if ($got -cne $want) { Fail "resets ${label}: got [$got] want [$want]" } }
    # .NET ignores TZ, so clock expectations come from the same local-time calls, computed independently here.
    $ic = [Globalization.CultureInfo]::InvariantCulture
    function Clock([long]$at, [string]$slot) {
        $t = [DateTimeOffset]::FromUnixTimeSeconds([long]([math]::Ceiling($at / 60.0) * 60)).ToLocalTime()
        $h12 = '{0}:{1:00}{2}' -f (($t.Hour + 11) % 12 + 1), $t.Minute, ($t.Hour -lt 12 ? 'a' : 'p')
        if ($slot -eq '5h') { return $h12 }
        return $WEEKDAY_CODES_SUNDAY_FIRST_Su_M_T_W_R_F_Sa[[int]$t.DayOfWeek] + $t.ToString('dd|', $ic) + $h12
    }
    $B5 = '5h ██▍░░░░░░░░░ (20%)'; $B7 = '7d ███▋░░░░░░░░ (30%)'; $cd = '"resets_format":"countdown"'
    $fix = Pay 1794435180 1794794400
    Want 'countdown' (Rr $cd $fix) "$B5 2h13m ● $B7 4d6h"
    $clockLine = "$B5 $(Clock 1794435180 '5h') ● $B7 $(Clock 1794794400 '7d')"
    Want 'clock' (Rr '' $fix) $clockLine
    Want 'only-5h' (Rr '"resets":{"seven_day":false}' $fix) "$B5 $(Clock 1794435180 '5h') ● $B7"
    Want 'only-7d' (Rr '"resets":{"five_hour":false,"seven_day":true}' $fix) "$B5 ● $B7 $(Clock 1794794400 '7d')"
    Want 'neither' (Rr '"resets":{"five_hour":false,"seven_day":false}' $fix) "$B5 ● $B7"
    # An unknown slot rejects the whole config: the default line, in clock format.
    $bad = Rr '"resets":{"fable":false},"resets_format":"countdown"' $fix
    if (-not $bad.Contains($clockLine)) { Fail "resets bad-slot: got [$bad] want it to contain [$clockLine]" }
    Want 'clock-explicit' (Rr '"resets":true,"resets_format":"clock"' $fix) $clockLine
    # Day codes: 7 consecutive LOCAL dates at 12:00 from Sunday 2026-11-15, so the weekday is the same in every zone
    # (and no DST edge is near); literal codes, not the renderer's constant.
    function LocalEpoch([int]$day, [int]$h, [int]$m, [int]$s) { ([DateTimeOffset][datetime]::new(2026, 11, $day, $h, $m, $s, [DateTimeKind]::Local)).ToUnixTimeSeconds() }
    $codes = @('Su', 'M', 'T', 'W', 'R', 'F', 'Sa')
    for ($k = 0; $k -le 6; $k++) { Want "day $k" (Rr '' (Pay $null (LocalEpoch (15 + $k) 12 0 0))) "$B5 ● $B7 $($codes[$k])$(15 + $k)|12:00p" }
    # Round-up: local 13:59:59 reaches 2:00p and Saturday 23:59:59 reaches Sunday 22 12:00a; an exact minute stays.
    Want 'roundup' (Rr '' (Pay (LocalEpoch 15 13 59 59) (LocalEpoch 21 23 59 59))) "$B5 2:00p ● $B7 Su22|12:00a"
    Want 'exact' (Rr '' (Pay (LocalEpoch 15 13 59 0) $null)) "$B5 1:59p ● $B7"
    # Countdown minutes, a sub-minute remainder rounding up, and a reset already past.
    Want 'minutes' (Rr $cd (Pay 1794427500 1794427261)) "$B5 5m ● $B7 2m"
    # Countdown thresholds: 59m stays minutes, 60m turns into hours, 1439m stays hours, 1440m turns into days.
    Want 'bounds-hour' (Rr $cd (Pay 1794430740 1794430800)) "$B5 59m ● $B7 1h0m"
    Want 'bounds-day' (Rr $cd (Pay 1794513540 1794513600)) "$B5 23h59m ● $B7 1d0h"
    # Out of range (a millisecond epoch, 1e300, negative): no reset text, each slot on its own, both formats.
    foreach ($x in '', $cd) {
        Want "out-of-range [$x]" (Rr $x (Pay '1794435180000' '1e300')) "$B5 ● $B7"
        Want "out-of-range-one [$x]" (Rr $x (Pay '-60' '1794794400')) "$B5 ● $B7 $(if ($x) { '4d6h' } else { Clock 1794794400 '7d' })"
    }
    Want 'past' (Rr $cd (Pay 1794426600 $null)) "$B5 0m ● $B7"
    Want 'off' (Rr '"resets":false' $fix) "$B5 ● $B7"
    Want 'off-countdown' (Rr '"resets":false,"resets_format":"countdown"' $fix) "$B5 ● $B7"
    # Absent 5h reset time: glyph only on 5h, 7d intact. Absent 5h window: the 7d slot alone, still correct.
    Want 'no-five-reset' (Rr $cd (Pay $null 1794794400)) "$B5 ● $B7 4d6h"
    Want 'no-five-window' (Rr $cd '{"rate_limits":{"seven_day":{"used_percentage":30,"resets_at":1794794400}}}') "$B7 4d6h"
    Want 'non-number' (Rr $cd '{"rate_limits":{"five_hour":{"used_percentage":20,"resets_at":"soon"},"seven_day":{"used_percentage":30,"resets_at":null}}}') "$B5 ● $B7"
    # Stacked: reset text and glyph sit on the values row only; every separator column lines up.
    $stk2 = Rr "$cd,`"fit`":{`"rows`":2}" $fix (37 + $margin)
    if ((Get-Rows $stk2).Count -ne 2) { Fail "resets stacked: expected 2 rows: $stk2" }
    $s1, $s2 = Get-Rows $stk2
    if ($s1 -match '2h13m|⊟' -or $s2 -notlike '*(20%) 2h13m*(30%) 4d6h*') { Fail "resets stacked rows wrong:`n$stk2" }
    function Seps([string]$s) { (@(for ($i = 0; $i -lt $s.Length; $i++) { if ($s[$i] -eq '●') { $i } }) -join ' ') }
    if (-not (Seps $s1) -or (Seps $s1) -ne (Seps $s2)) { Fail "resets stacked separators misaligned: [$(Seps $s1)] [$(Seps $s2)]" }
    # Colour: the reset text and glyph carry the value colour (SGR 38;5;243).
    Set-Config ('{"segments":["model","five_hour","seven_day"],' + $cd + '}')
    $col = Invoke-Renderer -stdin $fix -extraEnv @{ COLUMNS = 400; NO_COLOR = $null }
    $V = "$([char]27)[38;5;243m"; $Z = "$([char]27)[0m"
    if (-not $col.Contains("$V2h13m$Z") -or -not $col.Contains("$V4d6h$Z")) { Fail "resets colour: value SGR missing: $($col -replace [char]27, '\e')" }
    # The whole coloured line, byte for byte; the sh twin asserts the same literal (model colour, bar gradient, SGR order).
    $E = [char]27
    Want 'colour-line' ($col -replace [char]27, '\e') ("${E}[1;38;5;75mClaude${E}[0m${E}[38;5;237m ● ${E}[0m${E}[38;5;240m5h${E}[0m ${E}[48;2;76;76;76m${E}[38;2;40;170;60m█${E}[38;2;68;169;51m█${E}[38;2;97;167;41m▍         ${E}[0m (${E}[38;2;112;166;36m20%${E}[0m) ${E}[38;5;243m2h13m${E}[0m${E}[38;5;237m ● ${E}[0m${E}[38;5;240m7d${E}[0m ${E}[48;2;76;76;76m${E}[38;2;40;170;60m█${E}[38;2;68;169;51m█${E}[38;2;97;167;41m█${E}[38;2;130;165;30m▋        ${E}[0m (${E}[38;2;148;164;24m30%${E}[0m) ${E}[38;5;243m4d6h${E}[0m" -replace [char]27, '\e')

    # ---- exclusion ladder map. Segments pinned (no /tmp) so every machine renders the same stages. ----
    $order = @('resets', 'disk_label','ctx_int', 'no_parens', 'disk_int', 'ctx_no_total', 'no_free', 'fable_short', 'disk_value', 'ctx_no_used', 'fable_label', 'fable_segment', 'seven_label', 'five_label', 'ctx_label', 'seven_segment', 'five_segment')
    # Countdown keeps the reset text independent of the machine's time zone.
    $pin = '"segments":["model","cwd","context","disk","five_hour","seven_day","fable"],"resets_format":"countdown"'
    function Floor([string[]]$steps) { Set-Config ('{' + $pin + ',"fit":{"rows":1,"ladder":[' + (($steps | ForEach-Object { "`"$_`"" }) -join ',') + ']}}'); return (Render 10) }
    # The disk segment is always the 4th in the pinned order; mask its number so a free-space change between two renders
    # does not fail a comparison. ponytail: a digit-count change (9.9G -> 10.0G) mid-run still shifts the widths by one.
    # Per row, split on the bare separator dot: a stacked values row can open with U+2800 blanks directly before its
    # first dot (no space), so ' ● ' would shift the fields; '●' keeps column 4 the disk on both rows. The disk bar's
    # fill is masked as well, since a free-space change can move its percentage.
    function Mask-Disk([string]$s) {
        (@($s -split "`n" | ForEach-Object { $seg = $_ -split '●'; if ($seg.Count -ge 4) { $seg[3] = $seg[3] -replace $DISK_SEGMENT_NUMBER_INTEGER_WITH_OPTIONAL_ONE_DECIMAL, 'N' -replace '[█▉▊▋▌▍▎▏░]+ *', 'B ' }; $seg -join '●' }) -join "`n")
    }
    $base = Floor @()
    $m = [regex]::Match($base, $DISK_FREE_ONE_DECIMAL_THEN_UNIT_THEN_SPACE_FREE)
    if (-not $m.Success) { Fail "baseline lost the disk value: $base" }
    $diskTok = "$($m.Groups[1].Value)$($m.Groups[2].Value)"
    # Each step on its own: exactly its declared change to the bars-off baseline, nothing else.
    $expect = [ordered]@{
        resets        = $base.Replace(' 2h13m', '').Replace(' 4d6h', '')
        disk_label   = $base.Replace('disk ', '')
        ctx_int       = $base.Replace('51.1K/', '51K/')
        no_parens     = $base.Replace('(', '').Replace(')', '')
        ctx_no_total  = $base.Replace('/200K', '')
        no_free       = $base.Replace(' free', '')
        fable_short   = $base.Replace('Fable (', 'F (')
        disk_value    = $base.Replace(" $diskTok free", '')
        ctx_no_used   = $base.Replace('51.1K/', '')
        fable_label   = $base.Replace('Fable (', '(')
        fable_segment = $base.Replace(' ● Fable (42%)', '')
        seven_label   = $base.Replace('7d (', '(')
        five_label    = $base.Replace('5h (', '(')
        ctx_label     = $base.Replace('ctx 51.1K', '51.1K')
        seven_segment = $base.Replace(' ● 7d (30%) 4d6h', '')
        five_segment  = $base.Replace(' ● 5h (20%) 2h13m', '')
    }
    foreach ($s in $expect.Keys) {
        if ($expect[$s] -eq $base) { Fail "ladder ${s}: expectation is a no-op on baseline: $base" }
        $o = Floor @($s)
        if ((Mask-Disk $o) -ne (Mask-Disk $expect[$s])) { Fail "ladder ${s}: got [$o] want [$($expect[$s])]" }
    }
    $o = Floor @('disk_int')
    $mi = [regex]::Match($o, $DISK_FREE_INTEGER_THEN_UNIT_THEN_SPACE_FREE)
    if (-not $mi.Success -or $mi.Groups[2].Value -ne $m.Groups[2].Value -or [math]::Abs([double]$mi.Groups[1].Value - [double]$m.Groups[1].Value) -gt 0.55 -or
        $o.Replace($mi.Value, " $diskTok free") -ne $base) { Fail "ladder disk_int: got [$o] from [$base]" }
    # Progressive order: the k-step floor needs L_k cells; at L_k + margin columns the default ladder shows exactly
    # the first k steps, one column less shows k+1. Every step buys at least one cell.
    $floors = @(for ($k = 0; $k -le $order.Count; $k++) { Floor @($order | Select-Object -First $k) })
    for ($k = 0; $k -lt $order.Count; $k++) {
        if ((Get-Cells $floors[$k + 1]) -ge (Get-Cells $floors[$k])) { Fail "ladder step $($order[$k]) buys no cells" }
    }
    Set-Config ('{' + $pin + ',"fit":{"rows":1}}')
    for ($k = 0; $k -le $order.Count; $k++) {
        $lk = Get-Cells $floors[$k]
        $at = (Render ($lk + $margin)).TrimEnd()
        if ((Mask-Disk $at) -ne (Mask-Disk $floors[$k])) { Fail "ladder progression: at $($lk + $margin) cols want $k steps [$($floors[$k])] got [$at]" }
        if ($k -lt $order.Count) {
            $below = (Render ($lk + $margin - 1)).TrimEnd()
            if ((Mask-Disk $below) -ne (Mask-Disk $floors[$k + 1])) { Fail "ladder progression: at $($lk + $margin - 1) cols want $($k + 1) steps [$($floors[$k + 1])] got [$below]" }
        }
    }
    Set-Config '{bad json'

    # No URL-handler marker under $ConfigDir, so the coloured line asserted earlier carries no link.
    if ($col.Contains("$E]8")) { Fail 'link without URL-handler marker' }

    # ---- Ctrl+click: OSC 8 links over the whole 5h and 7d slots. Colour on, outside tmux and WSL, marker present. ----
    $O = "$E]8;"; $ST = "$E\"; $C = "$O;$ST"
    function LCfg([string]$dir, [string]$json) { New-Item -ItemType Directory -Force $dir | Out-Null; [IO.File]::WriteAllText((Join-Path $dir 'statusline.json'), $json) }
    function Mark([string]$dir) { New-Item -ItemType Directory -Force (Join-Path $dir 'claude-statusline') | Out-Null; [IO.File]::WriteAllText((Join-Path $dir 'claude-statusline/url-handler'), '') }
    function Lr([string]$dir, [int]$cols, [hashtable]$envx = @{}) {
        $e = @{ CLAUDE_CONFIG_DIR = $dir; COLUMNS = $cols; NO_COLOR = $null; TMUX = $null; WSL_DISTRO_NAME = $null }
        foreach ($k in $envx.Keys) { $e[$k] = $envx[$k] }
        Invoke-Renderer -extraEnv $e
    }
    function NLinks([string]$s) { ([regex]::Matches($s, [regex]::Escape("${O}id="))).Count }
    $lhome = Join-Path $HomeDir '.claude-t'; $dhome = Join-Path $HomeDir '.claude'; Mark $lhome; Mark $dhome
    $flatCfg = '{' + $cd + ',"segments":["model","five_hour","seven_day","fable"]}'
    LCfg $lhome $flatCfg; LCfg $dhome $flatCfg
    $O5 = "${O}id=bsl-5h;claude-statusline://toggle?slot=5h&profile=t$ST"; $O7 = "${O}id=bsl-7d;claude-statusline://toggle?slot=7d&profile=t$ST"
    # Flat: each link covers only the coloured N% inside the parentheses.
    $lk = Lr $lhome 400
    $want = [regex]::Escape("$E[38;5;240m5h") + '.*' + [regex]::Escape("($O5$E[38;2;") + '[0-9;]+m' + [regex]::Escape("20%$E[0m$C)") + '.*' + [regex]::Escape("$E[38;5;240m7d") + '.*' + [regex]::Escape("($O7$E[38;2;") + '[0-9;]+m' + [regex]::Escape("30%$E[0m$C)")
    if ($lk -notmatch $want) { Fail "link flat: $($lk -replace [char]27, '\e')" }
    if ((NLinks $lk) -ne 2) { Fail "link flat: want 2 links, got $(NLinks $lk)" }
    # Default config dir ~/.claude: no profile parameter.
    $dl = Lr $dhome 400
    if (-not $dl.Contains("${O}id=bsl-5h;claude-statusline://toggle?slot=5h$ST") -or -not $dl.Contains("${O}id=bsl-7d;claude-statusline://toggle?slot=7d$ST") -or $dl.Contains('profile=')) { Fail "link default dir: $($dl -replace [char]27, '\e')" }
    # Stacked: only the values row carries the links, each on its N%; separators still align.
    LCfg $lhome ('{' + $cd + ',"segments":["five_hour","seven_day"],"fit":{"rows":2}}')
    $ls2 = Lr $lhome (37 + $margin)
    if ((Get-Rows $ls2).Count -ne 2) { Fail "link stacked: expected 2 rows: $($ls2 -replace [char]27, '\e')" }
    $l1, $l2 = Get-Rows $ls2
    if ((NLinks $l1) -ne 0) { Fail "link stacked bars row: $($l1 -replace [char]27, '\e')" }
    if ($l2 -notmatch ([regex]::Escape("($O5") + '.*' + [regex]::Escape("20%$E[0m$C)") + '.*' + [regex]::Escape("($O7") + '.*' + [regex]::Escape("30%$E[0m$C)")) -or (NLinks $l2) -ne 2) { Fail "link stacked values row: $($l2 -replace [char]27, '\e')" }
    if (-not (Seps (Strip $l1)) -or (Seps (Strip $l1)) -ne (Seps (Strip $l2))) { Fail 'link stacked separators misaligned' }
    # Fit regression: at every stage the linked render draws exactly what the unlinked one (TMUX) draws.
    LCfg $lhome ('{' + $cd + ',"segments":["model","cwd","context","disk","five_hour","seven_day","fable"],"fit":{"rows":2}}')
    $wf = Get-Cells (Lr $lhome 400 @{ TMUX = '1' })
    # Mask self-check on real renders, flat (400) and stacked (110, disk value on the values row; with and without colour,
    # since NO_COLOR merges the first separator's space into the row's U+2800 lead): changing only the free-space number
    # and the disk bar's fill masks equal; changing the 5h value does not.
    foreach ($spec in @{ c = 400; e = @{ TMUX = '1' } }, @{ c = 110; e = @{ TMUX = '1' } }, @{ c = 110; e = @{ TMUX = '1'; NO_COLOR = '1' } }) {
        $cols = $spec.c; $dr = Strip (Lr $lhome $cols $spec.e)
        $dm = [regex]::Match($dr, $DISK_FREE_ONE_DECIMAL_THEN_UNIT_THEN_SPACE_FREE)
        if (-not $dm.Success) { Fail "mask self-check ${cols}: no disk value: $dr" }
        $dv = $dm.Groups[1].Value; $du = $dm.Groups[2].Value; $dw = $dv.Substring(0, $dv.Length - 1) + (([int][string]$dv[-1] + 1) % 10)
        if ($cols -ne 400 -and ((Get-Rows $dr).Count -ne 2 -or -not (Get-Rows $dr)[1].Contains("$($dv)$($du) free"))) { Fail "mask self-check ${cols}: not stacked with disk on the values row: $dr" }
        $dmut = ([regex]'disk █').Replace($dr.Replace("$($dv)$($du) free", "$($dw)$($du) free"), 'disk ░', 1)
        if ($dmut -ceq $dr -or -not $dr.Contains('(20%)')) { Fail "mask self-check ${cols}: mutation did not apply" }
        if ((Mask-Disk $dr) -cne (Mask-Disk $dmut)) { Fail "mask self-check ${cols}: free-space change not masked:`n$(Mask-Disk $dr)`n$(Mask-Disk $dmut)" }
        if ((Mask-Disk $dr) -ceq (Mask-Disk $dr.Replace('(20%)', '(21%)'))) { Fail "mask self-check ${cols}: masked the 5h value" }
    }
    $saw = ''
    foreach ($cols in 400, ($wf + $margin), ($wf - 6 + $margin), 110, 100, 90, 80, 70, 60, 50, 40, 30, 20, 10) {
        $a = Lr $lhome $cols; $b = Lr $lhome $cols @{ TMUX = '1' }
        # Controls: a drawn 5h (20%) or 7d (30%) slot carries its link; the unlinked render has none.
        if (((Strip $a) -match '[23]0%' -and -not $a.Contains("${O}id=bsl-")) -or $b.Contains("$E]8")) { Fail "link fit ${cols}: linked/unlinked control failed" }
        if ((Mask-Disk (Strip $a)) -cne (Mask-Disk (Strip $b))) { Fail "link fit ${cols}: drawn text differs:`n$(Strip $a)`n$(Strip $b)" }
        $sb = Strip $b
        $saw += if ($cols -eq 400) { 'W' } elseif ($sb.Contains('█') -and (Get-Rows $sb).Count -eq 2 -and -not $sb.Contains('(')) { 'L' } elseif ($sb.Contains('█')) { 'S' } else { 'B' }
    }
    if ($saw -notlike 'W*S*L*B') { Fail "link fit: stages not all covered (W wide, S shrink, L ladder, B bars off/floor): $saw" }
    # Negatives: each condition alone removes every link (PASS = a normal render with no OSC 8 at all).
    LCfg $lhome $flatCfg
    function NoLink([string]$label, [string]$o) { if ($o -notlike '*5h*7d*' -or $o.Contains("$E]8")) { Fail "link negative ${label}: $($o -replace [char]27, '\e')" } }
    foreach ($v in 'TMUX', 'WSL_DISTRO_NAME', 'NO_COLOR') { NoLink $v (Lr $lhome 400 @{ $v = '1' }) }
    $nomark = Join-Path $HomeDir '.claude-nomark'; LCfg $nomark $flatCfg; NoLink 'marker-absent' (Lr $nomark 400)
    foreach ($d in (Join-Path $Tmp 'x'), (Join-Path $HomeDir '.claude-bad/name'), (Join-Path $HomeDir '.claude-b@d'), (Join-Path $HomeDir 'claude-t')) { Mark $d; LCfg $d $flatCfg; NoLink "dir $d" (Lr $d 400) }
    # The five_segment ladder step drops the whole 5h slot, link included.
    LCfg $lhome ('{' + $cd + ',"segments":["five_hour","seven_day"],"fit":{"rows":1,"ladder":["five_segment"]}}')
    $l5 = Lr $lhome 10
    if ($l5.Contains('bsl-5h') -or $l5 -notmatch ('7d.*' + [regex]::Escape("($O7") + '.*' + [regex]::Escape("30%$E[0m$C)")) -or (NLinks $l5) -ne 1 -or ([regex]::Matches($l5, [regex]::Escape($C))).Count -ne 1) { Fail "link five_segment: $($l5 -replace [char]27, '\e')" }

    # ---- ring indicators: style "ring", ring.mode slice8 | unicode | lab5 | auto ----
    # Windows Terminal variables are cleared unless a case sets them: the suite may itself run inside Windows Terminal.
    function Ring([string]$cfgJson, [int]$ctx, [hashtable]$envx = @{}) {
        Set-Config $cfgJson
        $pl = '{"model":{"display_name":"Claude"},"context_window":{"used_percentage":' + $ctx + ',"total_input_tokens":' + ($ctx * 2000) + ',"context_window_size":200000}}'
        $e = @{ COLUMNS = 400; WT_SESSION = $null; WT_SETTINGS_DIR = $null; WT_PROFILE_ID = $null }; foreach ($k in $envx.Keys) { $e[$k] = $envx[$k] }
        Invoke-Renderer -stdin $pl -extraEnv $e
    }
    function U([int]$cp) { [char]::ConvertFromUtf32($cp) }
    $S8 = $RING_SLICE8_CODE_POINTS_MD_CIRCLE_OUTLINE_THEN_MD_CIRCLE_SLICE_1_TO_8; $UC = $RING_UNICODE_CODE_POINTS_CIRCLE_EMPTY_QUARTER_HALF_THREE_QUARTERS_FULL
    # Nearest step, but only 0 % is empty and only 100 % is full.
    foreach ($c in @(@('slice8', 0, $S8[0]), @('slice8', 1, $S8[1]), @('slice8', 25, $S8[2]), @('slice8', 48, $S8[4]), @('slice8', 99, $S8[7]), @('slice8', 100, $S8[8]),
                     @('unicode', 0, $UC[0]), @('unicode', 1, $UC[1]), @('unicode', 50, $UC[2]), @('unicode', 99, $UC[3]), @('unicode', 100, $UC[4]))) {
        $o = Ring ('{"segments":["context"],"style":"ring","ring":{"mode":"' + $c[0] + '"}}') $c[1]
        if ($o -cne "ctx $(U $c[2]) $($c[1] ? "$($c[1] * 2)K" : '0')/200K ($($c[1])%)") { Fail "ring $($c[0]) $($c[1]): [$o]" }
    }
    $o = Ring '{"segments":["context"],"style":"ring","ring":{"mode":"lab5"}}' 48
    if ($o -cne "ctx $(U 0xFF030)$(U 0xFF0B0) 96K/200K (48%)") { Fail "ring lab5 48: [$o]" }
    # Colour: one heat SGR per one-cell ring; lab5 is grey remainder then heat arc. heat(48) = 212;161;3.
    $E = [char]27
    $o = Ring '{"segments":["context"],"style":"ring","ring":{"mode":"slice8"}}' 48 @{ NO_COLOR = $null }
    if (-not $o.Contains("$E[38;2;212;161;3m$(U $S8[4])$E[0m")) { Fail "ring slice8 colour: $($o -replace $E, '\e')" }
    $o = Ring '{"segments":["context"],"style":"ring","ring":{"mode":"lab5","grey":90}}' 48 @{ NO_COLOR = $null }
    if (-not $o.Contains("$E[38;2;90;90;90m$(U 0xFF030)$E[38;2;212;161;3m$(U 0xFF0B0)$E[0m")) { Fail "ring lab5 colour: $($o -replace $E, '\e')" }
    # color: one glyph and a space, no colour codes of its own; the compact gauge drains (U+FF180 + part gone); NO_COLOR gets unicode.
    $o = Ring '{"segments":["context"],"style":"ring","ring":{"mode":"color"}}' 48 @{ NO_COLOR = $null }
    if (-not $o.Contains(" $(U 0xFF130)  ")) { Fail "ring color 48: $($o -replace $E, '\e')" }
    $o = Ring '{"segments":["context"],"style":"ring","ring":{"mode":"color"}}' 48
    if ($o -cne "ctx $(U $UC[2]) 96K/200K (48%)") { Fail "ring color NO_COLOR: [$o]" }
    $o = Ring '{"segments":["compact"],"style":"ring","ring":{"mode":"color"}}' 0 @{ NO_COLOR = $null }
    if (-not $o.Contains("$(U 0xFF180)  ")) { Fail "ring color drain: $($o -replace $E, '\e')" }
    # auto: outside Windows Terminal unicode; inside it color when the font list names the colour font, else slice8 only when the profile's font.face (or the defaults') names a Nerd Font.
    $wtDir = Join-Path $Tmp 'wt'; New-Item -ItemType Directory -Force $wtDir | Out-Null
    $gid = '{574e775e-4f2a-5b96-ac1e-a2962a402336}'; $wt = @{ WT_SESSION = 'x'; WT_SETTINGS_DIR = $wtDir; WT_PROFILE_ID = $gid }
    function WtFace([string]$profileFont, [string]$defaultsFont) {
        $p = '{"guid":"' + $gid + '","name":"PowerShell"' + $(if ($profileFont) { ',"font":{"face":"' + $profileFont + '"}' } else { '' }) + '}'
        $d = if ($defaultsFont) { '{"font":{"face":"' + $defaultsFont + '"}}' } else { '{}' }
        [IO.File]::WriteAllText((Join-Path $wtDir 'settings.json'), "// comment`n" + '{"profiles":{"defaults":' + $d + ',"list":[{"guid":"{0caa0dad-35be-5f56-a8ff-afceeeaa6101}","font":{"face":"FiraCode Nerd Font"}},' + $p + ']}}')
    }
    $auto = '{"segments":["context"],"style":"ring"}'
    foreach ($c in @(@('', '', @{}, $UC), @('VictorMono Nerd Font Mono', '', $wt, $S8), @('Cascadia Code NF', '', $wt, $S8), @('JetBrainsMono NFM', '', $wt, $S8),
                     @('', 'CaskaydiaCove NFP', $wt, $S8), @('Cascadia Mono', 'VictorMono Nerd Font', $wt, $UC), @('Cascadia Mono, Statusline Rings Lab5', '', $wt, $UC),
                     @('UNFOLD Mono', '', $wt, $UC), @('', '', $wt, $UC), @('VictorMono Nerd Font Mono', '', @{ WT_SESSION = 'x' }, $UC))) {
        WtFace $c[0] $c[1]; $o = Ring $auto 48 $c[2]; $want = $c[3][[int][math]::Min($c[3].Count - 2, [math]::Floor((48 * ($c[3].Count - 1) + 50) / 100))]
        if ($o -cne "ctx $(U $want) 96K/200K (48%)") { Fail "ring auto profile='$($c[0])' defaults='$($c[1])' env=$($c[2].Keys -join ','): [$o]" }
    }
    WtFace 'VictorMono Nerd Font Mono, Statusline Rings Win'; $o = Ring $auto 48 ($wt + @{ NO_COLOR = $null })
    if (-not $o.Contains(" $(U 0xFF130)  ")) { Fail "ring auto with the colour font: $($o -replace $E, '\e')" }
    Remove-Item -LiteralPath (Join-Path $wtDir 'settings.json'); $o = Ring $auto 48 $wt
    if ($o -cne "ctx $(U $UC[2]) 96K/200K (48%)") { Fail "ring auto settings missing: [$o]" }
    [IO.File]::WriteAllText((Join-Path $wtDir 'settings.json'), '{not json'); $o = Ring $auto 48 $wt
    if ($o -cne "ctx $(U $UC[2]) 96K/200K (48%)") { Fail "ring auto settings unreadable: [$o]" }
    # Negatives: each invalid ring field rejects the whole config (PASS = default segments with bars).
    foreach ($bad in '{"style":"pie"}', '{"style":"Ring"}', '{"style":"ring","ring":{"mode":"pie"}}', '{"style":"ring","ring":{"mode":"Slice8"}}',
                     '{"style":"ring","ring":{"mode":1}}', '{"style":"ring","ring":{"grey":300}}', '{"style":"ring","ring":{"grey":"x"}}', '{"style":"ring","ring":"slice8"}') {
        $o = Ring $bad 48
        if ($o -notmatch '^Claude.*ctx [█▏▎▍▌▋▊▉]') { Fail "ring negative accepted: $bad -> [$o]" }
    }
    # Fit: rings never shrink and stay through the whole ladder; every row stays within the budget.
    foreach ($m in 'slice8', 'unicode', 'lab5') {
        foreach ($cols in 200, 90, 60, 40) {
            $o = Ring ('{"style":"ring","ring":{"mode":"' + $m + '"}}') 48 @{ COLUMNS = $cols }
            Assert-Fit "ring $m $cols" $o ($cols - $margin)
            if ($o.Contains('░') -or $o.Contains('█')) { Fail "ring $m ${cols}: bar drawn [$o]" }
        }
        $o = Ring ('{"style":"ring","ring":{"mode":"' + $m + '"}}') 48 @{ COLUMNS = 60 }
        if (-not $o.Contains($(if ($m -eq 'slice8') { U $S8[4] } elseif ($m -eq 'unicode') { U $UC[2] } else { U 0xFF0B0 }))) { Fail "ring $m 60: ring dropped before the ladder ran out [$o]" }
    }
    Set-Config '{bad json'   # the config the cases below were written against

    if ((Invoke-Renderer -argv @('-Help')) -notlike 'Usage:*') { Fail 'usage' }

    # Fable refresh against a local mock of the usage endpoint (OS-assigned port on 0.0.0.0, test-only).
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, 0); $listener.Start()
    $url = "http://127.0.0.1:$(($listener.LocalEndpoint).Port)/usage"
    function Refresh-With([string]$body) {
        Remove-Item -LiteralPath $Fable, (Join-Path (Split-Path -Parent $Fable) 'next_refresh') -Force -ErrorAction SilentlyContinue
        $psi = [System.Diagnostics.ProcessStartInfo]::new('pwsh')
        foreach ($a in '-NoProfile', '-NonInteractive', '-File', $Renderer, '-RefreshFable') { $psi.ArgumentList.Add($a) }
        $psi.WorkingDirectory = $Work
        $psi.Environment['HOME'] = $HomeDir; $psi.Environment['USERPROFILE'] = $HomeDir; $psi.Environment['CLAUDE_CONFIG_DIR'] = $ConfigDir
        $psi.Environment['XDG_CACHE_HOME'] = $CacheDir; $psi.Environment['CLAUDE_CODE_OAUTH_TOKEN'] = 'secret-test-token'
        $psi.Environment['CLAUDE_STATUSLINE_USAGE_URL'] = $url
        $p = [System.Diagnostics.Process]::Start($psi)
        $client = $listener.AcceptTcpClient(); $stream = $client.GetStream()
        $reader = [IO.StreamReader]::new($stream); while (($line = $reader.ReadLine()) -ne '') { if ($null -eq $line) { break } }
        $bytes = [Text.Encoding]::UTF8.GetBytes($body)
        $head = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n")
        $stream.Write($head, 0, $head.Length); $stream.Write($bytes, 0, $bytes.Length); $stream.Flush(); $client.Close()
        $p.WaitForExit()
        return (Get-Content -Raw -LiteralPath $Fable | ConvertFrom-Json -AsHashtable -DateKind String)
    }
    $c = Refresh-With '{"limits":[{"kind":"weekly_scoped","scope":{"model":{"display_name":"Fable"}},"used_percentage":67,"resets_at":"soon"}]}'
    if ($c.used_percentage -ne 67 -or $c.resets_at -ne 'soon' -or $c.ContainsKey('accessToken')) { Fail "fable refresh (limits): $($c | ConvertTo-Json -Compress)" }
    $c = Refresh-With '{"limits":[{"kind":"weekly_scoped","scope":{"model":{"display_name":"Fable 5"}},"percent":73,"resets_at":"later-percent"}]}'
    if ($c.used_percentage -ne 73 -or $c.resets_at -ne 'later-percent') { Fail "fable refresh (percent): $($c | ConvertTo-Json -Compress)" }
    $c = Refresh-With '{"fable":{"used_percentage":55,"resets_at":"later"}}'
    if ($c.used_percentage -ne 55 -or $c.resets_at -ne 'later') { Fail "fable refresh (fable object): $($c | ConvertTo-Json -Compress)" }
    # PS7 turns ISO-8601 strings into DateTime; the cache must still hold the API's string verbatim (as the sh twin does).
    foreach ($iso in '2026-11-15T13:59:59Z', '2026-11-15T20:59:59.567363+00:00') {
        $c = Refresh-With ('{"limits":[{"kind":"weekly_scoped","scope":{"model":{"display_name":"Fable"}},"used_percentage":61,"resets_at":"' + $iso + '"}]}')
        if ($c.resets_at -cne $iso) { Fail "fable refresh (ISO resets_at): want [$iso] got [$($c.resets_at)]" }
    }
    $listener.Stop()

    $c['fetched_at'] = 1; ($c | ConvertTo-Json -Compress) | Set-Content -LiteralPath $Fable
    $stale = Invoke-Renderer
    if ($stale -notlike '*Fable ░*(n/a)*') { Fail "missing unavailable Fable bar: $stale" }
    'ok'
} finally {
    Remove-Item -Recurse -Force -LiteralPath $Tmp -ErrorAction SilentlyContinue
}
