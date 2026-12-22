#!/usr/bin/env pwsh
# Reset-toggle constants contract (PowerShell side): same cases as tests/test-constants.sh against constants.ps1.
param(
    [Alias('h')][switch]$Help
)

function Usage { 'Usage: test-constants.ps1 [-h|--help]' }
if ($Help) { Usage; exit 0 }
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config/constants.ps1')
function Fail([string]$msg) { [Console]::Error.WriteLine("FAIL: $msg"); exit 1 }
function Vis([string]$s) { $s.Replace([string][char]27, '<ESC>').Replace([string][char]7, '<BEL>') }

# Values.
if ($WEEKDAY_CODES_SUNDAY_FIRST_Su_M_T_W_R_F_Sa.Count -ne 7 -or ($WEEKDAY_CODES_SUNDAY_FIRST_Su_M_T_W_R_F_Sa -join ' ') -cne 'Su M T W R F Sa') { Fail 'day codes' }
if ($RESETS_COUNTDOWN_STATUS_LINE_REFRESH_INTERVAL_SECONDS -ne 60) { Fail 'refresh interval' }
if ($RESETS_TOGGLE_DEFAULT_KEY_CHORD_CTRL_X_THEN_R -cne 'ctrl+x r') { Fail 'default chord' }
if ((($RING_SLICE8_CODE_POINTS_MD_CIRCLE_OUTLINE_THEN_MD_CIRCLE_SLICE_1_TO_8 | ForEach-Object { '0x{0:X}' -f $_ }) -join ' ') -cne '0xF0766 0xF0A9E 0xF0A9F 0xF0AA0 0xF0AA1 0xF0AA2 0xF0AA3 0xF0AA4 0xF0AA5') { Fail 'slice8 code points' }
if ((($RING_UNICODE_CODE_POINTS_CIRCLE_EMPTY_QUARTER_HALF_THREE_QUARTERS_FULL | ForEach-Object { '0x{0:X}' -f $_ }) -join ' ') -cne '0x25CB 0x25D4 0x25D1 0x25D5 0x25CF') { Fail 'unicode ring code points' }
if ($RING_LAB5_REMAINDER_BASE_CODE_POINT_U_FF000 -ne 0xFF000 -or $RING_LAB5_ARC_BASE_CODE_POINT_U_FF080 -ne 0xFF080) { Fail 'lab5 bases' }
if ($RING_COLOR_FONT_FAMILY -cne 'Statusline Rings Win' -or $RING_COLOR_FILL_BASE_CODE_POINT_U_FF100 -ne 0xFF100 -or $RING_COLOR_DRAIN_BASE_CODE_POINT_U_FF180 -ne 0xFF180) { Fail 'color ring' }
# Nerd Font family names (PASS on the negatives = not matched).
$nf = $WT_FONT_FACE_NERD_FONT_FAMILY_NERD_FONT_OR_WORD_NF_NFM_NFP
foreach ($ok in 'VictorMono Nerd Font Mono', 'FiraCode Nerd Font', 'Cascadia Code NF', 'JetBrainsMono NFM', 'CaskaydiaCove NFP', 'Cascadia Mono, Hack Nerd Font') { if ($ok -cnotmatch $nf) { Fail "nerd font not matched: $ok" } }
$wt = 'C:\Program Files\WindowsApps\Microsoft.WindowsTerminalPreview_1.26.3522.0_x64__8wekyb3d8bbwe\WindowsTerminal.exe'
if ($wt -cnotmatch $WT_PACKAGED_EXE_PATH_WINDOWSAPPS_PACKAGE_NAME_THEN_PUBLISHER_ID -or "$($Matches[1])_$($Matches[2])" -cne 'Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe') { Fail 'Windows Terminal package path' }
if ('C:\tools\terminal\WindowsTerminal.exe' -cmatch $WT_PACKAGED_EXE_PATH_WINDOWSAPPS_PACKAGE_NAME_THEN_PUBLISHER_ID) { Fail 'negative: unpackaged Windows Terminal matched' }
foreach ($bad in 'Cascadia Mono', 'UNFOLD Mono', 'Consolas', 'Statusline Rings Lab5', 'NFX Mono') { if ($bad -cmatch $nf) { Fail "negative: nerd font matched: $bad" } }

# Toggle URL: full match, slot 5h|7d, optional profile (PASS on the negatives = rejected).
$url = $RESETS_TOGGLE_URL_SCHEME_TOGGLE_SLOT_5H_OR_7D_OPTIONAL_PROFILE_FULL_MATCH
foreach ($ok in 'claude-statusline://toggle?slot=5h', 'claude-statusline://toggle/?slot=7d', 'claude-statusline://toggle?slot=5h&profile=work-2.a_b') {
    if ($ok -cnotmatch $url) { Fail "url rejected: $ok" }
}
foreach ($bad in 'claude-statusline://toggle?slot=1h', 'claude-statusline://toggle?slot=5h&profile=', 'claude-statusline://toggle?slot=5h&profile=a/b',
                 'claude-statusline://toggle?slot=5h&x=1', 'claude-statusline://toggle?slot=5h;ls', 'xclaude-statusline://toggle?slot=5h',
                 "claude-statusline://toggle?slot=5h`ntail", 'other://toggle?slot=5h', 'claude-statusline://toggle') {
    if ($bad -cmatch $url) { Fail "negative: url accepted: $bad" }
}

# OSC 8: the whole sequence matches in both terminators; SGR and unterminated forms do not.
$osc = $ANSI_OSC8_HYPERLINK_SEQUENCE_ESC_RIGHT_BRACKET_8_PARAMS_URI_TERMINATED_BY_ST_OR_BEL
$esc = [string][char]27; $bel = [string][char]7
foreach ($seq in "$esc]8;id=bsl-5h;claude-statusline://toggle?slot=5h$esc\", "$esc]8;;$esc\", "$esc]8;id=bsl-7d;claude-statusline://toggle?slot=7d&profile=w$bel", "$esc]8;;$bel") {
    $m = [regex]::Match($seq, $osc)
    if (-not $m.Success -or $m.Value -cne $seq) { Fail "osc8 not matched whole: $(Vis $seq)" }
}
foreach ($bad in "$esc[31m", "$esc]8;id=x;uri-unterminated", 'plain') {
    if ($bad -match $osc) { Fail "negative: osc8 matched: $(Vis $bad)" }
}
# Stripping a whole styled slot leaves only its text.
$s = "$esc[2mfive $esc]8;id=bsl-5h;claude-statusline://toggle?slot=5h$esc\[25%]$esc]8;;$esc\$esc[0m"
if (($s -replace $osc, '') -cne "$esc[2mfive [25%]$esc[0m") { Fail "strip: $(Vis ($s -replace $osc, ''))" }

# Twin parity: the same constant names in both files.
$namesSh = (Get-Content (Join-Path $root 'config/constants.sh') | ForEach-Object { if ($_ -match '^([A-Z0-9_]+)=') { $Matches[1] } } | Sort-Object) -join ' '
$namesPs1 = (Get-Content (Join-Path $root 'config/constants.ps1') | ForEach-Object { if ($_ -match '^\$([A-Z0-9_]+) = ') { $Matches[1] } } | Sort-Object) -join ' '
if ($namesSh -cne $namesPs1) { Fail "constants.sh and constants.ps1 differ:`n sh : $namesSh`n ps1: $namesPs1" }

'ok'
