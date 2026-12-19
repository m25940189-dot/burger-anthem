Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (-not ('ObungaNative' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class ObungaNative
{
    [DllImport("winmm.dll", CharSet = CharSet.Auto)]
    public static extern int mciSendString(string command, System.Text.StringBuilder returnValue, int returnLength, IntPtr hwndCallback);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool BlockInput(bool fBlockIt);

    private const int WH_KEYBOARD_LL = 13;
    private const int WH_MOUSE_LL = 14;

    private delegate IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr SetWindowsHookEx(int idHook, HookProc lpfn, IntPtr hMod, uint dwThreadId);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool UnhookWindowsHookEx(IntPtr hhk);

    [DllImport("user32.dll")]
    private static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern IntPtr GetModuleHandle(string lpModuleName);

    private static HookProc hookProc;
    private static IntPtr keyboardHook = IntPtr.Zero;
    private static IntPtr mouseHook = IntPtr.Zero;
    private static bool apiBlocked = false;

    private static IntPtr HookCallback(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0)
        {
            return (IntPtr)1;
        }
        return CallNextHookEx(IntPtr.Zero, nCode, wParam, lParam);
    }

    public static void BlockAll()
    {
        try
        {
            apiBlocked = BlockInput(true);
        }
        catch
        {
            apiBlocked = false;
        }

        if (hookProc == null)
        {
            hookProc = new HookProc(HookCallback);
        }

        IntPtr moduleHandle = GetModuleHandle(null);

        if (keyboardHook == IntPtr.Zero)
        {
            keyboardHook = SetWindowsHookEx(WH_KEYBOARD_LL, hookProc, moduleHandle, 0);
            if (keyboardHook == IntPtr.Zero)
            {
                keyboardHook = SetWindowsHookEx(WH_KEYBOARD_LL, hookProc, IntPtr.Zero, 0);
            }
        }

        if (mouseHook == IntPtr.Zero)
        {
            mouseHook = SetWindowsHookEx(WH_MOUSE_LL, hookProc, moduleHandle, 0);
            if (mouseHook == IntPtr.Zero)
            {
                mouseHook = SetWindowsHookEx(WH_MOUSE_LL, hookProc, IntPtr.Zero, 0);
            }
        }
    }

    public static void UnblockAll()
    {
        if (keyboardHook != IntPtr.Zero)
        {
            UnhookWindowsHookEx(keyboardHook);
            keyboardHook = IntPtr.Zero;
        }

        if (mouseHook != IntPtr.Zero)
        {
            UnhookWindowsHookEx(mouseHook);
            mouseHook = IntPtr.Zero;
        }

        if (apiBlocked)
        {
            try
            {
                BlockInput(false);
            }
            catch
            {
            }
            apiBlocked = false;
        }
    }
}
"@
}

function Invoke-Mci {
    param([string]$Command)
    $result = [ObungaNative]::mciSendString($Command, $null, 0, [IntPtr]::Zero)
    if ($result -ne 0) {
        throw "Audio error $result $Command"
    }
}

function Send-Mci {
    param([string]$Command)
    [ObungaNative]::mciSendString($Command, $null, 0, [IntPtr]::Zero)
}

function Get-MciLength {
    param([string]$Alias)
    $buffer = New-Object System.Text.StringBuilder 64
    $result = [ObungaNative]::mciSendString("status $Alias length", $buffer, $buffer.Capacity, [IntPtr]::Zero)
    if ($result -ne 0) {
        return 0
    }
    [int]$value = 0
    if ([int]::TryParse($buffer.ToString().Trim(), [ref]$value)) {
        return $value
    }
    return 0
}

$script:img = $null
$script:obamaImg = $null
$script:glitchImg = $null
$script:t = $null
$script:f = $null
$script:clock = $null
$script:cursorHidden = $false
$script:elapsed = 0.0
$script:alpha = 0.0
$script:flash = 0.0
$script:flashDuration = 0.0
$script:glitchesEnabled = $false
$script:nextGlitch = 0.0
$script:allowClose = $false
$script:musicLength = 0.0
$script:nextMusicLoop = 0.0
$script:rng = New-Object System.Random

try {
    $dir = Join-Path $env:TEMP 'obunga'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null

    $assets = @(
        [pscustomobject]@{
            Name = 'img'
            Extension = '.png'
            Url = 'https://raw.githubusercontent.com/m25940189-dot/burger-anthem/main/obunga.png'
        },
        [pscustomobject]@{
            Name = 'obama'
            Extension = '.jpg'
            Url = 'https://raw.githubusercontent.com/m25940189-dot/burger-anthem/main/obama.jpg'
        },
        [pscustomobject]@{
            Name = 'music'
            Extension = '.mp3'
            Url = 'https://raw.githubusercontent.com/m25940189-dot/burger-anthem/main/codz.mp3'
        },
        [pscustomobject]@{
            Name = 'glitch'
            Extension = '.jpg'
            Url = 'https://raw.githubusercontent.com/m25940189-dot/burger-anthem/main/stretchobunga.jpg'
        },
        [pscustomobject]@{
            Name = 'static'
            Extension = '.mp3'
            Url = 'https://raw.githubusercontent.com/m25940189-dot/burger-anthem/main/static.mp3'
        }
    )

    foreach ($asset in $assets) {
        $target = Join-Path $dir ($asset.Name + $asset.Extension)
        Invoke-WebRequest -UseBasicParsing -Uri $asset.Url -OutFile $target
        if ((Get-Item -LiteralPath $target).Length -lt 100) {
            throw "Download failed $($asset.Name)"
        }
    }

    $script:img = [System.Drawing.Image]::FromFile((Join-Path $dir 'img.png'))
    $script:obamaImg = [System.Drawing.Image]::FromFile((Join-Path $dir 'obama.jpg'))
    $script:glitchImg = [System.Drawing.Image]::FromFile((Join-Path $dir 'glitch.jpg'))

    $quote = [char]34
    $musicPath = Join-Path $dir 'music.mp3'
    $staticPath = Join-Path $dir 'static.mp3'
    Invoke-Mci ('open ' + $quote + $musicPath + $quote + ' type mpegvideo alias music')
    Invoke-Mci ('open ' + $quote + $staticPath + $quote + ' type mpegvideo alias static')
    Invoke-Mci 'setaudio music volume to 1000'
    Invoke-Mci 'setaudio static volume to 1000'

    $musicLengthMs = Get-MciLength 'music'
    if ($musicLengthMs -gt 0) {
        $script:musicLength = $musicLengthMs / 1000.0
        $script:nextMusicLoop = $script:musicLength
    }

    $script:f = New-Object System.Windows.Forms.Form
    $script:f.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance,NonPublic').SetValue($script:f, $true, $null)
    $script:f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $script:f.WindowState = [System.Windows.Forms.FormWindowState]::Maximized
    $script:f.TopMost = $true
    $script:f.BackColor = [System.Drawing.Color]::Black

    $script:f.Add_FormClosing({
        param($sender, $e)
        if (-not $script:allowClose) {
            $e.Cancel = $true
        }
    })

    $script:f.Add_Paint({
        param($sender, $e)
        $g = $e.Graphics
        $g.Clear([System.Drawing.Color]::Black)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $w = $script:f.ClientSize.Width
        $h = $script:f.ClientSize.Height

        if ($script:elapsed -lt 6) {
            if ($script:elapsed -lt 4) {
                $g.DrawImage($script:obamaImg, 0, 0, $w, $h)
            } else {
                $opacity = [Math]::Max(0.0, 1.0 - (($script:elapsed - 4.0) / 2.0))
                $attributes = New-Object System.Drawing.Imaging.ImageAttributes
                $matrix = New-Object System.Drawing.Imaging.ColorMatrix
                $matrix.Matrix33 = [single]$opacity
                $attributes.SetColorMatrix($matrix)
                $rect = [System.Drawing.Rectangle]::new(0, 0, $w, $h)
                $g.DrawImage($script:obamaImg, $rect, 0, 0, $script:obamaImg.Width, $script:obamaImg.Height, [System.Drawing.GraphicsUnit]::Pixel, $attributes)
                $attributes.Dispose()
            }
        } elseif ($script:alpha -gt 0) {
            $attributes = New-Object System.Drawing.Imaging.ImageAttributes
            $matrix = New-Object System.Drawing.Imaging.ColorMatrix
            $matrix.Matrix33 = [single]$script:alpha
            $attributes.SetColorMatrix($matrix)
            $rect = [System.Drawing.Rectangle]::new(0, 0, $w, $h)
            $g.DrawImage($script:img, $rect, 0, 0, $script:img.Width, $script:img.Height, [System.Drawing.GraphicsUnit]::Pixel, $attributes)
            $attributes.Dispose()
        }

        if ($script:glitchesEnabled -and $script:flash -gt 0) {
            $g.DrawImage($script:glitchImg, 0, 0, $w, $h)
        }
    })

    $script:t = New-Object System.Windows.Forms.Timer
    $script:t.Interval = 10
    $script:t.Add_Tick({
        param($sender, $e)
        if ($null -eq $script:clock) {
            return
        }

        $script:elapsed = $script:clock.Elapsed.TotalSeconds

        if ($script:elapsed -lt 10) {
            $script:alpha = 0.0
        } elseif ($script:elapsed -lt 20.573) {
            $script:alpha = [Math]::Min(1.0, ($script:elapsed - 10.0) / 10.573)
        } else {
            $script:alpha = 1.0
        }

        if ($script:elapsed -ge 20.573 -and -not $script:glitchesEnabled) {
            $script:glitchesEnabled = $true
            $script:nextGlitch = $script:elapsed + 1 + $script:rng.NextDouble() * 3
        }

        if ($script:glitchesEnabled -and $script:elapsed -ge $script:nextGlitch -and $script:flash -le 0) {
            $script:flashDuration = 80 + $script:rng.NextDouble() * 120
            $script:flash = $script:flashDuration
            [void](Send-Mci 'stop static')
            [void](Send-Mci 'seek static to start')
            [void](Send-Mci 'play static')
            $script:nextGlitch = $script:elapsed + 1 + $script:rng.NextDouble() * 3
        }

        if ($script:flash -gt 0) {
            $script:flash -= 10
            if ($script:flash -le 0) {
                $script:flash = 0
                [void](Send-Mci 'stop static')
            }
        }

        if ($script:musicLength -gt 0 -and $script:elapsed -ge $script:nextMusicLoop) {
            [void](Send-Mci 'stop music')
            [void](Send-Mci 'seek music to start')
            [void](Send-Mci 'play music')
            $script:nextMusicLoop += $script:musicLength
            if ($script:nextMusicLoop -le $script:elapsed) {
                $script:nextMusicLoop = $script:elapsed + $script:musicLength
            }
        }

        $script:f.Invalidate()
    })

    $script:f.Add_Shown({
        param($sender, $e)
        try {
            [System.Windows.Forms.Cursor]::Hide()
            $script:cursorHidden = $true
            Invoke-Mci 'play music'
            $script:clock = [System.Diagnostics.Stopwatch]::StartNew()
            $script:t.Start()
            [void]$script:f.Activate()
            [ObungaNative]::BlockAll()
        } catch {
            $script:allowClose = $true
            $script:f.Close()
        }
    })

    [void]$script:f.ShowDialog()
} finally {
    if ($null -ne $script:t) {
        try { $script:t.Stop() } catch {}
        try { $script:t.Dispose() } catch {}
    }

    [ObungaNative]::UnblockAll()

    foreach ($command in @('stop music', 'stop static', 'close music', 'close static')) {
        try {
            [void][ObungaNative]::mciSendString($command, $null, 0, [IntPtr]::Zero)
        } catch {}
    }

    if ($script:cursorHidden) {
        try { [System.Windows.Forms.Cursor]::Show() } catch {}
        $script:cursorHidden = $false
    }

    foreach ($image in @($script:img, $script:obamaImg, $script:glitchImg)) {
        if ($null -ne $image) {
            try { $image.Dispose() } catch {}
        }
    }
}
