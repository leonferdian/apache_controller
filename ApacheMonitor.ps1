# ==========================================================
# XAMPP Apache Control & Live Tray Monitor (Direct Control)
# ==========================================================
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

# --- Configuration ---
$xamppPath     = "C:\xampp"
$serviceUrl    = "http://localhost"
$actionTimeout = 10   # seconds before warning if start hangs

$configPath = Join-Path $PSScriptRoot "config.json"
if (Test-Path -LiteralPath $configPath) {
    try {
        $cfg = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $cfg) {
            if (-not [string]::IsNullOrWhiteSpace($cfg.xamppPath)) {
                $xamppPath = $cfg.xamppPath.Trim()
            }
            if (-not [string]::IsNullOrWhiteSpace($cfg.serviceUrl)) {
                $serviceUrl = $cfg.serviceUrl.Trim()
            }
            if ($null -ne $cfg.actionTimeout) {
                $parsedTimeout = 0
                if ([int]::TryParse("$($cfg.actionTimeout)", [ref]$parsedTimeout) -and $parsedTimeout -gt 0) {
                    $actionTimeout = $parsedTimeout
                }
            }
        }
    } catch {
        # Ignore malformed config.json and fall back to defaults
    }
}

$httpdExe = Join-Path $xamppPath "apache\bin\httpd.exe"
$pidFile  = Join-Path $xamppPath "apache\logs\httpd.pid"
$errorLog = Join-Path $xamppPath "apache\logs\error.log"

# --- Single-Instance Protection ---
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, "Local\XamppApacheMonitorMutex", [ref]$createdNew)
if (-not $createdNew) {
    [System.Windows.Forms.MessageBox]::Show(
        "Apache Monitor is already running in the hidden icons area (system tray).",
        "Apache Monitor",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information
    ) | Out-Null
    exit
}

# --- Win32 Helpers ---
if (-not ([System.Management.Automation.PSTypeName]'Win32Native').Type) {
    Add-Type -TypeDefinition @"
    using System;
    using System.Runtime.InteropServices;

    public static class Win32Native {
        [DllImport("user32.dll")]
        public static extern bool ReleaseCapture();

        [DllImport("user32.dll")]
        public static extern IntPtr SendMessage(IntPtr hWnd, int Msg, int wParam, int lParam);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool DestroyIcon(IntPtr hIcon);

        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
    }
"@ -ErrorAction SilentlyContinue
}

# --- Palette ---
$cBg        = [System.Drawing.Color]::FromArgb(15, 23, 42)     # #0F172A
$cHeader    = [System.Drawing.Color]::FromArgb(11, 17, 32)     # #0B1120
$cCard      = [System.Drawing.Color]::FromArgb(30, 41, 59)     # #1E293B
$cBorder    = [System.Drawing.Color]::FromArgb(51, 65, 85)     # #334155
$cText      = [System.Drawing.Color]::FromArgb(248, 250, 252)  # #F8FAFC
$cTextSub   = [System.Drawing.Color]::FromArgb(203, 213, 225)  # #CBD5E1
$cMuted     = [System.Drawing.Color]::FromArgb(100, 116, 139)  # #64748B
$cGreen     = [System.Drawing.Color]::FromArgb(16, 185, 129)   # #10B981
$cGreenBg   = [System.Drawing.Color]::FromArgb(6, 78, 59)      # #064E3B
$cGreenText = [System.Drawing.Color]::FromArgb(110, 231, 183)  # #6EE7B7
$cRed       = [System.Drawing.Color]::FromArgb(239, 68, 68)    # #EF4444
$cRedBg     = [System.Drawing.Color]::FromArgb(69, 10, 10)     # #450A0A
$cRedText   = [System.Drawing.Color]::FromArgb(252, 165, 165)  # #FCA5A5
$cAmber     = [System.Drawing.Color]::FromArgb(245, 158, 11)   # #F59E0B
$cAmberBg   = [System.Drawing.Color]::FromArgb(69, 26, 3)      # #451A03
$cAmberText = [System.Drawing.Color]::FromArgb(252, 211, 77)   # #FCD34D
$cBlue      = [System.Drawing.Color]::FromArgb(29, 78, 216)    # #1D4ED8
$cSlateBtn  = [System.Drawing.Color]::FromArgb(51, 65, 85)     # #334155

# --- Runtime State ---
$script:allowExit         = $false
$script:pendingAction     = $null     # $null | "starting" | "stopping"
$script:actionDeadline    = [datetime]::MinValue
$script:startedProc       = $null
$script:lastVisualState   = ""
$script:trayBalloonShown  = $false
$script:cardDotColor      = $cRed
$script:cardHaloColor     = $cRedBg
$script:iconHandles       = @()
$script:useFallbackBorder = $false

# --- Helper Functions ---
function New-StatusIcon {
    param([System.Drawing.Color]$FillColor, [System.Drawing.Color]$RingColor)
    $bmp = New-Object System.Drawing.Bitmap(32, 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)

    $bgBrush  = New-Object System.Drawing.SolidBrush($cBg)
    $ringPen  = New-Object System.Drawing.Pen($RingColor, 2.5)
    $dotBrush = New-Object System.Drawing.SolidBrush($FillColor)

    $g.FillEllipse($bgBrush, 1, 1, 30, 30)
    $g.DrawEllipse($ringPen, 3, 3, 26, 26)
    $g.FillEllipse($dotBrush, 8, 8, 16, 16)

    $g.Dispose()
    $bgBrush.Dispose()
    $ringPen.Dispose()
    $dotBrush.Dispose()

    $hIcon = $bmp.GetHicon()
    $script:iconHandles += $hIcon
    $ico = [System.Drawing.Icon]::FromHandle($hIcon)
    $bmp.Dispose()
    return $ico
}

function New-RoundedRectPath {
    param([float]$X, [float]$Y, [float]$Width, [float]$Height, [float]$Radius)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $Radius * 2
    $path.AddArc($X, $Y, $d, $d, 180, 90)
    $path.AddArc($X + $Width - $d, $Y, $d, $d, 270, 90)
    $path.AddArc($X + $Width - $d, $Y + $Height - $d, $d, $d, 0, 90)
    $path.AddArc($X, $Y + $Height - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function Get-ApacheProcesses {
    $procs = @(Get-Process -Name "httpd" -ErrorAction SilentlyContinue)
    if ($procs.Count -eq 0) { return @() }
    return @($procs | Where-Object {
        try {
            (-not $_.Path) -or $_.Path.StartsWith($xamppPath, [System.StringComparison]::OrdinalIgnoreCase)
        } catch {
            $true
        }
    })
}

function Get-ApacheProcess {
    $matched = @(Get-ApacheProcesses)
    if ($matched.Count -eq 0) { return $null }
    return ($matched | Sort-Object {
        try { $_.StartTime } catch { [datetime]::MaxValue }
    } | Select-Object -First 1)
}

function Set-BtnState {
    param(
        $Button,
        [bool]$Enabled,
        [System.Drawing.Color]$ActiveBg,
        [System.Drawing.Color]$ActiveFg
    )
    if ($Enabled) {
        $Button.Tag       = "enabled"
        $Button.BackColor = $ActiveBg
        $Button.ForeColor = $ActiveFg
        $Button.Cursor    = [System.Windows.Forms.Cursors]::Hand
    } else {
        $Button.Tag       = "disabled"
        $Button.BackColor = $cCard
        $Button.ForeColor = [System.Drawing.Color]::FromArgb(71, 85, 105)
        $Button.Cursor    = [System.Windows.Forms.Cursors]::Default
    }
}

function Remove-StalePidFile {
    if ((Test-Path $pidFile) -and @(Get-ApacheProcesses).Count -eq 0) {
        Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
    }
}

function Start-ApacheAction {
    if (-not (Test-Path $httpdExe)) {
        [System.Windows.Forms.MessageBox]::Show(
            "Apache executable not found:`n$httpdExe",
            "Apache Monitor",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
        return
    }

    Remove-StalePidFile
    $script:pendingAction  = "starting"
    $script:actionDeadline = [datetime]::Now.AddSeconds($actionTimeout)
    try {
        $script:startedProc = Start-Process -FilePath $httpdExe -WorkingDirectory $xamppPath -WindowStyle Hidden -PassThru
    } catch {
        $script:pendingAction = $null
        $script:startedProc   = $null
        [System.Windows.Forms.MessageBox]::Show(
            "Failed to start Apache:`n$($_.Exception.Message)",
            "Apache Monitor",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
    Update-Status
}

function Stop-ApacheAction {
    $procs = @(Get-ApacheProcesses)
    if ($procs.Count -eq 0) {
        Remove-StalePidFile
        $script:pendingAction = $null
        Update-Status
        return $true
    }

    $script:pendingAction = "stopping"
    Update-Status
    $form.Refresh()

    # 1) Stop running Apache Windows Service if present
    $runningSvc = @(Get-Service -Name "Apache*" -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq "Running" })
    foreach ($svc in $runningSvc) {
        Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue
    }

    # 2) Force-terminate the XAMPP httpd.exe process tree directly
    $killArgs = @("/F", "/T")
    foreach ($p in $procs) {
        $killArgs += @("/PID", "$($p.Id)")
    }
    $killOut = (& taskkill.exe @killArgs 2>&1 | Out-String).Trim()
    Start-Sleep -Milliseconds 300

    # 3) Check if anything refused to close (e.g., started as Administrator)
    $remaining = @(Get-ApacheProcesses)
    if ($remaining.Count -gt 0) {
        $reason = if ($killOut) { $killOut } else { "The process requires Administrator rights to stop." }
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "Could not stop Apache normally:`n$reason`n`nRetry with Administrator permission (UAC prompt)?",
            "Apache Monitor",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )

        if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
            try {
                foreach ($svc in $runningSvc) {
                    Start-Process -FilePath "sc.exe" -ArgumentList @("stop", $svc.Name) -Verb RunAs -WindowStyle Hidden -Wait
                }
                $elevArgs = @("/F", "/T")
                foreach ($p in $remaining) {
                    $elevArgs += @("/PID", "$($p.Id)")
                }
                Start-Process -FilePath "taskkill.exe" -ArgumentList $elevArgs -Verb RunAs -WindowStyle Hidden -Wait
                Start-Sleep -Milliseconds 350
            } catch {
                # User cancelled UAC or elevation failed
            }
        }
    }

    $stillRunning = @(Get-ApacheProcesses)
    $script:pendingAction = $null
    $script:startedProc   = $null

    if ($stillRunning.Count -eq 0) {
        Remove-StalePidFile
        Update-Status
        return $true
    }

    Update-Status
    return $false
}

function Restart-ApacheAction {
    if (-not (Test-Path $httpdExe)) {
        [System.Windows.Forms.MessageBox]::Show(
            "Apache executable not found:`n$httpdExe",
            "Apache Monitor",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
        return
    }
    if (Stop-ApacheAction) {
        Start-Sleep -Milliseconds 300
        Start-ApacheAction
    }
}

# Pre-build tray icons
$iconRunning = New-StatusIcon -FillColor $cGreen -RingColor ([System.Drawing.Color]::FromArgb(52, 211, 153))
$iconStopped = New-StatusIcon -FillColor $cRed   -RingColor ([System.Drawing.Color]::FromArgb(248, 113, 113))
$iconPending = New-StatusIcon -FillColor $cAmber -RingColor ([System.Drawing.Color]::FromArgb(251, 191, 36))

# Load branded application icon (if present) for main window and header logo
$appIcon = $null
$headerIconBmp = $null
$appIconCandidates = @(
    (Join-Path $PSScriptRoot "app.ico"),
    (Join-Path $PSScriptRoot "assets\app.ico")
)
foreach ($candidate in $appIconCandidates) {
    if (Test-Path -LiteralPath $candidate) {
        try {
            $appIcon = New-Object System.Drawing.Icon($candidate)
            $headerIconBmp = $appIcon.ToBitmap()
            break
        } catch {
            $appIcon = $null
            $headerIconBmp = $null
        }
    }
}

# --- Main Window ---
$form = New-Object System.Windows.Forms.Form
$form.Text            = "Apache Control"
$form.ClientSize      = New-Object System.Drawing.Size(360, 248)
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$form.StartPosition   = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.BackColor       = $cBg
$form.Font            = New-Object System.Drawing.Font("Segoe UI", 9)
$form.Icon            = if ($null -ne $appIcon) { $appIcon } else { $iconStopped }
$form.MaximizeBox     = $false

$toolTip = New-Object System.Windows.Forms.ToolTip

# --- Custom Header Bar ---
$header = New-Object System.Windows.Forms.Panel
$header.Dock      = [System.Windows.Forms.DockStyle]::Top
$header.Height    = 40
$header.BackColor = $cHeader
$form.Controls.Add($header)

$header.Add_Paint({
    param($sender, $e)
    $pen = New-Object System.Drawing.Pen($cCard, 1)
    $e.Graphics.DrawLine($pen, 0, $sender.Height - 1, $sender.Width, $sender.Height - 1)
    $pen.Dispose()
})

$dragHandler = {
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        [void][Win32Native]::ReleaseCapture()
        [void][Win32Native]::SendMessage($form.Handle, 0xA1, 0x2, 0)
    }
}
$header.Add_MouseDown($dragHandler)

$titleX = 16
$titleW = 215
if ($null -ne $headerIconBmp) {
    $picHeaderIcon = New-Object System.Windows.Forms.PictureBox
    $picHeaderIcon.Image     = $headerIconBmp
    $picHeaderIcon.SizeMode  = [System.Windows.Forms.PictureBoxSizeMode]::StretchImage
    $picHeaderIcon.BackColor = $cHeader
    $picHeaderIcon.Location  = New-Object System.Drawing.Point(14, 11)
    $picHeaderIcon.Size      = New-Object System.Drawing.Size(18, 18)
    $picHeaderIcon.Add_MouseDown($dragHandler)
    $header.Controls.Add($picHeaderIcon)
    $titleX = 38
    $titleW = 198
}

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text      = "XAMPP Apache Monitor"
$lblTitle.Font      = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(226, 232, 240)
$lblTitle.Location  = New-Object System.Drawing.Point($titleX, 10)
$lblTitle.Size      = New-Object System.Drawing.Size($titleW, 22)
$header.Controls.Add($lblTitle)
$lblTitle.Add_MouseDown($dragHandler)

$btnPin = New-Object System.Windows.Forms.Button
$btnPin.Text      = "PIN"
$btnPin.Font      = New-Object System.Drawing.Font("Segoe UI", 7.25, [System.Drawing.FontStyle]::Bold)
$btnPin.Location  = New-Object System.Drawing.Point(242, 8)
$btnPin.Size      = New-Object System.Drawing.Size(42, 24)
$btnPin.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnPin.FlatAppearance.BorderSize = 0
$btnPin.BackColor = $cCard
$btnPin.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
$btnPin.Cursor    = [System.Windows.Forms.Cursors]::Hand
$btnPin.TabStop   = $false
$toolTip.SetToolTip($btnPin, "Keep window on top")
$header.Controls.Add($btnPin)

$btnPin.Add_Click({
    $form.TopMost = -not $form.TopMost
    if ($form.TopMost) {
        $btnPin.BackColor = $cBlue
        $btnPin.ForeColor = $cText
    } else {
        $btnPin.BackColor = $cCard
        $btnPin.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
    }
})

$btnMin = New-Object System.Windows.Forms.Button
$btnMin.Text      = [string][char]0x2013
$btnMin.Font      = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$btnMin.Location  = New-Object System.Drawing.Point(290, 8)
$btnMin.Size      = New-Object System.Drawing.Size(28, 24)
$btnMin.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnMin.FlatAppearance.BorderSize = 0
$btnMin.BackColor = $cHeader
$btnMin.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
$btnMin.Cursor    = [System.Windows.Forms.Cursors]::Hand
$btnMin.TabStop   = $false
$toolTip.SetToolTip($btnMin, "Minimize to hidden icons tray")
$btnMin.Add_MouseEnter({ param($s, $e) $s.BackColor = $cCard; $s.ForeColor = $cText })
$btnMin.Add_MouseLeave({ param($s, $e) $s.BackColor = $cHeader; $s.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184) })
$header.Controls.Add($btnMin)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text      = [string][char]0x00D7
$btnClose.Font      = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Regular)
$btnClose.Location  = New-Object System.Drawing.Point(322, 8)
$btnClose.Size      = New-Object System.Drawing.Size(28, 24)
$btnClose.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnClose.FlatAppearance.BorderSize = 0
$btnClose.BackColor = $cHeader
$btnClose.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
$btnClose.Cursor    = [System.Windows.Forms.Cursors]::Hand
$btnClose.TabStop   = $false
$toolTip.SetToolTip($btnClose, "Hide to tray (keeps monitor running)")
$btnClose.Add_MouseEnter({ param($s, $e) $s.BackColor = [System.Drawing.Color]::FromArgb(220, 38, 38); $s.ForeColor = $cText })
$btnClose.Add_MouseLeave({ param($s, $e) $s.BackColor = $cHeader; $s.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184) })
$header.Controls.Add($btnClose)

# --- Status Card ---
$card = New-Object System.Windows.Forms.Panel
$card.Location  = New-Object System.Drawing.Point(16, 54)
$card.Size      = New-Object System.Drawing.Size(328, 92)
$card.BackColor = $cBg
$form.Controls.Add($card)

$card.Add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

    $path      = New-RoundedRectPath 0 0 ($sender.Width - 1) ($sender.Height - 1) 10
    $fillBrush = New-Object System.Drawing.SolidBrush($cCard)
    $penBorder = New-Object System.Drawing.Pen($cBorder, 1)
    $g.FillPath($fillBrush, $path)
    $g.DrawPath($penBorder, $path)

    $haloBrush = New-Object System.Drawing.SolidBrush($script:cardHaloColor)
    $dotBrush  = New-Object System.Drawing.SolidBrush($script:cardDotColor)
    $g.FillEllipse($haloBrush, 14, 15, 20, 20)
    $g.FillEllipse($dotBrush, 18, 19, 12, 12)

    $path.Dispose()
    $fillBrush.Dispose()
    $penBorder.Dispose()
    $haloBrush.Dispose()
    $dotBrush.Dispose()
})

$lblService = New-Object System.Windows.Forms.Label
$lblService.Text      = "Apache Web Service"
$lblService.Font      = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$lblService.ForeColor = $cText
$lblService.BackColor = $cCard
$lblService.Location  = New-Object System.Drawing.Point(42, 14)
$lblService.Size      = New-Object System.Drawing.Size(166, 22)
$card.Controls.Add($lblService)

$lblBadge = New-Object System.Windows.Forms.Label
$lblBadge.Text      = "CHECKING"
$lblBadge.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$lblBadge.Font      = New-Object System.Drawing.Font("Segoe UI", 7.25, [System.Drawing.FontStyle]::Bold)
$lblBadge.ForeColor = $cAmberText
$lblBadge.BackColor = $cAmberBg
$lblBadge.Location  = New-Object System.Drawing.Point(220, 14)
$lblBadge.Size      = New-Object System.Drawing.Size(92, 22)
$card.Controls.Add($lblBadge)

$lblDetail = New-Object System.Windows.Forms.Label
$lblDetail.Text      = "Checking Apache status..."
$lblDetail.Font      = New-Object System.Drawing.Font("Segoe UI", 8.5)
$lblDetail.ForeColor = $cTextSub
$lblDetail.BackColor = $cCard
$lblDetail.Location  = New-Object System.Drawing.Point(18, 44)
$lblDetail.Size      = New-Object System.Drawing.Size(294, 18)
$card.Controls.Add($lblDetail)

$lblPath = New-Object System.Windows.Forms.Label
$lblPath.Text      = "Path: $xamppPath   |   Direct mode"
$lblPath.Font      = New-Object System.Drawing.Font("Segoe UI", 7.75)
$lblPath.ForeColor = $cMuted
$lblPath.BackColor = $cCard
$lblPath.Location  = New-Object System.Drawing.Point(18, 65)
$lblPath.Size      = New-Object System.Drawing.Size(294, 18)
$card.Controls.Add($lblPath)

# --- Action Buttons ---
$btnStart = New-Object System.Windows.Forms.Button
$btnStart.Text      = "Start"
$btnStart.Font      = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$btnStart.Location  = New-Object System.Drawing.Point(16, 162)
$btnStart.Size      = New-Object System.Drawing.Size(103, 38)
$btnStart.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnStart.FlatAppearance.BorderSize = 0
$btnStart.TabStop   = $false
$btnStart.Add_MouseEnter({ param($s, $e) if ($s.Tag -eq "enabled") { $s.BackColor = [System.Drawing.Color]::FromArgb(16, 185, 129) } })
$btnStart.Add_MouseLeave({ param($s, $e) if ($s.Tag -eq "enabled") { $s.BackColor = [System.Drawing.Color]::FromArgb(5, 150, 105) } })
$btnStart.Add_Click({ param($s, $e) if ($s.Tag -eq "enabled") { Start-ApacheAction } })
$form.Controls.Add($btnStart)

$btnStop = New-Object System.Windows.Forms.Button
$btnStop.Text      = "Stop"
$btnStop.Font      = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$btnStop.Location  = New-Object System.Drawing.Point(129, 162)
$btnStop.Size      = New-Object System.Drawing.Size(102, 38)
$btnStop.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnStop.FlatAppearance.BorderSize = 0
$btnStop.TabStop   = $false
$btnStop.Add_MouseEnter({ param($s, $e) if ($s.Tag -eq "enabled") { $s.BackColor = [System.Drawing.Color]::FromArgb(239, 68, 68) } })
$btnStop.Add_MouseLeave({ param($s, $e) if ($s.Tag -eq "enabled") { $s.BackColor = [System.Drawing.Color]::FromArgb(220, 38, 38) } })
$btnStop.Add_Click({ param($s, $e) if ($s.Tag -eq "enabled") { [void](Stop-ApacheAction) } })
$form.Controls.Add($btnStop)

$btnRestart = New-Object System.Windows.Forms.Button
$btnRestart.Text      = "Restart"
$btnRestart.Font      = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$btnRestart.Location  = New-Object System.Drawing.Point(241, 162)
$btnRestart.Size      = New-Object System.Drawing.Size(103, 38)
$btnRestart.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnRestart.FlatAppearance.BorderSize = 0
$btnRestart.TabStop   = $false
$btnRestart.Add_MouseEnter({ param($s, $e) if ($s.Tag -eq "enabled") { $s.BackColor = [System.Drawing.Color]::FromArgb(71, 85, 105) } })
$btnRestart.Add_MouseLeave({ param($s, $e) if ($s.Tag -eq "enabled") { $s.BackColor = $cSlateBtn } })
$btnRestart.Add_Click({ param($s, $e) if ($s.Tag -eq "enabled") { Restart-ApacheAction } })
$form.Controls.Add($btnRestart)

# --- Footer ---
$lnkOpen = New-Object System.Windows.Forms.LinkLabel
$lnkOpen.Text            = "Open localhost"
$lnkOpen.Font            = New-Object System.Drawing.Font("Segoe UI", 8.25)
$lnkOpen.LinkColor       = [System.Drawing.Color]::FromArgb(96, 165, 250)
$lnkOpen.ActiveLinkColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
$lnkOpen.LinkBehavior    = [System.Windows.Forms.LinkBehavior]::HoverUnderline
$lnkOpen.Location        = New-Object System.Drawing.Point(16, 215)
$lnkOpen.Size            = New-Object System.Drawing.Size(95, 20)
$lnkOpen.Add_LinkClicked({ Start-Process $serviceUrl })
$form.Controls.Add($lnkOpen)

$lblHint = New-Object System.Windows.Forms.Label
$lblHint.Text      = "Close hides to hidden icons tray"
$lblHint.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
$lblHint.Font      = New-Object System.Drawing.Font("Segoe UI", 7.5)
$lblHint.ForeColor = [System.Drawing.Color]::FromArgb(71, 85, 105)
$lblHint.Location  = New-Object System.Drawing.Point(116, 215)
$lblHint.Size      = New-Object System.Drawing.Size(160, 18)
$form.Controls.Add($lblHint)

$lnkExit = New-Object System.Windows.Forms.LinkLabel
$lnkExit.Text            = "Exit App"
$lnkExit.TextAlign       = [System.Drawing.ContentAlignment]::MiddleRight
$lnkExit.Font            = New-Object System.Drawing.Font("Segoe UI", 8)
$lnkExit.LinkColor       = [System.Drawing.Color]::FromArgb(248, 113, 113)
$lnkExit.ActiveLinkColor = [System.Drawing.Color]::FromArgb(252, 165, 165)
$lnkExit.LinkBehavior    = [System.Windows.Forms.LinkBehavior]::HoverUnderline
$lnkExit.Location        = New-Object System.Drawing.Point(286, 215)
$lnkExit.Size            = New-Object System.Drawing.Size(58, 20)
$form.Controls.Add($lnkExit)

# --- System Tray ---
$notifyIcon = New-Object System.Windows.Forms.NotifyIcon
$notifyIcon.Icon    = $iconStopped
$notifyIcon.Text    = "Apache Monitor - Stopped"
$notifyIcon.Visible = $true

$trayMenu    = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen      = $trayMenu.Items.Add("Open Control Panel")
$miOpen.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$miStatus    = $trayMenu.Items.Add("Status: Checking...")
$miStatus.Enabled = $false
[void]$trayMenu.Items.Add("-")
$miStart   = $trayMenu.Items.Add("Start Apache")
$miStop    = $trayMenu.Items.Add("Stop Apache")
$miRestart = $trayMenu.Items.Add("Restart Apache")
[void]$trayMenu.Items.Add("-")
$miBrowser = $trayMenu.Items.Add("Open localhost")
$miExit    = $trayMenu.Items.Add("Exit Monitor")
$notifyIcon.ContextMenuStrip = $trayMenu

function Show-Panel {
    $form.Show()
    $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    $form.Activate()
}

function Hide-ToTray {
    $form.Hide()
    if (-not $script:trayBalloonShown) {
        $script:trayBalloonShown = $true
        $notifyIcon.ShowBalloonTip(
            2500,
            "Apache Monitor",
            "Still running in the hidden icons area. Click the tray icon to reopen.",
            [System.Windows.Forms.ToolTipIcon]::Info
        )
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1500

function Exit-Monitor {
    $script:allowExit = $true
    $timer.Stop()
    $timer.Dispose()
    $notifyIcon.Visible = $false
    $notifyIcon.Dispose()
    $form.Close()
}

# --- Core Status Poller ---
function Update-Status {
    $proc = Get-ApacheProcess
    $isRunning = ($null -ne $proc)

    if ($script:pendingAction -eq "starting") {
        if ($isRunning) {
            $script:pendingAction = $null
            $script:startedProc   = $null
        } elseif ($null -ne $script:startedProc -and $script:startedProc.HasExited) {
            $exitCode = $script:startedProc.ExitCode
            $script:pendingAction = $null
            $script:startedProc   = $null
            [System.Windows.Forms.MessageBox]::Show(
                "Apache exited immediately (code $exitCode).`nCheck for port 80/443 conflicts or inspect:`n$errorLog",
                "Apache Monitor",
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            ) | Out-Null
        } elseif ([datetime]::Now -gt $script:actionDeadline) {
            $script:pendingAction = $null
            $script:startedProc   = $null
            $notifyIcon.ShowBalloonTip(3500, "Apache Monitor", "Apache failed to start. Check port 80/443 or error.log.", [System.Windows.Forms.ToolTipIcon]::Warning)
        }
    }

    if ($null -ne $script:pendingAction) {
        $visualState = $script:pendingAction
    } elseif ($isRunning) {
        $visualState = "running"
    } else {
        $visualState = "stopped"
    }

    if ($visualState -ne $script:lastVisualState) {
        $script:lastVisualState = $visualState

        switch ($visualState) {
            "running" {
                $lblBadge.Text        = "RUNNING"
                $lblBadge.BackColor   = $cGreenBg
                $lblBadge.ForeColor   = $cGreenText
                $script:cardDotColor  = $cGreen
                $script:cardHaloColor = $cGreenBg
                $notifyIcon.Icon      = $iconRunning
                if ($null -eq $appIcon) { $form.Icon = $iconRunning }
                Set-BtnState $btnStart   $false ([System.Drawing.Color]::FromArgb(5, 150, 105)) $cText
                Set-BtnState $btnStop    $true  ([System.Drawing.Color]::FromArgb(220, 38, 38)) $cText
                Set-BtnState $btnRestart $true  $cSlateBtn $cText
                $miStart.Enabled   = $false
                $miStop.Enabled    = $true
                $miRestart.Enabled = $true
            }
            "stopped" {
                $lblBadge.Text        = "STOPPED"
                $lblBadge.BackColor   = $cRedBg
                $lblBadge.ForeColor   = $cRedText
                $script:cardDotColor  = $cRed
                $script:cardHaloColor = $cRedBg
                $notifyIcon.Icon      = $iconStopped
                if ($null -eq $appIcon) { $form.Icon = $iconStopped }
                Set-BtnState $btnStart   $true  ([System.Drawing.Color]::FromArgb(5, 150, 105)) $cText
                Set-BtnState $btnStop    $false ([System.Drawing.Color]::FromArgb(220, 38, 38)) $cText
                Set-BtnState $btnRestart $false $cSlateBtn $cText
                $miStart.Enabled   = $true
                $miStop.Enabled    = $false
                $miRestart.Enabled = $false
            }
            default {
                $lblBadge.Text        = $visualState.ToUpper()
                $lblBadge.BackColor   = $cAmberBg
                $lblBadge.ForeColor   = $cAmberText
                $script:cardDotColor  = $cAmber
                $script:cardHaloColor = $cAmberBg
                $notifyIcon.Icon      = $iconPending
                if ($null -eq $appIcon) { $form.Icon = $iconPending }
                Set-BtnState $btnStart   $false ([System.Drawing.Color]::FromArgb(5, 150, 105)) $cText
                Set-BtnState $btnStop    $false ([System.Drawing.Color]::FromArgb(220, 38, 38)) $cText
                Set-BtnState $btnRestart $false $cSlateBtn $cText
                $miStart.Enabled   = $false
                $miStop.Enabled    = $false
                $miRestart.Enabled = $false
            }
        }
        $card.Invalidate()
    }

    if ($visualState -eq "running" -and $isRunning) {
        try {
            $up = [datetime]::Now - $proc.StartTime
            $upText = "{0:D2}:{1:D2}:{2:D2}" -f [int][math]::Floor($up.TotalHours), $up.Minutes, $up.Seconds
            $lblDetail.Text = "PID: $($proc.Id)   |   Uptime: $upText"
        } catch {
            $lblDetail.Text = "PID: $($proc.Id)   |   Uptime: running"
        }
        $miStatus.Text   = "Status: Running (PID $($proc.Id))"
        $notifyIcon.Text = "Apache Monitor - Running (PID $($proc.Id))"
    } elseif ($visualState -eq "stopped") {
        $lblDetail.Text  = "Apache service is stopped"
        $miStatus.Text   = "Status: Stopped"
        $notifyIcon.Text = "Apache Monitor - Stopped"
    } else {
        $label = $visualState.Substring(0, 1).ToUpper() + $visualState.Substring(1)
        $lblDetail.Text  = "$label Apache web service..."
        $miStatus.Text   = "Status: $label..."
        $notifyIcon.Text = "Apache Monitor - $label..."
    }
}

# --- Event Wiring ---
$btnMin.Add_Click({ Hide-ToTray })
$btnClose.Add_Click({ Hide-ToTray })
$lnkExit.Add_LinkClicked({ Exit-Monitor })

$miOpen.Add_Click({ Show-Panel })
$miStart.Add_Click({ Start-ApacheAction })
$miStop.Add_Click({ [void](Stop-ApacheAction) })
$miRestart.Add_Click({ Restart-ApacheAction })
$miBrowser.Add_Click({ Start-Process $serviceUrl })
$miExit.Add_Click({ Exit-Monitor })

$notifyIcon.Add_MouseClick({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        if ($form.Visible) { Hide-ToTray } else { Show-Panel }
    }
})

$form.Add_FormClosing({
    param($sender, $e)
    if (-not $script:allowExit -and $e.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) {
        $e.Cancel = $true
        Hide-ToTray
    }
})

$form.Add_Shown({
    try {
        $roundPref   = 2
        $borderColor = 0x00554133
        [void][Win32Native]::DwmSetWindowAttribute($form.Handle, 33, [ref]$roundPref, 4)
        $hr = [Win32Native]::DwmSetWindowAttribute($form.Handle, 34, [ref]$borderColor, 4)
        if ($hr -ne 0) { $script:useFallbackBorder = $true; $form.Invalidate() }
    } catch {
        $script:useFallbackBorder = $true
        $form.Invalidate()
    }
})

$form.Add_Paint({
    param($sender, $e)
    if ($script:useFallbackBorder) {
        $pen = New-Object System.Drawing.Pen($cBorder, 1)
        $e.Graphics.DrawRectangle($pen, 0, 0, $sender.Width - 1, $sender.Height - 1)
        $pen.Dispose()
    }
})

$timer.Add_Tick({ Update-Status })

# --- Launch ---
try {
    Update-Status
    $timer.Start()
    [System.Windows.Forms.Application]::Run($form)
} finally {
    foreach ($h in $script:iconHandles) {
        try { [void][Win32Native]::DestroyIcon($h) } catch {}
    }
    $iconRunning.Dispose()
    $iconStopped.Dispose()
    $iconPending.Dispose()
    if ($null -ne $headerIconBmp) { $headerIconBmp.Dispose() }
    if ($null -ne $appIcon) { $appIcon.Dispose() }
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}