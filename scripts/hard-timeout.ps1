#!/usr/bin/env pwsh
# Dot-sourced by statusline-command.ps1 (the renderer, and so also the launcher that runs it in-process).
# Gives the process a hard wall-clock limit: when it expires the process kills itself. A render normally
# takes well under a second; without a limit a render that waits for a stdin EOF that never comes (client
# gone, or another process holding the pipe open) lives on, and on adagio (INC-2026-12-013) twelve of them
# piled up for 60 to 200 hours.
#
# The kill is a plain .NET delegate (Process.Kill) on a CancellationToken timer, deliberately NOT a
# PowerShell scriptblock: a scriptblock callback on a thread-pool thread has no runspace and crashes the
# host. It fires from a timer thread, so it works while the main thread is blocked in [Console]::In.
# Stdin EOF needs no code: [Console]::In.ReadToEnd() returns at once and the render completes and exits.
#
# CLAUDE_STATUSLINE_TIMEOUT_SEC: seconds (default 20; 0 disables). Must exceed the 8 s usage-API request.

$script:HardTimeoutSeconds = 20.0
if ($env:CLAUDE_STATUSLINE_TIMEOUT_SEC) {
    # TryParse zeroes its out argument on failure, so parse into a temp: an invalid value keeps the 20 s default.
    $hardParsed = 0.0
    if ([double]::TryParse($env:CLAUDE_STATUSLINE_TIMEOUT_SEC, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$hardParsed) -and $hardParsed -ge 0) { $script:HardTimeoutSeconds = $hardParsed }
    else { [Console]::Error.WriteLine("claude-statusline: ignoring invalid CLAUDE_STATUSLINE_TIMEOUT_SEC='$($env:CLAUDE_STATUSLINE_TIMEOUT_SEC)'; using $($script:HardTimeoutSeconds) s") }
}
if ($script:HardTimeoutSeconds -gt 0) {
    $hardSelf = [System.Diagnostics.Process]::GetCurrentProcess()
    $hardKill = [Delegate]::CreateDelegate([Action], $hardSelf, [System.Diagnostics.Process].GetMethod('Kill', [Type[]]@()))
    $script:HardTimeoutSource = [System.Threading.CancellationTokenSource]::new()  # script scope keeps it alive
    [void]$script:HardTimeoutSource.Token.Register($hardKill)
    $script:HardTimeoutSource.CancelAfter([TimeSpan]::FromSeconds($script:HardTimeoutSeconds))
}
