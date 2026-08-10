param(
    [ValidateSet('idle', 'thinking', 'working', 'waiting', 'done', 'gone')]
    [string]$State,
    [switch]$Launch
)

$ErrorActionPreference = 'Stop'

if ($env:CODEX_PET_DATA_DIR) {
    $petDir = [IO.Path]::GetFullPath($env:CODEX_PET_DATA_DIR)
} else {
    $petDir = Join-Path $env:USERPROFILE '.codex\pet'
}
$sessionsDir = Join-Path $petDir 'sessions'
if (-not (Test-Path -LiteralPath $sessionsDir)) {
    $null = New-Item -ItemType Directory -Path $sessionsDir -Force
}

if (-not ('CodexPet.WindowCapture' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace CodexPet {
    public static class WindowCapture {
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr window, StringBuilder text, int count);

        public static string GetTitle(IntPtr window) {
            var value = new StringBuilder(512);
            GetWindowText(window, value, value.Capacity);
            return value.ToString();
        }
    }
}
'@
}

function Start-PetUi {
    $uiScript = Join-Path $PSScriptRoot 'pet-ui.ps1'
    $powerShell = Join-Path $PSHOME 'powershell.exe'
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $powerShell
    $info.Arguments = '-NoProfile -STA -ExecutionPolicy Bypass -File "' + $uiScript.Replace('"', '\"') + '"'
    # Shell execution detaches the long-running WinForms process from the hook's
    # stdio pipes. Otherwise Codex waits for the pet window to exit before it
    # considers SessionStart complete.
    $info.UseShellExecute = $true
    $info.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
    $info.WorkingDirectory = $PSScriptRoot
    $null = [Diagnostics.Process]::Start($info)
}

if ($Launch) {
    try { Start-PetUi } catch { }
}

$raw = [Console]::In.ReadToEnd()
$event = $null
if (-not [string]::IsNullOrWhiteSpace($raw)) {
    try { $event = $raw | ConvertFrom-Json } catch { $event = $null }
}

$sessionId = if ($event -and $event.session_id) { [string]$event.session_id } else { 'default' }
$safeId = $sessionId -replace '[\\/:*?"<>|]', '_'
if ([string]::IsNullOrWhiteSpace($safeId)) { $safeId = 'default' }
$sessionFile = Join-Path $sessionsDir ($safeId + '.json')
$eventName = if ($event -and $event.hook_event_name) { [string]$event.hook_event_name } else { '?' }
$now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0

$shortId = $safeId.Substring(0, [Math]::Min(8, $safeId.Length))
$logLine = '{0:F3}  {1} -> {2}  {3}' -f $now, $eventName, $State, $shortId
Add-Content -LiteralPath (Join-Path $petDir 'hook.log') -Value $logLine -Encoding UTF8

if ($State -eq 'gone') {
    Remove-Item -LiteralPath $sessionFile -Force -ErrorAction SilentlyContinue
    exit 0
}

$previous = $null
if (Test-Path -LiteralPath $sessionFile -PathType Leaf) {
    try { $previous = [IO.File]::ReadAllText($sessionFile) | ConvertFrom-Json } catch { $previous = $null }
}

$windowHandle = if ($previous -and $previous.window_handle) { [long]$previous.window_handle } else { 0L }
$windowProcessId = if ($previous -and $previous.window_process_id) { [uint32]$previous.window_process_id } else { [uint32]0 }
$windowTitle = if ($previous -and $previous.window_title) { [string]$previous.window_title } else { '' }

# Session start and prompt submission occur while the user is in the terminal,
# so they are the safest moments to remember the exact terminal window.
if ($State -eq 'idle' -or $State -eq 'thinking' -or $windowHandle -eq 0) {
    $window = [CodexPet.WindowCapture]::GetForegroundWindow()
    if ($window -ne [IntPtr]::Zero) {
        [uint32]$capturedProcessId = 0
        $null = [CodexPet.WindowCapture]::GetWindowThreadProcessId($window, [ref]$capturedProcessId)
        $windowHandle = $window.ToInt64()
        $windowProcessId = $capturedProcessId
        $windowTitle = [CodexPet.WindowCapture]::GetTitle($window)
    }
}

$cwd = if ($event -and $event.cwd) { [string]$event.cwd } else { (Get-Location).Path }
$project = if ($cwd) { Split-Path -Path $cwd -Leaf } else { '' }
$transcript = if ($event -and $event.transcript_path) { [string]$event.transcript_path } else { '' }

$record = [ordered]@{
    session_id = $sessionId
    state = $State
    project = $project
    cwd = $cwd
    at = $now
    transcript_path = $transcript
    window_handle = $windowHandle
    window_process_id = $windowProcessId
    window_title = $windowTitle
}

$tempFile = Join-Path $sessionsDir ('.' + $safeId + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
try {
    $utf8 = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($tempFile, ($record | ConvertTo-Json -Compress), $utf8)
    Move-Item -LiteralPath $tempFile -Destination $sessionFile -Force
} finally {
    Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
}
