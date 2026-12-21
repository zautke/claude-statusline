#!/usr/bin/env pwsh
# Hard timeout (INC-2026-12-013): a renderer whose stdin is never closed kills itself at the limit; one whose
# stdin closes (EOF) exits at once without waiting for it; the limit can be disabled.
param(
    [Alias('h')][switch]$Help
)

function Usage { 'Usage: test-hard-timeout.ps1 [-h|--help]' }
if ($Help) { Usage; exit 0 }
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$Renderer = Join-Path $Root 'scripts/statusline-command.ps1'
$Tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("bsl-timeout-" + [guid]::NewGuid())
New-Item -ItemType Directory -Force $Tmp | Out-Null
function Fail([string]$msg) { [Console]::Error.WriteLine("FAIL: $msg"); exit 1 }

# Start the renderer with an isolated home/config/cache and an OPEN stdin pipe. Returns the process.
function Start-Renderer([hashtable]$extraEnv = @{}) {
    $psi = [System.Diagnostics.ProcessStartInfo]::new('pwsh')
    foreach ($a in '-NoProfile', '-NonInteractive', '-File', $Renderer) { $psi.ArgumentList.Add($a) }
    $psi.WorkingDirectory = $Tmp
    foreach ($k in 'HOME', 'USERPROFILE') { $psi.Environment[$k] = $Tmp }
    $psi.Environment['CLAUDE_CONFIG_DIR'] = $Tmp; $psi.Environment['XDG_CACHE_HOME'] = $Tmp
    $psi.Environment['CLAUDE_STATUSLINE_DISABLE_REFRESH'] = '1'; $psi.Environment['NO_COLOR'] = '1'
    foreach ($k in $extraEnv.Keys) { $psi.Environment[$k] = [string]$extraEnv[$k] }
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    return [System.Diagnostics.Process]::Start($psi)
}

try {
    # 1. NEGATIVE control: limit disabled, stdin held open -> the renderer is still alive after 6 s (the leak).
    $p = Start-Renderer @{ CLAUDE_STATUSLINE_TIMEOUT_SEC = '0' }
    try {
        if ($p.WaitForExit(6000)) { Fail "control exited by itself (code $($p.ExitCode)): the open-stdin hang is not reproduced" }
    } finally { $p.Kill() }

    # 2. Hard timeout: same open stdin, limit 2 s -> the process kills itself well inside 15 s.
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Renderer @{ CLAUDE_STATUSLINE_TIMEOUT_SEC = '2' }
    try {
        if (-not $p.WaitForExit(15000)) { Fail 'renderer with a 2 s limit still alive after 15 s' }
        if ($p.ExitCode -eq 0) { Fail 'timed-out renderer exited 0: it finished instead of being killed' }
    } finally { if (-not $p.HasExited) { $p.Kill() } }

    # 3. Stdin EOF: closing stdin ends the render promptly and cleanly, long before the default 20 s limit.
    $p = Start-Renderer
    $p.StandardInput.Close()
    try {
        if (-not $p.WaitForExit(15000)) { Fail 'renderer did not exit within 15 s of stdin EOF' }
        if ($p.ExitCode -ne 0) { Fail "EOF exit code $($p.ExitCode); stderr: $($p.StandardError.ReadToEnd())" }
    } finally { if (-not $p.HasExited) { $p.Kill() } }
    # 4. Malformed override ('20s') must not disable the watchdog: it keeps the default. The default is lowered
    #    to 2 s in a temp copy of the script so the test stays short; a hung child must still be killed.
    $src = Get-Content -LiteralPath (Join-Path $Root 'scripts/hard-timeout.ps1') -Raw
    $low = $src.Replace('$script:HardTimeoutSeconds = 20.0', '$script:HardTimeoutSeconds = 2.0')
    if ($low -eq $src) { Fail 'default-timeout line not found in hard-timeout.ps1; update test 4' }
    $lowPath = Join-Path $Tmp 'hard-timeout-low.ps1'
    Set-Content -LiteralPath $lowPath -Value $low
    $psi = [System.Diagnostics.ProcessStartInfo]::new('pwsh')
    foreach ($a in '-NoProfile', '-NonInteractive', '-Command', ". '$lowPath'; Start-Sleep -Seconds 60") { $psi.ArgumentList.Add($a) }
    $psi.Environment['CLAUDE_STATUSLINE_TIMEOUT_SEC'] = '20s'
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    try {
        if (-not $p.WaitForExit(15000)) { Fail "invalid CLAUDE_STATUSLINE_TIMEOUT_SEC='20s' disabled the watchdog (hung child still alive after 15 s)" }
        if ($p.ExitCode -eq 0) { Fail 'invalid-override child exited 0: it finished instead of being killed' }
    } finally { if (-not $p.HasExited) { $p.Kill() } }
    Write-Output 'PASS: test-hard-timeout.ps1 (open-stdin control hangs; limit kills it; EOF exits 0; invalid override keeps default)'
} finally {
    Remove-Item -LiteralPath $Tmp -Recurse -Force -ErrorAction SilentlyContinue
}
