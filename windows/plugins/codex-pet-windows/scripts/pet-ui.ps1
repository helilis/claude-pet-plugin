param([switch]$SmokeTest)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if (-not ('CodexPet.WindowFocus' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace CodexPet {
    public static class WindowFocus {
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] public static extern bool IsWindow(IntPtr window);
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] public static extern bool IsIconic(IntPtr window);
        [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr window, int command);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
        [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr window);
        [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr window, uint flags);
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
        [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr window, StringBuilder text, int count);
        [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint attach, uint attachTo, bool value);
        [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();

        public static long RootHandle(long handle) {
            var window = new IntPtr(handle);
            if (window == IntPtr.Zero) return 0;
            var root = GetAncestor(window, 2);
            return (root == IntPtr.Zero ? window : root).ToInt64();
        }

        public static string ClassName(long handle) {
            var text = new StringBuilder(256);
            GetClassName(new IntPtr(RootHandle(handle)), text, text.Capacity);
            return text.ToString();
        }

        public static bool IsPreferredTerminal(long handle) {
            var name = ClassName(handle);
            return name.Equals("CASCADIA_HOSTING_WINDOW_CLASS", StringComparison.OrdinalIgnoreCase)
                || name.Equals("ConsoleWindowClass", StringComparison.OrdinalIgnoreCase)
                || name.Equals("VirtualConsoleClass", StringComparison.OrdinalIgnoreCase)
                || name.IndexOf("mintty", StringComparison.OrdinalIgnoreCase) >= 0
                || name.IndexOf("PuTTY", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        public static bool Activate(long handle) {
            var window = new IntPtr(RootHandle(handle));
            if (window == IntPtr.Zero || !IsWindow(window)) return false;
            if (IsIconic(window)) ShowWindowAsync(window, 9);
            uint processId;
            uint targetThread = GetWindowThreadProcessId(window, out processId);
            uint currentThread = GetCurrentThreadId();
            bool attached = targetThread != 0 && targetThread != currentThread && AttachThreadInput(currentThread, targetThread, true);
            try {
                BringWindowToTop(window);
                return SetForegroundWindow(window);
            } finally {
                if (attached) AttachThreadInput(currentThread, targetThread, false);
            }
        }
    }
}
'@
}

if (-not ('CodexPet.SpriteRenderer' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace CodexPet {
    public static class SpriteRenderer {
        public static Bitmap RenderColorKey(Image source, int width, int height, Color key, byte alphaThreshold) {
            var output = new Bitmap(width, height, PixelFormat.Format32bppArgb);
            using (var graphics = Graphics.FromImage(output)) {
                graphics.Clear(Color.Transparent);
                graphics.CompositingMode = CompositingMode.SourceCopy;
                graphics.CompositingQuality = CompositingQuality.HighQuality;
                graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
                graphics.PixelOffsetMode = PixelOffsetMode.HighQuality;
                graphics.SmoothingMode = SmoothingMode.HighQuality;

                double scale = Math.Min((double)width / source.Width, (double)height / source.Height);
                int drawWidth = Math.Max(1, (int)Math.Round(source.Width * scale));
                int drawHeight = Math.Max(1, (int)Math.Round(source.Height * scale));
                int left = (width - drawWidth) / 2;
                int top = (height - drawHeight) / 2;
                graphics.DrawImage(source, new Rectangle(left, top, drawWidth, drawHeight));
            }

            var bounds = new Rectangle(0, 0, output.Width, output.Height);
            var data = output.LockBits(bounds, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
            try {
                int byteCount = Math.Abs(data.Stride) * data.Height;
                var pixels = new byte[byteCount];
                Marshal.Copy(data.Scan0, pixels, 0, byteCount);
                for (int y = 0; y < data.Height; y++) {
                    int row = y * data.Stride;
                    for (int x = 0; x < data.Width; x++) {
                        int offset = row + x * 4;
                        if (pixels[offset + 3] < alphaThreshold) {
                            pixels[offset] = key.B;
                            pixels[offset + 1] = key.G;
                            pixels[offset + 2] = key.R;
                        }
                        pixels[offset + 3] = 255;
                    }
                }
                Marshal.Copy(pixels, 0, data.Scan0, byteCount);
            } finally {
                output.UnlockBits(data);
            }
            return output;
        }
    }
}
'@ -ReferencedAssemblies System.Drawing
}

$script:Text = @'
{
  "idle":"\u7a7a\u95f2",
  "thinking":"\u601d\u8003\u4e2d",
  "working":"\u5e72\u6d3b\u4e2d",
  "waiting":"\u7b49\u5f85\u786e\u8ba4",
  "done":"\u5b8c\u6210",
  "standby":"\u5f85\u547d",
  "session":"\u4f1a\u8bdd",
  "quit":"\u9000\u51fa\u5ba0\u7269",
  "focus":"\u70b9\u51fb\u5207\u6362\u5230\u8be5\u4f1a\u8bdd\u7684\u7ec8\u7aef"
}
'@ | ConvertFrom-Json

$script:Emoji = @'
{
  "idle":"\ud83d\ude0c",
  "thinking":"\ud83e\udd14",
  "working":"\ud83e\udd39\ud83c\udffb\u200d\u2642\ufe0f",
  "waiting":"\u2757",
  "done":"\u2705",
  "default":"\ud83d\udc31"
}
'@ | ConvertFrom-Json

$script:Folders = @'
{
  "idle":"\u7a7a\u95f2",
  "thinking":"\u601d\u8003",
  "working":"\u5e72\u6d3b",
  "waiting":"\u7b49\u5f85\u786e\u8ba4",
  "done":"\u5b8c\u6210"
}
'@ | ConvertFrom-Json

if ($env:CODEX_PET_DATA_DIR) {
    $script:PetDir = [IO.Path]::GetFullPath($env:CODEX_PET_DATA_DIR)
} else {
    $script:PetDir = Join-Path $env:USERPROFILE '.codex\pet'
}
$script:SessionsDir = Join-Path $script:PetDir 'sessions'
if (-not (Test-Path -LiteralPath $script:SessionsDir)) {
    $null = New-Item -ItemType Directory -Path $script:SessionsDir -Force
}

function Get-StateEmoji([string]$State) {
    $property = $script:Emoji.PSObject.Properties[$State]
    if ($null -ne $property) { return [string]$property.Value }
    return [string]$script:Emoji.default
}

function Get-StateLabel([string]$State) {
    $property = $script:Text.PSObject.Properties[$State]
    if ($null -ne $property) { return [string]$property.Value }
    return [string]$script:Text.standby
}

function Get-StatePriority([string]$State) {
    switch ($State) {
        'waiting' { return 5 }
        'working' { return 4 }
        'thinking' { return 3 }
        'done' { return 2 }
        'idle' { return 1 }
        default { return 0 }
    }
}

function Get-TranscriptTitle([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $title = $null
    try {
        foreach ($line in [IO.File]::ReadLines($Path)) {
            if ($line.Contains('"type":"custom-title"')) {
                try {
                    $item = $line | ConvertFrom-Json
                    if ($item.customTitle) { $title = [string]$item.customTitle }
                } catch { }
            }
        }
    } catch { }
    return $title
}

function Get-PetSessions {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0
    $result = @()
    foreach ($file in @(Get-ChildItem -LiteralPath $script:SessionsDir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        try {
            $item = [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json
            if (($now - [double]$item.at) -gt 1800) {
                Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
                continue
            }
            $id = if ($item.session_id) { [string]$item.session_id } else { $file.BaseName }
            if (-not $script:TitleFetchedAt.ContainsKey($id) -or ($now - [double]$script:TitleFetchedAt[$id]) -ge 15) {
                $title = Get-TranscriptTitle ([string]$item.transcript_path)
                if ($title) { $script:TitleCache[$id] = $title }
                $script:TitleFetchedAt[$id] = $now
            }
            $displayName = if ($script:TitleCache.ContainsKey($id)) {
                [string]$script:TitleCache[$id]
            } elseif ($item.project) {
                [string]$item.project
            } else {
                [string]$script:Text.session
            }
            if ($displayName.Length -gt 13) { $displayName = $displayName.Substring(0, 13) + [char]0x2026 }
            $item | Add-Member -NotePropertyName display_name -NotePropertyValue $displayName -Force
            $windowHandle = if ($item.window_handle) { [long]$item.window_handle } else { 0L }
            $rootHandle = if ($windowHandle -ne 0) { [CodexPet.WindowFocus]::RootHandle($windowHandle) } else { 0L }
            $shellWindowKey = [string]$item.shell_window_key
            $storedWindowClass = [string]$item.window_class
            $storedTerminalClass = $storedWindowClass -in @(
                'CASCADIA_HOSTING_WINDOW_CLASS',
                'ConsoleWindowClass',
                'VirtualConsoleClass'
            ) -or $storedWindowClass -match '(?i)mintty|PuTTY'
            $isPreferredTerminal = $rootHandle -ne 0 -and (
                [CodexPet.WindowFocus]::IsPreferredTerminal($rootHandle) -or
                $storedTerminalClass -or
                ($storedWindowClass -eq 'SunAwtFrame' -and
                    $shellWindowKey -like 'terminal-emulator:jetbrains*')
            )
            $windowGroupKey = if ($isPreferredTerminal) {
                'window:{0}' -f $rootHandle
            } elseif (-not [string]::IsNullOrWhiteSpace($shellWindowKey)) {
                'shell:' + $shellWindowKey.ToLowerInvariant()
            } elseif ($rootHandle -ne 0) {
                'window:{0}' -f $rootHandle
            } else {
                'session:{0}' -f $id
            }
            $item | Add-Member -NotePropertyName window_group_key -NotePropertyValue $windowGroupKey -Force
            $result += $item
        } catch { }
    }
    $sessions = @($result | Sort-Object `
        @{ Expression = { Get-StatePriority ([string]$_.state) }; Descending = $true }, `
        @{ Expression = { [double]$_.at }; Descending = $true })

    # Older builds emitted a shared "default" record when Codex supplied no
    # hook JSON. During migration, attach that record to the newest real thread
    # in the same cwd instead of showing a duplicate row.
    $realSessionByCwd = @{}
    foreach ($session in $sessions) {
        $sessionId = [string]$session.session_id
        $cwdKey = ([string]$session.cwd).Trim().ToLowerInvariant()
        if ($sessionId -ne 'default' -and -not [string]::IsNullOrWhiteSpace($cwdKey)) {
            if (-not $realSessionByCwd.ContainsKey($cwdKey) -or
                [double]$session.at -gt [double]$realSessionByCwd[$cwdKey].at) {
                $realSessionByCwd[$cwdKey] = $session
            }
        }
    }
    foreach ($session in $sessions) {
        $cwdKey = ([string]$session.cwd).Trim().ToLowerInvariant()
        if ([string]$session.session_id -eq 'default' -and $realSessionByCwd.ContainsKey($cwdKey)) {
            $session.window_group_key = [string]$realSessionByCwd[$cwdKey].window_group_key
        }
    }

    # The UI represents shell windows, not individual Codex sessions. Prefer
    # stable terminal environment IDs (WT_SESSION, etc.) and fall back to a
    # normalized native top-level HWND for legacy records.
    $windowGroups = @{}
    foreach ($session in $sessions) {
        $windowKey = [string]$session.window_group_key
        if (-not $windowGroups.ContainsKey($windowKey)) {
            $windowGroups[$windowKey] = New-Object Collections.ArrayList
        }
        $null = $windowGroups[$windowKey].Add($session)
    }

    $windowItems = @()
    foreach ($entry in $windowGroups.GetEnumerator()) {
        $members = @($entry.Value)
        $representative = $members | Sort-Object `
            @{ Expression = { Get-StatePriority ([string]$_.state) }; Descending = $true }, `
            @{ Expression = { [double]$_.at }; Descending = $true } | Select-Object -First 1
        $latest = $members | Sort-Object @{ Expression = { [double]$_.at }; Descending = $true } | Select-Object -First 1
        $preferredTerminal = $members | Where-Object {
            $_.window_handle -and [CodexPet.WindowFocus]::IsPreferredTerminal([long]$_.window_handle)
        } | Sort-Object @{ Expression = { [double]$_.at }; Descending = $true } | Select-Object -First 1
        $targetWindow = if ($null -ne $preferredTerminal) { $preferredTerminal } else { $latest }
        $windowRecord = $members | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.window_title) } |
            Sort-Object @{ Expression = { [double]$_.at }; Descending = $true } | Select-Object -First 1

        $displayName = if (-not [string]::IsNullOrWhiteSpace([string]$targetWindow.window_title)) {
            ([string]$targetWindow.window_title).Trim()
        } elseif ($null -ne $windowRecord) {
            ([string]$windowRecord.window_title).Trim()
        } else {
            [string]$representative.display_name
        }
        $displayName = $displayName -replace '\s+[-|]\s+(Windows PowerShell|PowerShell|Command Prompt)$', ''
        if ([string]::IsNullOrWhiteSpace($displayName)) { $displayName = [string]$script:Text.session }
        if ($displayName.Length -gt 13) { $displayName = $displayName.Substring(0, 13) + [char]0x2026 }

        $windowItems += [pscustomobject]@{
            session_id = [string]$representative.session_id
            state = [string]$representative.state
            project = [string]$representative.project
            cwd = [string]$representative.cwd
            at = [double]$representative.at
            transcript_path = [string]$representative.transcript_path
            window_handle = if ($targetWindow.window_handle) {
                [CodexPet.WindowFocus]::RootHandle([long]$targetWindow.window_handle)
            } else { 0L }
            window_process_id = if ($targetWindow.window_process_id) { [uint32]$targetWindow.window_process_id } else { [uint32]0 }
            window_title = if ($targetWindow.window_title) {
                [string]$targetWindow.window_title
            } elseif ($null -ne $windowRecord) { [string]$windowRecord.window_title } else { '' }
            window_key = [string]$entry.Key
            session_count = $members.Count
            display_name = $displayName
        }
    }

    return @($windowItems | Sort-Object `
        @{ Expression = { Get-StatePriority ([string]$_.state) }; Descending = $true }, `
        @{ Expression = { [double]$_.at }; Descending = $true })
}

function Set-PetSprite([string]$State) {
    if ($State -eq $script:LastState) { return }
    $script:LastState = $State
    if ($null -ne $script:CurrentImage) {
        $script:Picture.Image = $null
        $script:CurrentImage.Dispose()
        $script:CurrentImage = $null
    }

    $folderProperty = $script:Folders.PSObject.Properties[$State]
    $pluginRoot = Split-Path -Parent $PSScriptRoot
    $spriteRoot = if ($env:CODEX_PET_SPRITES) { $env:CODEX_PET_SPRITES } else { Join-Path $pluginRoot 'sprites' }
    $files = @()
    if ($null -ne $folderProperty) {
        $folder = Join-Path $spriteRoot ([string]$folderProperty.Value)
        if (Test-Path -LiteralPath $folder -PathType Container) {
            $files = @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Extension -match '^\.(png|jpg|jpeg|gif|bmp|tif|tiff)$' } |
                Sort-Object Name)
        }
    }

    if ($files.Count -gt 0) {
        try {
            $selected = Get-Random -InputObject $files
            $source = [Drawing.Image]::FromFile($selected.FullName)
            $script:CurrentImage = [CodexPet.SpriteRenderer]::RenderColorKey(
                $source,
                $script:Picture.Width,
                $script:Picture.Height,
                $script:TransparentKey,
                96
            )
            $source.Dispose()
            $script:Picture.Image = $script:CurrentImage
            $script:Picture.Visible = $true
            $script:Fallback.Visible = $false
            return
        } catch { }
    }

    $script:Fallback.Text = Get-StateEmoji $State
    $script:Fallback.Visible = $true
    $script:Picture.Visible = $false
}

function Add-SessionRow($Session, [int]$Index) {
    $row = New-Object Windows.Forms.Panel
    $row.Location = New-Object Drawing.Point(3, (3 + $Index * 27))
    $row.Size = New-Object Drawing.Size(226, 24)
    $row.Cursor = [Windows.Forms.Cursors]::Hand
    $row.BackColor = if ($Session.state -eq 'waiting') {
        [Drawing.Color]::FromArgb(128, 38, 42)
    } else {
        [Drawing.Color]::FromArgb(54, 54, 60)
    }

    $icon = New-Object Windows.Forms.Label
    $icon.Location = New-Object Drawing.Point(5, 2)
    $icon.Size = New-Object Drawing.Size(25, 20)
    $icon.Text = Get-StateEmoji ([string]$Session.state)
    $icon.Font = New-Object Drawing.Font('Segoe UI Emoji', 10)
    $icon.ForeColor = [Drawing.Color]::White
    $icon.BackColor = [Drawing.Color]::Transparent
    $row.Controls.Add($icon)

    $name = New-Object Windows.Forms.Label
    $name.Location = New-Object Drawing.Point(31, 3)
    $name.Size = New-Object Drawing.Size(115, 18)
    $name.Text = [string]$Session.display_name
    $name.Font = New-Object Drawing.Font('Microsoft YaHei UI', 8.5, [Drawing.FontStyle]::Bold)
    $name.ForeColor = [Drawing.Color]::White
    $name.BackColor = [Drawing.Color]::Transparent
    $row.Controls.Add($name)

    $status = New-Object Windows.Forms.Label
    $status.Location = New-Object Drawing.Point(147, 4)
    $status.Size = New-Object Drawing.Size(74, 17)
    $status.Text = Get-StateLabel ([string]$Session.state)
    $status.TextAlign = [Drawing.ContentAlignment]::MiddleRight
    $status.Font = New-Object Drawing.Font('Microsoft YaHei UI', 7.5)
    $status.ForeColor = [Drawing.Color]::Silver
    $status.BackColor = [Drawing.Color]::Transparent
    $row.Controls.Add($status)

    $targetHandle = if ($Session.window_handle) { [long]$Session.window_handle } else { 0L }
    $click = {
        if ($targetHandle -ne 0) { $null = [CodexPet.WindowFocus]::Activate($targetHandle) }
    }.GetNewClosure()
    foreach ($control in @($row, $icon, $name, $status)) {
        $control.Add_Click($click)
        $script:ToolTip.SetToolTip($control, [string]$script:Text.focus)
    }
    $script:SessionPanel.Controls.Add($row)
}

function Update-PetUi {
    $sessions = @(Get-PetSessions)
    $script:VisibleWindowCount = $sessions.Count
    $signature = ($sessions | ForEach-Object {
        '{0}:{1}:{2}:{3}:{4}' -f $_.window_key, $_.state, $_.project, $_.display_name, $_.session_count
    }) -join '|'
    $hasWaiting = @($sessions | Where-Object { $_.state -eq 'waiting' }).Count -gt 0
    if ($hasWaiting -and -not $script:LastHadWaiting) { [Media.SystemSounds]::Exclamation.Play() }
    $script:LastHadWaiting = $hasWaiting

    $aggregate = if ($sessions.Count -gt 0) { [string]$sessions[0].state } else { 'idle' }
    Set-PetSprite $aggregate
    if ($signature -eq $script:LastSignature -and $script:Positioned) { return }
    $script:LastSignature = $signature

    $script:SessionPanel.SuspendLayout()
    $script:SessionPanel.Controls.Clear()
    for ($index = 0; $index -lt $sessions.Count; $index++) {
        Add-SessionRow $sessions[$index] $index
    }
    $listHeight = if ($sessions.Count -gt 0) { $sessions.Count * 27 + 6 } else { 0 }
    $script:SessionPanel.Height = $listHeight
    $script:SessionPanel.Visible = $sessions.Count -gt 0
    $script:Form.ClientSize = New-Object Drawing.Size(240, (126 + $listHeight))
    $script:SessionPanel.ResumeLayout()

    if (-not $script:Positioned) {
        $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $script:Form.Location = New-Object Drawing.Point(
            ($area.Right - $script:Form.Width - 30),
            ($area.Bottom - $script:Form.Height - 60)
        )
        $script:Positioned = $true
    }
}

$createdNew = $false
$mutex = New-Object Threading.Mutex($true, 'Local\CodexPetWindows', [ref]$createdNew)
if (-not $createdNew -and -not $SmokeTest) {
    $mutex.Dispose()
    exit 0
}

[Windows.Forms.Application]::EnableVisualStyles()
$transparent = [Drawing.Color]::FromArgb(255, 0, 255)
$script:TransparentKey = $transparent
$script:Form = New-Object Windows.Forms.Form
$script:Form.FormBorderStyle = [Windows.Forms.FormBorderStyle]::None
$script:Form.ShowInTaskbar = $false
$script:Form.TopMost = $true
$script:Form.BackColor = $transparent
$script:Form.TransparencyKey = $transparent
$script:Form.ClientSize = New-Object Drawing.Size(240, 126)
$script:Form.StartPosition = [Windows.Forms.FormStartPosition]::Manual

$script:Picture = New-Object Windows.Forms.PictureBox
$script:Picture.Location = New-Object Drawing.Point(72, 8)
$script:Picture.Size = New-Object Drawing.Size(96, 96)
$script:Picture.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Normal
$script:Picture.BackColor = $transparent
$script:Form.Controls.Add($script:Picture)

$script:Fallback = New-Object Windows.Forms.Label
$script:Fallback.Location = $script:Picture.Location
$script:Fallback.Size = $script:Picture.Size
$script:Fallback.TextAlign = [Drawing.ContentAlignment]::MiddleCenter
$script:Fallback.Font = New-Object Drawing.Font('Segoe UI Emoji', 42, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
$script:Fallback.BackColor = $transparent
$script:Form.Controls.Add($script:Fallback)
$script:Fallback.BringToFront()

$script:SessionPanel = New-Object Windows.Forms.Panel
$script:SessionPanel.Location = New-Object Drawing.Point(4, 110)
$script:SessionPanel.Size = New-Object Drawing.Size(232, 0)
$script:SessionPanel.BackColor = [Drawing.Color]::FromArgb(38, 38, 42)
$script:Form.Controls.Add($script:SessionPanel)

$script:ToolTip = New-Object Windows.Forms.ToolTip
$menu = New-Object Windows.Forms.ContextMenuStrip
$quit = $menu.Items.Add([string]$script:Text.quit)
$quit.Add_Click({ $script:Form.Close() })
foreach ($control in @($script:Form, $script:Picture, $script:Fallback, $script:SessionPanel)) {
    $control.ContextMenuStrip = $menu
}

$script:Dragging = $false
$script:DragCursor = [Drawing.Point]::Empty
$script:DragForm = [Drawing.Point]::Empty
$mouseDown = {
    if ($_.Button -eq [Windows.Forms.MouseButtons]::Left) {
        $script:Dragging = $true
        $script:DragCursor = [Windows.Forms.Cursor]::Position
        $script:DragForm = $script:Form.Location
    }
}
$mouseMove = {
    if ($script:Dragging) {
        $now = [Windows.Forms.Cursor]::Position
        $script:Form.Location = New-Object Drawing.Point(
            ($script:DragForm.X + $now.X - $script:DragCursor.X),
            ($script:DragForm.Y + $now.Y - $script:DragCursor.Y)
        )
    }
}
$mouseUp = { $script:Dragging = $false }
foreach ($control in @($script:Form, $script:Picture, $script:Fallback)) {
    $control.Add_MouseDown($mouseDown)
    $control.Add_MouseMove($mouseMove)
    $control.Add_MouseUp($mouseUp)
}

$script:TitleCache = @{}
$script:TitleFetchedAt = @{}
$script:LastSignature = ''
$script:LastHadWaiting = $false
$script:LastState = ''
$script:Positioned = $false
$script:CurrentImage = $null
$script:VisibleWindowCount = 0

Update-PetUi
if ($SmokeTest) {
    $script:Form.Dispose()
    if ($createdNew) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
    Write-Output ('ui-smoke: ok; windows={0}' -f $script:VisibleWindowCount)
    exit 0
}

$pollTimer = New-Object Windows.Forms.Timer
$pollTimer.Interval = 500
$pollTimer.Add_Tick({ Update-PetUi })
$pollTimer.Start()

$script:BobUp = $false
$bobTimer = New-Object Windows.Forms.Timer
$bobTimer.Interval = 600
$bobTimer.Add_Tick({
    $script:BobUp = -not $script:BobUp
    $top = if ($script:BobUp) { 3 } else { 8 }
    $script:Picture.Top = $top
    $script:Fallback.Top = $top
})
$bobTimer.Start()

$script:Form.Add_FormClosed({
    $pollTimer.Stop()
    $bobTimer.Stop()
    if ($null -ne $script:CurrentImage) { $script:CurrentImage.Dispose() }
    if ($createdNew) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
})

[Windows.Forms.Application]::Run($script:Form)
