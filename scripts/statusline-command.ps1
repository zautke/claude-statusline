#!/usr/bin/env pwsh
# Claude Code statusline — PowerShell 7+ port of statusline-command.sh
# Feature-parity: RGB gradient bars, disk/tmp/rate-limit/Fable sections, COLUMNS-aware bar fitting.

param(
    [Alias('r')][switch]$RefreshFable,
    [Alias('h')][switch]$Help
)

function Usage {
    'Usage: statusline-command.ps1 [-h|--help] [-r|--refresh-fable]'
}

if ($Help) { Usage; exit 0 }

# Hard wall-clock limit (INC-2026-12-013): a stuck render kills itself instead of living for days.
. (Join-Path $PSScriptRoot 'hard-timeout.ps1')

. (Join-Path (Split-Path -Parent $PSScriptRoot) 'config/constants.ps1')

# Claude Code on Windows requires Git Bash. Reuse canonical renderer so both
# entry points share validation, configuration, cache, and OAuth behavior.
$bash = Get-Command bash -ErrorAction SilentlyContinue
if ($bash -and -not $IsWindows) {
    $renderer = Join-Path $PSScriptRoot 'statusline-command.sh'
    if ($RefreshFable) { & $bash.Source $renderer --refresh-fable; exit $LASTEXITCODE }
    $stdin = [Console]::In.ReadToEnd()
    $stdin | & $bash.Source $renderer
    exit $LASTEXITCODE
}

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
if ($PSVersionTable.PSVersion.Major -ge 7 -and $PSVersionTable.PSVersion.Minor -ge 2) {
    $PSStyle.OutputRendering = [System.Management.Automation.OutputRendering]::Ansi
}

$configDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
$cacheRoot = if ($env:XDG_CACHE_HOME) { $env:XDG_CACHE_HOME } else { Join-Path $HOME '.cache' }
$fablePct = $null
$fableLabel = 'Fable'
$fableModel = 'Fable'
$fableWidth = 12
$fableRefreshSeconds = 600
$fableMaxStale = 86400
$fitReserve = 0
$minBarCells = 3
$configPath = Join-Path $configDir 'statusline.json'
if (Test-Path -LiteralPath $configPath) {
    try {
        $cfg = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        # All-or-nothing, as in the Bash renderer: any invalid fit field rejects the whole file.
        $knownLadder = @('compact_int','compact_word','compact_no_count','resets','disk_label','compact_short','ctx_int','no_parens','disk_int','ctx_no_total','no_free','fable_short','disk_value','ctx_no_used','fable_label','fable_segment','seven_label','five_label','ctx_label','compact_label','compact_segment','seven_segment','five_segment')
        function Test-Int($v) { return ($v -is [int] -or $v -is [long]) }
        if ($null -ne $cfg.fit) {
            if ($cfg.fit -isnot [System.Management.Automation.PSCustomObject]) { throw 'invalid fit' }
            if ($null -ne $cfg.fit.rows -and -not (Test-Int $cfg.fit.rows)) { throw 'invalid fit.rows' }
            if ($null -ne $cfg.fit.reserve -and -not (Test-Int $cfg.fit.reserve)) { throw 'invalid fit.reserve' }
            if ($null -ne $cfg.fit.min_bar_cells -and -not (Test-Int $cfg.fit.min_bar_cells)) { throw 'invalid fit.min_bar_cells' }
            if ($null -ne $cfg.fit.ladder -and (-not ($cfg.fit.ladder -is [array]) -or @($cfg.fit.ladder | Where-Object { $_ -cnotin $knownLadder }).Count -gt 0)) { throw 'invalid fit.ladder' }
            if ($null -ne $cfg.fit.rows -and $cfg.fit.rows -notin 1, 2) { throw 'invalid fit.rows' }
            if ($null -ne $cfg.fit.reserve -and ($cfg.fit.reserve -lt 0 -or $cfg.fit.reserve -gt 200)) { throw 'invalid fit.reserve' }
            if ($null -ne $cfg.fit.min_bar_cells -and ($cfg.fit.min_bar_cells -lt 1 -or $cfg.fit.min_bar_cells -gt 128)) { throw 'invalid fit.min_bar_cells' }
        }
        $knownSegments = @('model', 'profile', 'cwd', 'context', 'compact', 'disk', 'tmp', 'five_hour', 'seven_day', 'fable')
        if ($null -ne $cfg.segments) {
            $seg = $cfg.segments
            if ($seg -isnot [array] -or @($seg | Where-Object { $_ -isnot [string] -or $_ -cnotin $knownSegments }).Count -gt 0 -or
                @($seg | Select-Object -Unique).Count -ne @($seg).Count) { throw 'invalid segments' }
        }
        if ($null -ne $cfg.labels) {
            if ($cfg.labels -isnot [System.Management.Automation.PSCustomObject]) { throw 'invalid labels' }
            foreach ($p in $cfg.labels.PSObject.Properties) { if ($p.Value -isnot [string]) { throw 'invalid labels' } }
        }
        if ($null -ne $cfg.widths) {
            if ($cfg.widths -isnot [System.Management.Automation.PSCustomObject]) { throw 'invalid widths' }
            foreach ($p in $cfg.widths.PSObject.Properties) { if (-not (Test-Int $p.Value) -or $p.Value -lt 1 -or $p.Value -gt 128) { throw 'invalid widths' } }
        }
        if ($null -ne $cfg.resets -and $cfg.resets -isnot [bool]) {
            if ($cfg.resets -isnot [System.Management.Automation.PSCustomObject]) { throw 'invalid resets' }
            foreach ($p in $cfg.resets.PSObject.Properties) { if ($p.Name -cnotin 'five_hour', 'seven_day' -or $p.Value -isnot [bool]) { throw 'invalid resets' } }
        }
        if ($null -ne $cfg.displayCompactionWhenAutoIsOff -and $cfg.displayCompactionWhenAutoIsOff -isnot [bool]) { throw 'invalid displayCompactionWhenAutoIsOff' }
        if ($null -ne $cfg.resets_format -and ($cfg.resets_format -isnot [string] -or $cfg.resets_format -cnotin 'clock', 'countdown')) { throw 'invalid resets_format' }
        if ($null -ne $cfg.style -and ($cfg.style -isnot [string] -or $cfg.style -cnotin 'bar', 'ring')) { throw 'invalid style' }
        if ($null -ne $cfg.indicator) {
            if ($cfg.indicator -isnot [System.Management.Automation.PSCustomObject]) { throw 'invalid indicator' }
            if ($null -ne $cfg.indicator.enabled -and $cfg.indicator.enabled -isnot [bool]) { throw 'invalid indicator.enabled' }
            $d = $cfg.indicator.done_seconds
            if ($null -ne $d -and (-not (Test-Int $d) -or $d -lt 1 -or $d -gt 3600)) { throw 'invalid indicator.done_seconds' }
        }
        if ($null -ne $cfg.ring) {
            if ($cfg.ring -isnot [System.Management.Automation.PSCustomObject]) { throw 'invalid ring' }
            if ($null -ne $cfg.ring.grey -and (-not (Test-Int $cfg.ring.grey) -or $cfg.ring.grey -lt 0 -or $cfg.ring.grey -gt 255)) { throw 'invalid ring.grey' }
        if ($null -ne $cfg.ring.mode -and ($cfg.ring.mode -isnot [string] -or $cfg.ring.mode -cnotin 'auto', 'color', 'lab5', 'slice8', 'unicode')) { throw 'invalid ring.mode' }
        }
        if ($null -ne $cfg.fable.refresh_seconds -and $cfg.fable.refresh_seconds -lt 60) { throw 'invalid fable.refresh_seconds' }
        if ($null -ne $cfg.fable.max_stale_seconds -and $cfg.fable.max_stale_seconds -lt 60) { throw 'invalid fable.max_stale_seconds' }
        if ($cfg.fable.model) { $fableModel = [string]$cfg.fable.model }
        if ($null -ne $cfg.fit.reserve) { $fitReserve = [int]$cfg.fit.reserve }
        if ($cfg.fit.min_bar_cells) { $minBarCells = [int]$cfg.fit.min_bar_cells }
        if ($cfg.fable.refresh_seconds) { $fableRefreshSeconds = [int64]$cfg.fable.refresh_seconds }
        if ($cfg.fable.max_stale_seconds) { $fableMaxStale = [int64]$cfg.fable.max_stale_seconds }
    } catch { $cfg = $null; $fableModel = 'Fable'; $fableLabel = 'Fable'; $fableWidth = 12; $fitReserve = 0; $minBarCells = 3; $fableRefreshSeconds = 600; $fableMaxStale = 86400 }
}
# Reset-time mode: off | clock | countdown.
# Whether each slot shows its reset time (resets: a boolean for both, or an object per slot; a missing key means shown).
$resetsMode = 'clock'; $fiveOn = $true; $sevenOn = $true
if ($cfg) {
    if ($cfg.resets_format) { $resetsMode = [string]$cfg.resets_format }
    if ($cfg.resets -is [bool]) { $fiveOn = $sevenOn = $cfg.resets }
    elseif ($null -ne $cfg.resets) { $fiveOn = $cfg.resets.five_hour ?? $true; $sevenOn = $cfg.resets.seven_day ?? $true }
}
# Labels, bar widths and segment order, as in the Bash renderer ($cfg is $null when the file is absent or invalid).
$L = @{ context = 'ctx'; compact = ''; disk = 'disk'; tmp = '/tmp'; five_hour = '5h'; seven_day = '7d'; fable = 'Fable' }
$Wd = @{ context = 12; compact = 12; disk = 12; tmp = 15; five_hour = 12; seven_day = 12; fable = 12 }
$segList = @('model', 'profile', 'cwd', 'context', 'compact', 'disk', 'tmp', 'five_hour', 'seven_day', 'fable')
if ($cfg) {
    if ($cfg.labels) { foreach ($p in $cfg.labels.PSObject.Properties) { $L[$p.Name] = [string]$p.Value } }
    if ($cfg.widths) { foreach ($p in $cfg.widths.PSObject.Properties) { $Wd[$p.Name] = [int]$p.Value } }
    if ($null -ne $cfg.segments) { $segList = @($cfg.segments) }
}
$fableLabel = $L['fable']; $fableWidth = $Wd['fable']
# Indicator style: bar | ring. ring.mode picks the glyphs: color or lab5 (the two-cell ring, grey track + heat arc; color
# is the font for Windows Terminal, lab5 the one for iTerm2), slice8 (Nerd Font pie, 9 steps) or unicode (5 steps).
# Each ring is a fixed width and does not shrink.
$indicatorStyle = 'bar'; $ringGrey = 76; $ringMode = 'auto'
if ($cfg) {
    if ($cfg.style) { $indicatorStyle = [string]$cfg.style }
    if ($null -ne $cfg.ring.grey) { $ringGrey = [int]$cfg.ring.grey }
    if ($cfg.ring.mode) { $ringMode = [string]$cfg.ring.mode }
}
# auto never picks lab5 here: Windows Terminal gives a glyph's overhang the next cell's colour, so the two-tone ring
# splits by column (kb radial indicators laboratory ledger, E-W3). The colour font has its colours baked in, so nothing
# recolours it. In Windows Terminal: color when the profile's font.face list (or the profile defaults') names that font,
# else slice8 when it names a Nerd Font, else unicode. Anywhere else: unicode.
# ponytail: a family-name match, not a cmap check; a pre-v3 Nerd Font (no md-circle_slice) shows replacement glyphs,
# and ring.mode "unicode" is the way out. Upgrade path: read the font's cmap if that ever turns up in practice.
# The settings folder of the Windows Terminal this runs in. WT_SETTINGS_DIR names it, but Windows Terminal Preview
# 1.26.3522 no longer sets it (1.26.3133 did), so the terminal is looked up among the parent processes.
function Get-WtSettingsDir {
    if ($env:WT_SETTINGS_DIR) { return $env:WT_SETTINGS_DIR }
    $p = Get-Process -Id $PID
    for ($i = 0; $i -lt 12 -and $p; $i++) {
        $p = $p.Parent
        if ($p.ProcessName -ne 'WindowsTerminal') { continue }
        if ($p.Path -match $WT_PACKAGED_EXE_PATH_WINDOWSAPPS_PACKAGE_NAME_THEN_PUBLISHER_ID) { return Join-Path $env:LOCALAPPDATA "Packages/$($Matches[1])_$($Matches[2])/LocalState" }
        return Join-Path $env:LOCALAPPDATA 'Microsoft/Windows Terminal'
    }
}
function Resolve-RingMode {
    if (-not $env:WT_SESSION) { return 'unicode' }
    try {
        $s = Get-Content -LiteralPath (Join-Path (Get-WtSettingsDir) 'settings.json') -Raw | ConvertFrom-Json
        $list = if ($s.profiles -is [array]) { $s.profiles } else { $s.profiles.list }
        $p = @($list | Where-Object { $_.guid -eq $env:WT_PROFILE_ID })[0]; $d = $s.profiles.defaults
        $face = $p.font.face ?? $p.fontFace ?? $d.font.face ?? $d.fontFace
        if (@($face -split ',').Trim(' ', '"', "'") -contains $RING_COLOR_FONT_FAMILY) { return 'color' }
        if ($face -cmatch $WT_FONT_FACE_NERD_FONT_FAMILY_NERD_FONT_OR_WORD_NF_NFM_NFP) { return 'slice8' }
    } catch { }
    return 'unicode'
}
if ($indicatorStyle -eq 'ring' -and $ringMode -eq 'auto') { $ringMode = Resolve-RingMode }
$profileName = $env:CLAUDE_PROFILE
if (-not $profileName -and $env:CLAUDE_CONFIG_DIR) {
    $leaf = Split-Path -Leaf $env:CLAUDE_CONFIG_DIR
    if ($leaf.StartsWith('.claude-')) { $profileName = $leaf.Substring('.claude-'.Length) }
}
$fableCache = Join-Path $cacheRoot 'claude-statusline/fable.json'

function Get-OAuthToken {
    if ($env:CLAUDE_CODE_OAUTH_TOKEN) { return $env:CLAUDE_CODE_OAUTH_TOKEN }
    $credentialPath = Join-Path $configDir '.credentials.json'
    if (Test-Path -LiteralPath $credentialPath) {
        try {
            $credentials = Get-Content -LiteralPath $credentialPath -Raw | ConvertFrom-Json
            return [string]($credentials.claudeAiOauth.accessToken ?? $credentials.accessToken)
        } catch { }
    }
    return ''
}

$nextRefreshFile = Join-Path (Split-Path -Parent $fableCache) 'next_refresh'
function Get-NextRefresh {
    $next = 0L
    if (Test-Path -LiteralPath $nextRefreshFile) { [void][int64]::TryParse((Get-Content -LiteralPath $nextRefreshFile -Raw), [ref]$next) }
    return $next
}

function Refresh-Fable {
    $token = Get-OAuthToken
    if (-not $token) { return }
    $cacheDir = Split-Path -Parent $fableCache
    New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
    $lock = Join-Path $cacheDir 'refresh.lock'
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    # A refresh killed mid-flight never reaches its finally block; reclaim a lock older than 60s.
    # ponytail: remove+create is not atomic; two renders racing on one stale lock can both refresh once.
    if ((Test-Path -LiteralPath $lock) -and ([DateTimeOffset]::UtcNow - (Get-Item -LiteralPath $lock).LastWriteTimeUtc).TotalSeconds -gt 60) {
        Remove-Item -LiteralPath $lock -Recurse -Force -ErrorAction SilentlyContinue
    }
    try { New-Item -ItemType Directory -Path $lock -ErrorAction Stop | Out-Null } catch { return }
    try {
        if ((Get-NextRefresh) -gt $now) { return }
        # Claim the slot before the request so a failure backs off instead of retrying on every render.
        Set-Content -LiteralPath $nextRefreshFile -Value ($now + $fableRefreshSeconds) -NoNewline
        # Parse the body ourselves: Invoke-RestMethod turns ISO-8601 strings (resets_at) into DateTime, and the [string] cast below would cache them in the local culture.
        $response = (Invoke-WebRequest -Uri ($env:CLAUDE_STATUSLINE_USAGE_URL ?? 'https://api.anthropic.com/api/oauth/usage') -Headers @{
            Authorization = "Bearer $token"
            'anthropic-beta' = 'oauth-2025-04-20'
            Accept = 'application/json'
            'User-Agent' = 'claude-code/claude-statusline'
        } -TimeoutSec 8).Content | ConvertFrom-Json -DateKind String
        $limits = if ($response.limits) { $response.limits } elseif ($response.cachedUsageUtilization.utilization.limits) { $response.cachedUsageUtilization.utilization.limits } else { @() }
        $limit = @($limits | Where-Object {
            $_.kind -eq 'weekly_scoped' -and
            ([string]($_.scope.model.display_name ?? $_.scope.model ?? $_.model)).StartsWith($fableModel, [System.StringComparison]::OrdinalIgnoreCase)
        }) | Select-Object -First 1
        $pct = if ($limit) { $limit.percent ?? $limit.used_percentage ?? $limit.utilization ?? $limit.usage_percentage } else { $response.fable.percent ?? $response.fable.used_percentage ?? $response.weekly_fable.percent ?? $response.weekly_fable.used_percentage ?? $response.seven_day_fable.percent ?? $response.seven_day_fable.used_percentage }
        $number = 0.0
        if ($null -ne $pct -and [double]::TryParse([string]$pct, [ref]$number)) {
            $cache = [ordered]@{ used_percentage = [double]$number; resets_at = [string]($limit.resets_at ?? $response.fable.resets_at); model = $fableModel; fetched_at = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
            $tmp = "$fableCache.tmp.$PID"
            $cache | ConvertTo-Json -Compress | Set-Content -LiteralPath $tmp -Encoding utf8
            Move-Item -LiteralPath $tmp -Destination $fableCache -Force
        }
    } catch {
        $retry = $_.Exception.Response.Headers.RetryAfter.Delta.TotalSeconds
        if ($retry -gt $fableRefreshSeconds) { Set-Content -LiteralPath $nextRefreshFile -Value ($now + [int64]$retry) -NoNewline }
    }
    finally { Remove-Item -LiteralPath $lock -Recurse -Force -ErrorAction SilentlyContinue }
}

if ($RefreshFable) { Refresh-Fable; exit 0 }
if (Test-Path -LiteralPath $fableCache) {
    try {
        $cached = Get-Content -LiteralPath $fableCache -Raw | ConvertFrom-Json
        $age = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [int64]$cached.fetched_at
        if ($age -ge 0 -and $age -le $fableMaxStale -and $null -ne $cached.used_percentage) {
            $fablePct = [int][math]::Round([double]$cached.used_percentage)
        }
    } catch { }
}

if (-not $env:CLAUDE_STATUSLINE_DISABLE_REFRESH) {
    if ((Get-NextRefresh) -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) {
        Start-Process -FilePath 'pwsh' -ArgumentList "-NoProfile -NonInteractive -File `"$PSCommandPath`" -RefreshFable" -WindowStyle Hidden
    }
}

$input_data = [Console]::In.ReadToEnd()

$ESC     = [char]27
$R       = "$ESC[0m"
$C_MODEL = "$ESC[1;38;5;75m"            # bold blue, as the Bash renderer
$C_LABEL = "$ESC[38;5;240m"             # dim gray labels
$C_SEP   = "$ESC[38;5;237m"             # separator pipe
$C_VAL   = "$ESC[38;5;243m"             # dim value text
$C_TRACK = "$ESC[48;2;76;76;76m"         # grey track behind a bar, the grey of the Bash renderer's rings
# NO_COLOR (https://no-color.org): plain text, as in the Bash renderer.
$noColor = [bool]$env:NO_COLOR
if ($noColor) { $R = ''; $C_MODEL = ''; $C_LABEL = ''; $C_SEP = ''; $C_VAL = '' }
# Ctrl+click links (OSC 8) over the 5h and 7d percentages (the N% inside the parentheses), built once. None under tmux, WSL or NO_COLOR, without the
# URL-handler marker, or unless the config dir is ~/.claude or ~/.claude-<name> (then &profile=<name>).
$id = ConvertFrom-StringData (Get-Content -Raw -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'config/identity.env'))
$link5 = ''; $link7 = ''; $linkClose = ''; $linkQuery = $null
$cfgFull = [IO.Path]::GetFullPath($configDir).TrimEnd('\', '/'); $homeFull = [IO.Path]::GetFullPath($HOME).TrimEnd('\', '/')
if ($cfgFull -eq [IO.Path]::Combine($homeFull, '.claude')) { $linkQuery = '' }
elseif ([IO.Path]::GetDirectoryName($cfgFull) -eq $homeFull -and [IO.Path]::GetFileName($cfgFull) -cmatch $CONFIG_DIR_LEAF_DOT_CLAUDE_HYPHEN_PROFILE_NAME_LETTERS_DIGITS_DOT_UNDERSCORE_HYPHEN) { $linkQuery = "&profile=$($Matches[1])" }
if ($null -ne $linkQuery -and -not ($env:TMUX -or $env:WSL_DISTRO_NAME -or $noColor) -and (Test-Path -LiteralPath (Join-Path $cfgFull "$($id.LAUNCHER_HOME)/url-handler"))) {
    $linkClose = "$ESC]8;;$ESC\"
    $link5 = "$ESC]8;id=bsl-5h;$($id.URL_SCHEME)://toggle?slot=5h$linkQuery$ESC\"
    $link7 = "$ESC]8;id=bsl-7d;$($id.URL_SCHEME)://toggle?slot=7d$linkQuery$ESC\"
}


function Get-CellColor([int]$pos) {
    if ($noColor) { return '' }
    # Integer division as in the Bash renderer: [int] would round half-to-even and land one step off the twin.
    if ($pos -le 50) {
        $r = 40  + [math]::Floor(180 * $pos / 50)
        $g = 170 - [math]::Floor(10  * $pos / 50)
        $b = 60  - [math]::Floor(60  * $pos / 50)
    } else {
        $p2 = $pos - 50
        $r = 220 - [math]::Floor(40  * $p2 / 50)
        $g = 160 - [math]::Floor(160 * $p2 / 50)
        $b = 0
    }
    return "$ESC[38;2;${r};${g};${b}m"
}

# The number always carries the heat colour of its bar tip, bar shown or not.
# $shown, when given, is the number to print in the colour of $p.
function Format-PctText([int]$p, [int]$shown = $p) {
    return "$(Get-CellColor $p)${shown}%${R}"
}

function Format-Bytes([long]$b) {
    if ($b -ge 1073741824) { return "{0:F1}G" -f ($b / 1073741824) }
    if ($b -ge 1048576)    { return "{0:F1}M" -f ($b / 1048576) }
    if ($b -ge 1024)       { return "{0:F1}K" -f ($b / 1024) }
    return "${b}B"
}

# $heat, when set, is the heat of the whole filled part: a gauge that drains is one colour, reddening as it shrinks.
function Get-Bar([int]$pct, [int]$width = 20, [int]$heat = -1) {
    $pct = [math]::Max(0, [math]::Min(100, $pct))
    # Eighths of a cell. The partial cell and the track share one background, so nothing shows between them. Any use at
    # all draws a sliver, and only 100% fills the bar. Without colour the track is drawn as ░.
    $n = [int][math]::Floor(($pct * $width * 8 + 50) / 100)
    if ($pct -gt 0 -and $n -eq 0) { $n = 1 }
    if ($pct -lt 100 -and $n -ge $width * 8) { $n = $width * 8 - 1 }
    $full = [int][math]::Floor($n / 8); $part = ('', '▏', '▎', '▍', '▌', '▋', '▊', '▉')[$n % 8]
    $drawn = $full + [int]($part -ne '')
    if ($noColor) { return ('█' * $full) + $part + ('░' * ($width - $drawn)) }
    $out = $C_TRACK
    for ($i = 0; $i -lt $drawn; $i++) {
        $pos = if ($heat -ge 0) { $heat } else { [int][math]::Floor($i * 100 / $width) }
        $out += "$(Get-CellColor $pos)$($i -lt $full ? '█' : $part)"
    }
    return $out + (' ' * ($width - $drawn)) + $R
}

function Get-Sep { return "${C_SEP} ● ${R}" }

# Get-Ring — the ring for $pct in $ringMode. lab5: grey remainder at U+FF000+p then the heat-coloured arc at U+FF080+p.
# color: one glyph with both colours in it, U+FF100+p, or U+FF180+used for a gauge that drains, drawn over its own cell and
# the space after it. NO_COLOR cannot reach colours inside a font, so it gets the unicode ring.
# slice8/unicode: the nearest step in the heat colour, except that only 0 % is empty and only 100 % is full.
# $heat, when set, is the heat of a gauge that drains. lab5 then empties clockwise from the top: the arc is the part gone,
# in grey, and the rest keeps the colour. The one-cell glyphs have no such mirror: they show the share left.
function Get-Ring([int]$pct, [int]$heat = -1) {
    $pct = [math]::Max(0, [math]::Min(100, $pct)); $drains = $heat -ge 0
    $hue = Get-CellColor ($drains ? $heat : $pct)
    if ($ringMode -eq 'color' -and -not $noColor) {
        return [char]::ConvertFromUtf32($drains ? $RING_COLOR_DRAIN_BASE_CODE_POINT_U_FF180 + 100 - $pct : $RING_COLOR_FILL_BASE_CODE_POINT_U_FF100 + $pct) + ' '
    }
    if ($ringMode -eq 'lab5') {
        if ($drains) { $pct = 100 - $pct }
        $rem = [char]::ConvertFromUtf32($RING_LAB5_REMAINDER_BASE_CODE_POINT_U_FF000 + $pct); $arc = [char]::ConvertFromUtf32($RING_LAB5_ARC_BASE_CODE_POINT_U_FF080 + $pct)
        if ($noColor) { return "$rem$arc" }
        $grey = "$ESC[38;2;${ringGrey};${ringGrey};${ringGrey}m"
        return $drains ? "$hue$rem$grey$arc$R" : "$grey$rem$hue$arc$R"
    }
    $set = if ($ringMode -eq 'slice8') { $RING_SLICE8_CODE_POINTS_MD_CIRCLE_OUTLINE_THEN_MD_CIRCLE_SLICE_1_TO_8 } else { $RING_UNICODE_CODE_POINTS_CIRCLE_EMPTY_QUARTER_HALF_THREE_QUARTERS_FULL }
    $n = $set.Count - 1
    $i = [int][math]::Floor(($pct * $n + 50) / 100)
    if ($pct -gt 0 -and $pct -lt 100) { $i = [math]::Min($n - 1, [math]::Max(1, $i)) }
    return "$hue$([char]::ConvertFromUtf32($set[$i]))$R"
}

# Fit state: $barsOff drops every bar; $scaleNum/$scaleDen shrink configured widths uniformly.
$script:barsOff = $false
$script:scaleNum = 1
$script:scaleDen = 1
function Get-FitBar([int]$pct, [int]$width, [int]$heat = -1) {
    if ($script:barsOff) { return '' }
    if ($indicatorStyle -eq 'ring') { return Get-Ring $pct $heat }
    return Get-Bar $pct ([math]::Max(1, [int][math]::Floor($width * $script:scaleNum / $script:scaleDen))) $heat
}
# Display cells of a rendered row: strip SGR, count chars (all glyphs used are single-width BMP).
# Wide (2-cell) code points: East Asian Wide/Fullwidth blocks and emoji presentation ranges; everything else is 1 cell.
function Test-Wide([int]$cp) {
    return (($cp -ge 0x1100 -and $cp -le 0x115F) -or ($cp -ge 0x2E80 -and $cp -le 0xA4CF -and $cp -ne 0x303F) -or ($cp -ge 0xAC00 -and $cp -le 0xD7A3) -or
            ($cp -ge 0xF900 -and $cp -le 0xFAFF) -or ($cp -ge 0xFE30 -and $cp -le 0xFE4F) -or ($cp -ge 0xFF00 -and $cp -le 0xFF60) -or ($cp -ge 0xFFE0 -and $cp -le 0xFFE6) -or
            ($cp -ge 0x1F300 -and $cp -le 0x1FAFF) -or ($cp -ge 0x20000 -and $cp -le 0x3FFFD))
}
function Get-Cells([string]$s) {
    $plain = ($s -replace "$ESC\[[0-9;]*m", '') -replace $ANSI_OSC8_HYPERLINK_SEQUENCE_ESC_RIGHT_BRACKET_8_PARAMS_URI_TERMINATED_BY_ST_OR_BEL, ''
    $n = 0
    for ($i = 0; $i -lt $plain.Length; $i++) {
        $cp = [char]::ConvertToUtf32($plain, $i)
        if ($cp -gt 0xFFFF) { $i++ }
        $n += (Test-Wide $cp) ? 2 : 1
    }
    return $n
}

# Parse JSON — no jq needed
$j       = $input_data | ConvertFrom-Json
$model   = if ($j.model.display_name) { $j.model.display_name } else { "Claude" }
$usedPct = $j.context_window.used_percentage
# The ctx count is Claude Code's own "N tokens": input (with cache reads and writes) plus the last response's output.
$inTok   = [long]$j.context_window.total_input_tokens
$totalIn = $inTok + [long]$j.context_window.total_output_tokens
$ctxSize = $j.context_window.context_window_size
$rl5h    = $j.rate_limits.five_hour.used_percentage
$rl7d    = $j.rate_limits.seven_day.used_percentage

# ---- values computed once; the fit loop below only assembles strings ----
$cwdText = $PWD.Path -replace [regex]::Escape($HOME), '~'
$cwdText = $cwdText -replace '\\', '/'
if ($cwdText.Length -gt 30) {
    $parts = $PWD.Path -split '[/\\]' | Where-Object { $_ -ne '' }
    $cwdText = if ($parts.Count -ge 2) { "…/$($parts[-2])/$($parts[-1])" } else { "/$($parts[-1])" }
}
function Format-BytesD([long]$b, [int]$d) {
    if ($b -ge 1073741824) { return ("{0:F$d}G" -f ($b / 1073741824)) }
    if ($b -ge 1048576)    { return ("{0:F$d}M" -f ($b / 1048576)) }
    if ($b -ge 1024)       { return ("{0:F$d}K" -f ($b / 1024)) }
    return "${b}B"
}
# Tokens use decimal units (1000), the way Claude Code counts them; a trailing .0 is dropped.
function Format-Tokens([long]$n, [int]$d) {
    $u = ''; $v = [double]$n
    if ($n -ge 1000000) { $v /= 1000000; $u = 'M' } elseif ($n -ge 1000) { $v /= 1000; $u = 'K' } else { $d = 0 }
    return (("{0:F$d}" -f $v) -replace '\.0$', '') + $u
}
$ctxPct = $null
if ($null -ne $usedPct -and $ctxSize -gt 0) {
    # total_input_tokens of context_window_size, rounded half up like the bash renderer, so it shares the printed total.
    # used_percentage is measured against the auto-compact window since Claude Code 2.1.336; it only gates the segment.
    $ctxPct = [int][math]::Floor(([double]$inTok * 200 + $ctxSize) / (2 * [double]$ctxSize))
    $ctxUsed1 = Format-Tokens $totalIn 1; $ctxUsed0 = Format-Tokens $totalIn 0
    $ctxTotal1 = Format-Tokens $ctxSize 1; $ctxTotal0 = Format-Tokens $ctxSize 0
}
# ---- compact slot: percentage left until auto-compact fires. $compactPct is the share used and sets the colour; the bar
# and the number show 100 minus it, as Claude Code counts: full and green, then shrinking and reddening. ----
# Auto-compact is off when DISABLE_COMPACT or DISABLE_AUTO_COMPACT is set, else as the first settings file that defines
# autoCompactEnabled says (project local, project, user), else on. The type test keeps an explicit false.
$compactOn = $true; $compactPct = $null; $trigger = 0L
if ($env:DISABLE_COMPACT -in '1', 'true', 'yes', 'on' -or $env:DISABLE_AUTO_COMPACT -in '1', 'true', 'yes', 'on') { $compactOn = $false }
else {
    $projectDir = $j.workspace.project_dir ?? $j.cwd ?? $PWD.Path
    foreach ($file in "$projectDir/.claude/settings.local.json", "$projectDir/.claude/settings.json", (Join-Path $configDir 'settings.json')) {
        if (-not (Test-Path -LiteralPath $file)) { continue }
        # -AsHashtable: settings may hold keys that differ only in case, which a PSCustomObject rejects.
        try { $value = (Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable)['autoCompactEnabled'] } catch { continue }
        if ($value -is [bool]) { $compactOn = $value; break }
    }
}
# The plugin's mod knows the token count where compaction fires (autoCompactThreshold) and leaves it in the cache, one
# file per session, or "off". That is the session's live state, so it beats the settings files above (/config, managed
# settings and --settings do not show there). Without it (an older Claude Code, a session just started) the count is
# worked out below.
if ($j.session_id -match $SESSION_ID_LETTERS_DIGITS_UNDERSCORE_HYPHEN_ONLY) {
    $handed = Join-Path $cacheRoot "claude-statusline/compact/$($j.session_id)"
    if (Test-Path -LiteralPath $handed) {
        $text = "$(Get-Content -LiteralPath $handed -Raw)".Trim()
        if ($text -ceq 'off') { $compactOn = $false }
        elseif ($text -match $NON_NEGATIVE_INTEGER_DIGITS_ONLY -and [long]::TryParse($text, [ref]$trigger) -and $trigger -gt 0) { $compactOn = $true }
    }
}
$reported = $trigger # the only count the label prints: a worked-out one can be far off while little is used
# Claude Code sends used_percentage: total_input_tokens as a whole percentage of the auto-compact window, not the window
# itself. Windows are round numbers, at most the context size, so take the roundest that yields this percentage. Compaction fires
# COMPACT_RESERVE_TOKENS + COMPACT_MARGIN_TOKENS below the window; CLAUDE_AUTOCOMPACT_PCT_OVERRIDE (a percentage of the
# window less the reserve) can only bring that forward. Measured on 2.1.354 against its "N% until auto-compact".
function Get-FloorDiv([long]$a, [long]$b) { return [long][math]::Floor([decimal]$a / $b) }
$p = $null -ne $usedPct ? [long][math]::Round([double]$usedPct) : 0L
if ($compactOn -and $trigger -eq 0 -and $null -ne $usedPct) {
    # A percentage that rounds to 0 says nothing about the window: use the context size.
    $window = [long]$ctxSize
    if ($p -gt 0 -and $inTok -gt 0) {
        foreach ($step in 100000, 50000, 10000, 5000, 1000, 1) {
            $window = (Get-FloorDiv ((Get-FloorDiv ($inTok * 100) $p) + (Get-FloorDiv $step 2)) $step) * $step
            if ($ctxSize -gt 0 -and $window -gt $ctxSize) { $window = [long]$ctxSize }
            if ($window -le 0) { continue }
            if ((Get-FloorDiv ($inTok * 200 + $window) (2 * $window)) -eq $p) { break }
        }
    }
    $trigger = $window - $COMPACT_RESERVE_TOKENS - $COMPACT_MARGIN_TOKENS
    $override = 0
    if ($env:CLAUDE_AUTOCOMPACT_PCT_OVERRIDE -match $NON_NEGATIVE_INTEGER_DIGITS_ONLY -and [int]::TryParse($env:CLAUDE_AUTOCOMPACT_PCT_OVERRIDE, [ref]$override) -and $override -ge 1 -and $override -le 100) {
        $trigger = [math]::Min($trigger, (Get-FloorDiv (($window - $COMPACT_RESERVE_TOKENS) * $override) 100))
    }
}
if ($compactOn -and $null -ne $usedPct) {
    # Round what is left, as Claude Code does, so the two always add up to 100.
    if ($trigger -le 0) { $compactPct = [int]$p } elseif ($totalIn -ge $trigger) { $compactPct = 100 }
    else { $compactPct = [int](100 - (Get-FloorDiv (($trigger - $totalIn) * 200 + $trigger) (2 * $trigger))) }
}
# displayCompactionWhenAutoIsOff=false: the slot leaves the list before any layout work.
if (-not $compactOn -and $cfg -and $cfg.displayCompactionWhenAutoIsOff -eq $false) { $segList = @($segList | Where-Object { $_ -ne 'compact' }) }
$diskPct = $null; $tmpPct = $null
if ($IsWindows) {
    $drive = Get-PSDrive C -ErrorAction SilentlyContinue
    if ($drive -and ($drive.Used + $drive.Free) -gt 0) {
        $diskPct = [int]($drive.Used * 100 / ($drive.Used + $drive.Free))
        $diskFree1 = Format-BytesD ([long]$drive.Free) 1; $diskFree0 = Format-BytesD ([long]$drive.Free) 0
    }
} else {
    $dfOut = (df -k / 2>$null | Select-Object -Last 1)
    if ($dfOut) {
        $parts = ($dfOut -split '\s+'); $dt = [long]$parts[1]; $da = [long]$parts[3]
        if ($dt -gt 0) { $diskPct = [int](($dt - $da) * 100 / $dt); $diskFree1 = Format-BytesD ($da * 1024) 1; $diskFree0 = Format-BytesD ($da * 1024) 0 }
    }
    $tfOut = (df -k /tmp 2>$null | Select-Object -Last 1)
    if ($tfOut -and (($tfOut -split '\s+')[0] -eq 'tmpfs')) {
        $parts = ($tfOut -split '\s+'); $tt = [long]$parts[1]; $ta = [long]$parts[3]
        if ($tt -gt 0) { $tmpPct = [int](($tt - $ta) * 100 / $tt); $tmpFree1 = Format-BytesD ($ta * 1024) 1; $tmpFree0 = Format-BytesD ($ta * 1024) 0 }
    }
}
$fivePct = if ($null -ne $rl5h) { [int][math]::Round($rl5h) } else { $null }
$sevenPct = if ($null -ne $rl7d) { [int][math]::Round($rl7d) } else { $null }
# Reset text per slot, once: resets_at rounded up to the minute, then clock (local 12-hour h:mma|p / day code + day of month
# + |h:mma|p) or countdown.
$nowEpoch = 0L
if (-not ($env:CLAUDE_STATUSLINE_NOW -match $NON_NEGATIVE_INTEGER_DIGITS_ONLY -and [long]::TryParse($env:CLAUDE_STATUSLINE_NOW, [ref]$nowEpoch))) { $nowEpoch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
function Get-ResetText($at, [string]$slot) {
    if (-not ($at -is [int] -or $at -is [long] -or $at -is [double] -or $at -is [decimal])) { return '' }
    if ($at -lt 0 -or $at -gt $RESETS_AT_LATEST_RENDERABLE_EPOCH_SECONDS_9999_12_31_23_59_00_UTC) { return '' }
    $up = [long]([math]::Ceiling([double]$at / 60) * 60)
    if ($resetsMode -eq 'clock') {
        $t = [DateTimeOffset]::FromUnixTimeSeconds($up).ToLocalTime(); $ic = [Globalization.CultureInfo]::InvariantCulture
        $h12 = $t.ToString('h:mm', $ic) + ($t.Hour -lt 12 ? 'a' : 'p')
        $s = if ($slot -eq '5h') { $h12 } else { $WEEKDAY_CODES_SUNDAY_FIRST_Su_M_T_W_R_F_Sa[[int]$t.DayOfWeek] + $t.ToString('dd|', $ic) + $h12 }
    } else {
        $m = [math]::Max(0L, [long][math]::Ceiling(($up - $nowEpoch) / 60.0))
        $s = if ($m -ge 1440) { "$([math]::Floor($m / 1440))d$([math]::Floor($m % 1440 / 60))h" } elseif ($m -ge 60) { "$([math]::Floor($m / 60))h$($m % 60)m" } else { "${m}m" }
    }
    return $s
}
# Appended to a 5h/7d slot's values: the reset text, if any and shown for that slot.
function Get-ResetTail([string]$text, [bool]$on) { if ($on -and $text) { return " ${C_VAL}${text}${R}" } else { return '' } }
$fiveTail = Get-ResetTail (Get-ResetText $j.rate_limits.five_hour.resets_at '5h') $fiveOn
$sevenTail = Get-ResetTail (Get-ResetText $j.rate_limits.seven_day.resets_at '7d') $sevenOn

# ---- exclusion ladder: ordered flags the builders consult; each step buys cells when nothing else fits ----
$defaultLadder = @('compact_int','compact_word','compact_no_count','resets','disk_label','compact_short','ctx_int','no_parens','disk_int','ctx_no_total','no_free','fable_short','disk_value','ctx_no_used','fable_label','fable_segment','seven_label','five_label','ctx_label','compact_label','compact_segment','seven_segment','five_segment')
$ladder = $defaultLadder; $fitRows = 1
if ($cfg) {
    if ($cfg.fit.ladder -is [array]) { $ladder = @($cfg.fit.ladder) }
    if ($cfg.fit.rows -in 1, 2) { $fitRows = [int]$cfg.fit.rows }
}
$script:F = @{}
function Get-Paren([string]$s) { if ($script:F['no_parens']) { return $s } else { return "($s)" } }
# A percentage in parentheses; $open, when set, links just the N%.
function Get-PctParen([int]$p, [string]$open) { $t = Format-PctText $p; if ($open) { $t = "$open$t$linkClose" }; return Get-Paren $t }
function Add-Bar([string]$top, [string]$bar) { if ($bar) { return ($top ? "$top $bar" : $bar) } else { return $top } }

# Builders fill $segTop (label + bar) and $segBot (values). A segment with both empty is omitted.
function Build {
    $script:segTop = [System.Collections.Generic.List[string]]::new()
    $script:segBot = [System.Collections.Generic.List[string]]::new()
    foreach ($s in $segList) {
        $top = ''; $bot = ''
        switch ($s) {
            'model' { $top = "${C_MODEL}${model}${R}" }
            'profile' { if ($profileName) { $top = "${C_LABEL}prof${R} ${C_VAL}${profileName}${R}" } }
            'cwd'   { $top = "${C_VAL}${cwdText}${R}" }
            'context' {
                if (-not $F['ctx_label']) { $top = "${C_LABEL}$($L['context'])${R}" }
                if ($null -ne $ctxPct) {
                    $top = Add-Bar $top (Get-FitBar $ctxPct $Wd['context'])
                    $used = $F['ctx_int'] ? $ctxUsed0 : $ctxUsed1; $total = $F['ctx_int'] ? $ctxTotal0 : $ctxTotal1
                    if (-not $F['ctx_no_used']) { $bot = "${C_VAL}${used}${R}" }
                    if (-not $F['ctx_no_total']) { $bot += "${C_VAL}$($bot ? '/' : '')${total}${R}" }
                    $bot += ($bot ? ' ' : '') + (Get-Paren (Format-PctText $ctxPct))
                } else { $top = Add-Bar $top (Get-FitBar 0 $Wd['context']) }
            }
            'compact' {
                # Off with its label gone would be a bare OFF, so the whole slot goes with the label.
                if ($F['compact_segment'] -or ($F['compact_label'] -and -not $compactOn)) { continue }
                if (-not $F['compact_label']) {
                    # Without a configured label it says where compaction fires, in five lengths (compact @ 367.0K, compact @ 367K,
                    # cpt @ 367K, compact, cpt); the count is Claude Code's own, or absent.
                    $lab = if ($L['compact']) { $L['compact'] }
                    elseif (-not $compactOn -or $reported -le 0 -or $F['compact_no_count']) { 'compact' }
                    else {
                        $count = if ($F['compact_int']) { "$(Get-FloorDiv ($reported + 500) 1000)K" } else { "$(Get-FloorDiv ($reported + 50) 1000).$(Get-FloorDiv (($reported + 50) % 1000) 100)K" }
                        "$($F['compact_word'] ? 'cpt' : 'compact') @ $count"
                    }
                    if ($F['compact_short'] -and $lab.Length -gt 3) { $lab = 'cpt' }
                    $top = "${C_LABEL}${lab}${R}"
                }
                if (-not $compactOn) { $bot = Get-Paren "${C_VAL}OFF${R}" }
                elseif ($null -ne $compactPct) { $top = Add-Bar $top (Get-FitBar (100 - $compactPct) $Wd['compact'] $compactPct); $bot = Get-Paren (Format-PctText $compactPct (100 - $compactPct)) }
                else { $top = Add-Bar $top (Get-FitBar 0 $Wd['compact']) }
            }
            { $_ -in 'disk', 'tmp' } {
                if ($s -eq 'disk') { $pct = $diskPct; $free1 = $diskFree1; $free0 = $diskFree0 } else { $pct = $tmpPct; $free1 = $tmpFree1; $free0 = $tmpFree0 }
                $lab = $L[$s]; $W = $Wd[$s]
                if ($null -eq $pct) { continue }
                if (-not $F['disk_label']) { $top = "${C_LABEL}${lab}${R}" }
                $top = Add-Bar $top (Get-FitBar $pct $W)
                if (-not $F['disk_value']) { $bot = "${C_VAL}$($F['disk_int'] ? $free0 : $free1)${R}"; if (-not $F['no_free']) { $bot += ' free' } }
            }
            'five_hour' {
                if ($null -eq $fivePct -or $F['five_segment']) { continue }
                if (-not $F['five_label']) { $top = "${C_LABEL}$($L['five_hour'])${R}" }
                $top = Add-Bar $top (Get-FitBar $fivePct $Wd['five_hour']); $bot = Get-PctParen $fivePct $link5
                if (-not $F['resets']) { $bot += $fiveTail }
            }
            'seven_day' {
                if ($null -eq $sevenPct -or $F['seven_segment']) { continue }
                if (-not $F['seven_label']) { $top = "${C_LABEL}$($L['seven_day'])${R}" }
                $top = Add-Bar $top (Get-FitBar $sevenPct $Wd['seven_day']); $bot = Get-PctParen $sevenPct $link7
                if (-not $F['resets']) { $bot += $sevenTail }
            }
            'fable' {
                if ($F['fable_segment']) { continue }
                if ($F['fable_label']) { } elseif ($F['fable_short']) { $top = "${C_LABEL}$($fableLabel.Substring(0, ([char]::IsHighSurrogate($fableLabel, 0) ? 2 : 1)))${R}" } else { $top = "${C_LABEL}${fableLabel}${R}" }
                if ($null -ne $fablePct) { $top = Add-Bar $top (Get-FitBar $fablePct $fableWidth); $bot = Get-Paren (Format-PctText $fablePct) }
                else { $top = Add-Bar $top (Get-FitBar 0 $fableWidth); $bot = Get-Paren 'n/a' }
            }
        }
        if (-not ($top + $bot)) { continue }
        $script:segTop.Add($top); $script:segBot.Add($bot)
    }
}
# flat: one row, "top bot" per segment. stacked: two rows, each segment padded to max(top,bot) so columns align.
function Assemble-Flat {
    $parts = for ($i = 0; $i -lt $segTop.Count; $i++) { $t = $segTop[$i]; $b = $segBot[$i]; $(if ($t -and $b) { "$t $b" } else { "$t$b" }) }
    $script:row1 = $parts -join (Get-Sep); $script:row2 = ''
}
function Assemble-Stacked {
    $r1 = @(); $r2 = @()
    for ($i = 0; $i -lt $segTop.Count; $i++) {
        $t = $segTop[$i]; $b = $segBot[$i]; $wt = Get-Cells $t; $wb = Get-Cells $b; $w = [math]::Max($wt, $wb)
        $r1 += $t + (' ' * ($w - $wt)); $r2 += $b + (' ' * ($w - $wb))
    }
    $script:row1 = $r1 -join (Get-Sep); $script:row2 = $r2 -join (Get-Sep)
    # Claude Code trims leading whitespace per row; pad row starts with U+2800 (renders blank, counts one cell).
    $script:row1 = [regex]::Replace($script:row1, '^ +', { param($m) [string]::new([char]0x2800, $m.Length) })
    $script:row2 = [regex]::Replace($script:row2, '^ +', { param($m) [string]::new([char]0x2800, $m.Length) })
}

# ---- fit pipeline: try flat then stacked at each stage; stop at the first that fits ----
# Appends the gap and the dot to row 1, once. The gap is what the row leaves over, at most INDICATOR_FULL_GAP_CELLS.
function Add-Dot {
    if (-not $dotOn -or $script:dotDone) { return }
    $script:dotDone = $true
    $gap = $INDICATOR_FULL_GAP_CELLS
    if ($budget -gt 0) { $gap = [math]::Max(0, [math]::Min($gap, $budget - (Get-Cells $script:row1) - 2)) }
    $script:row1 += (' ' * $gap) + $dot
}
# Gives up the noticeable gap; false when there is none left to give.
function Step-Squeeze { if ($script:keep -le 2) { return $false }; $script:keep = 2; return $true }
function Emit {
    Add-Dot
    [Console]::WriteLine($script:row1); if ($script:row2) { [Console]::WriteLine($script:row2) }
    if ($dotAck) { try { [IO.File]::WriteAllText($dotAck, '') } catch { } }
    exit 0
}
function Test-Fits { return ((Get-Cells $script:row1) -le ($budget - $script:keep)) }
function Try-Layouts { Build; Assemble-Flat; if (Test-Fits) { return $true }; if ($fitRows -ge 2) { Assemble-Stacked; if (Test-Fits) { return $true } }; return $false }
function Pad-Rows {
    Add-Dot
    $n = Get-Cells $script:row1; if ($n -lt $budget) { $script:row1 += ' ' * ($budget - $n) }
    if ($script:row2) { $n = Get-Cells $script:row2; if ($n -lt $budget) { $script:row2 += ' ' * ($budget - $n) } }
}

# ---- status dot: grey at rest, red while a mutating action is pending, green for indicator.done_seconds after it ----
# keep = cells the dot needs at the end of row 1: its two cells and the smallest gap still defended.
$dotOn = -not $env:CLAUDE_STATUSLINE_NO_INDICATOR -and -not ($cfg -and $cfg.indicator.enabled -is [bool] -and -not $cfg.indicator.enabled)
$script:dotDone = $false; $script:keep = 0; $dot = ''; $dotAck = ''; $budget = 0
function Start-IndicatorSettle([string]$sessionToken) {
    $p = @{ FilePath = (Get-Process -Id $PID).Path; ArgumentList = @('-NoProfile', '-NonInteractive', '-File', "`"$(Join-Path $PSScriptRoot 'resets-toggle.ps1')`"", '--settle', $sessionToken) }
    if ($IsWindows) { $p.WindowStyle = 'Hidden' } else { $p.RedirectStandardOutput = '/dev/null' }
    try { Start-Process @p } catch { }
}
if ($dotOn) {
    $script:keep = $INDICATOR_NOTICEABLE_GAP_CELLS + 2
    $indDir = Join-Path $cacheRoot 'claude-statusline/indicator'
    $nowSeconds = 0L
    if (-not ($env:CLAUDE_STATUSLINE_NOW -match $NON_NEGATIVE_INTEGER_DIGITS_ONLY -and [long]::TryParse($env:CLAUDE_STATUSLINE_NOW, [ref]$nowSeconds))) { $nowSeconds = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
    $stateFiles = @(Join-Path $indDir 'action')
    if ($j.session_id -match $SESSION_ID_LETTERS_DIGITS_UNDERSCORE_HYPHEN_ONLY) {
        $sessionState = Join-Path $indDir $j.session_id
        $stateFiles += $sessionState
        # A width change is an action too: this render shows it pending, --settle turns it green once the width stands.
        $cols = 0
        if ($env:COLUMNS -match $NON_NEGATIVE_INTEGER_DIGITS_ONLY) { $cols = [int]$env:COLUMNS } else { try { $cols = [Console]::WindowWidth } catch { $cols = 0 } }
        if ($cols -gt 0) {
            $colsFile = "$sessionState.cols"
            $prev = if (Test-Path -LiteralPath $colsFile) { "$(Get-Content -LiteralPath $colsFile -TotalCount 1)" } else { '' }
            if ($prev -ne "$cols") {
                try {
                    New-Item -ItemType Directory -Force -Path $indDir -ErrorAction Stop | Out-Null
                    [IO.File]::WriteAllText($colsFile, "$cols`n")
                    if ($prev) {
                        [IO.File]::WriteAllText($sessionState, "pending $nowSeconds $PID`n")
                        Start-IndicatorSettle "$($j.session_id):$PID"
                    }
                } catch { }
            }
        }
    }
    $colour = $C_SEP; $red = $false
    foreach ($f in $stateFiles) {
        if (-not (Test-Path -LiteralPath $f)) { continue }
        $kind, $t, $null = "$(Get-Content -LiteralPath $f -TotalCount 1)" -split ' ', 3
        if ($t -notmatch $NON_NEGATIVE_INTEGER_DIGITS_ONLY) { continue }
        if ($kind -ceq 'pending' -and ($nowSeconds - [long]$t) -lt $INDICATOR_STALE_PENDING_SECONDS) {
            $red = $true; $dotAck = Join-Path $indDir 'ack'
            if (-not $noColor) { $colour = "$ESC[38;5;196m" }
        } elseif ($kind -ceq 'done' -and -not $red -and $nowSeconds -lt [long]$t) {
            $dotAck = Join-Path $indDir 'ack'
            if (-not $noColor) { $colour = "$ESC[38;5;40m" }
        }
    }
    # The dot's own glyph is in the Windows Terminal ring font and in Statusline Dot.
    $glyph = $INDICATOR_FALLBACK_CODE_POINT_U_2B24
    if (($indicatorStyle -eq 'ring' -and $ringMode -eq 'color') -or (Test-Path -LiteralPath (Join-Path $HOME "Library/Fonts/$INDICATOR_FONT_FILE_NAME")) -or (Test-Path -LiteralPath (Join-Path $HOME ".local/share/fonts/$INDICATOR_FONT_FILE_NAME"))) { $glyph = $INDICATOR_CODE_POINT_U_FF200 }
    $dot = "$colour$([char]::ConvertFromUtf32($glyph)) $R" # the space is the glyph's second cell
}

$columns = 0
if ($env:COLUMNS -match '^\d+$') { $columns = [int]$env:COLUMNS }
# Native Windows without COLUMNS: the attached console's visible width (0 when no console is attached).
if ($columns -le 0) { try { $columns = [Console]::WindowWidth } catch { $columns = 0 } }
if ($columns -le 0) { Build; Assemble-Flat; Emit }
$budget = [math]::Max(1, $columns - $STATUS_LINE_AREA_HORIZONTAL_MARGIN_CELLS - $fitReserve)
# Stage 1: full bars.
if (Try-Layouts) { Emit }
# Stage 2: shrink bars uniformly. Walk the shared ratio down one cell at a time (stacked cells are bounded by their
# value row, so a bar cell does not always buy a column) and stop at the first ratio that fits or breaks the floor.
$widths = @(foreach ($s in $segList) {
    switch ($s) {
        'context' { $Wd['context'] }
        'compact' { if ($compactOn) { $Wd['compact'] } }
        'disk' { if ($null -ne $diskPct) { $Wd['disk'] } }
        'tmp' { if ($null -ne $tmpPct) { $Wd['tmp'] } }
        'five_hour' { if ($null -ne $fivePct) { $Wd['five_hour'] } }
        'seven_day' { if ($null -ne $sevenPct) { $Wd['seven_day'] } }
        'fable' { $Wd['fable'] }
    }
})
$total = ($widths | Measure-Object -Sum).Sum
# Rings do not shrink, so they are the last thing to give up: walk the whole ladder with rings on before falling
# through to the stages that drop the indicators.
if ($indicatorStyle -eq 'ring') {
    foreach ($step in $ladder) {
        if ($step -like '*_segment' -and (Step-Squeeze) -and (Try-Layouts)) { Pad-Rows; Emit }
        $script:F[$step] = $true; if (Try-Layouts) { Pad-Rows; Emit }
    }
    if ((Step-Squeeze) -and (Try-Layouts)) { Pad-Rows; Emit }
    $script:F = @{}; $total = 0
}
# Largest shared ratio in [floor, full] whose layout fits; fits is monotonic in the ratio, so binary search.
function Shrink-Layout([string]$layout) {
    $lo = 1; $hi = $total; $best = $null
    # A bar configured below the floor is exempt from it (it shrinks proportionally, minimum one cell).
    foreach ($w in $widths) { if ($w -lt $minBarCells) { continue }; $need = [int][math]::Ceiling($minBarCells * $total / $w); if ($need -gt $lo) { $lo = $need } }
    if ($lo -gt $hi) { $script:scaleNum = 1; $script:scaleDen = 1; return $false }
    $script:scaleDen = $total
    while ($lo -le $hi) {
        $mid = [int][math]::Floor(($lo + $hi) / 2); $script:scaleNum = $mid
        Build; if ($layout -eq 'flat') { Assemble-Flat } else { Assemble-Stacked }
        if (Test-Fits) { $best = $mid; $lo = $mid + 1 } else { $hi = $mid - 1 }
    }
    if ($null -eq $best) { $script:scaleNum = 1; $script:scaleDen = 1; return $false }
    $script:scaleNum = $best; Build; if ($layout -eq 'flat') { Assemble-Flat } else { Assemble-Stacked }; return $true
}
if ($total -gt 0) {
    if (Shrink-Layout 'flat') { Pad-Rows; Emit }
    if ($fitRows -ge 2 -and (Shrink-Layout 'stacked')) { Pad-Rows; Emit }
}
# Stage 2b: the words of the compact label go before any bar does.
if ($total -gt 0) {
    foreach ($step in 'compact_int', 'compact_word', 'compact_no_count') {
        if ($step -notin $ladder) { continue }
        $script:F[$step] = $true; if (Shrink-Layout 'flat') { Pad-Rows; Emit }
    }
    if (Step-Squeeze) {
        if (Shrink-Layout 'flat') { Pad-Rows; Emit }
        if ($fitRows -ge 2 -and (Shrink-Layout 'stacked')) { Pad-Rows; Emit }
    }
    $script:F = @{}
}
# Stage 3 (two rows only): keep the bars. Walk the ladder with bars at the best size that fits each step.
if ($fitRows -ge 2 -and $total -gt 0) {
    foreach ($step in $ladder) { $script:F[$step] = $true; if (Shrink-Layout 'stacked') { Pad-Rows; Emit } }
    $script:F = @{}
}
# Stage 4: bars gone; percentages carry the heat colour instead.
$script:scaleNum = 1; $script:scaleDen = 1; $script:barsOff = $true
if (Try-Layouts) { Pad-Rows; Emit }
# Stage 5: exclusion ladder again without bars, one step at a time, re-measured after each.
foreach ($step in $ladder) {
    if ($step -like '*_segment' -and (Step-Squeeze) -and (Try-Layouts)) { Pad-Rows; Emit }
    $script:F[$step] = $true; if (Try-Layouts) { Pad-Rows; Emit }
}
# Floor: nothing left to give; Claude Code truncates the overflow. The dot is never dropped, so segments go from the
# end until it fits.
Build; Assemble-Flat
if ($dotOn) {
    [void](Step-Squeeze)
    while (-not (Test-Fits)) {
        if ($segTop.Count -le 1) { $script:row1 = ''; break }
        $script:segTop.RemoveAt($segTop.Count - 1); $script:segBot.RemoveAt($segBot.Count - 1); Assemble-Flat
    }
}
Emit
