param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,

    [string]$OutputPngPath = "assets\app.png",
    [string]$OutputIcoPath = "assets\app.ico",
    [double]$CornerRadiusRatio = 0.22,
    [double]$InnerCropRatio = 0.015,
    [bool]$TrimWhiteMargin = $true
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing

if (-not (Test-Path -LiteralPath $InputPath)) {
    throw "Input image not found: $InputPath"
}

function New-RoundedRectPath {
    param(
        [float]$X,
        [float]$Y,
        [float]$Width,
        [float]$Height,
        [float]$Radius
    )
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $Radius * 2.0
    if ($d -le 0.0) {
        $path.AddRectangle([System.Drawing.RectangleF]::new($X, $Y, $Width, $Height))
        return $path
    }
    $path.AddArc($X, $Y, $d, $d, 180, 90)
    $path.AddArc($X + $Width - $d, $Y, $d, $d, 270, 90)
    $path.AddArc($X + $Width - $d, $Y + $Height - $d, $d, $d, 0, 90)
    $path.AddArc($X, $Y + $Height - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function Get-ContentBounds {
    param([System.Drawing.Bitmap]$Bitmap)
    $w = $Bitmap.Width
    $h = $Bitmap.Height
    $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
    $data = $Bitmap.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $stride = $data.Stride
        $byteCount = $stride * $h
        $bytes = New-Object byte[] $byteCount
        [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $byteCount)

        $minX = $w
        $minY = $h
        $maxX = -1
        $maxY = -1

        for ($y = 0; $y -lt $h; $y++) {
            $rowOffset = $y * $stride
            for ($x = 0; $x -lt $w; $x++) {
                $idx = $rowOffset + ($x * 4)
                $b = $bytes[$idx]
                $g = $bytes[$idx + 1]
                $r = $bytes[$idx + 2]
                $a = $bytes[$idx + 3]

                # Consider pixel as artwork content if non-transparent and not near-white background
                if ($a -gt 24 -and ($r -lt 240 -or $g -lt 240 -or $b -lt 240)) {
                    if ($x -lt $minX) { $minX = $x }
                    if ($x -gt $maxX) { $maxX = $x }
                    if ($y -lt $minY) { $minY = $y }
                    if ($y -gt $maxY) { $maxY = $y }
                }
            }
        }

        if ($maxX -lt $minX -or $maxY -lt $minY) {
            return New-Object System.Drawing.Rectangle(0, 0, $w, $h)
        }

        $cw = $maxX - $minX + 1
        $ch = $maxY - $minY + 1
        $side = [Math]::Max($cw, $ch)
        $cx = $minX + ($cw / 2.0)
        $cy = $minY + ($ch / 2.0)

        $sx = [int][Math]::Round($cx - ($side / 2.0))
        $sy = [int][Math]::Round($cy - ($side / 2.0))

        # Apply tiny inner bleed so dark emblem edges fill the rounded mask cleanly without white fringe
        if ($InnerCropRatio -gt 0.0) {
            $inset = [int][Math]::Round($side * $InnerCropRatio)
            $sx += $inset
            $sy += $inset
            $side -= ($inset * 2)
        }

        if ($sx -lt 0) { $sx = 0 }
        if ($sy -lt 0) { $sy = 0 }
        if ($sx + $side -gt $w) { $side = $w - $sx }
        if ($sy + $side -gt $h) { $side = $h - $sy }
        if ($side -lt 1) { return New-Object System.Drawing.Rectangle(0, 0, $w, $h) }

        return New-Object System.Drawing.Rectangle($sx, $sy, $side, $side)
    } finally {
        $Bitmap.UnlockBits($data)
    }
}

function Resize-SquareBitmap {
    param(
        [System.Drawing.Bitmap]$Source,
        [int]$Size
    )
    $dst = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($dst)
    try {
        $g.Clear([System.Drawing.Color]::Transparent)
        $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
        $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

        $srcRect = New-Object System.Drawing.Rectangle(0, 0, $Source.Width, $Source.Height)
        $dstRect = New-Object System.Drawing.Rectangle(0, 0, $Size, $Size)
        $g.DrawImage($Source, $dstRect, $srcRect, [System.Drawing.GraphicsUnit]::Pixel)
    } finally {
        $g.Dispose()
    }
    return $dst
}

function Get-DibIcoEntryBytes {
    param([System.Drawing.Bitmap]$Bitmap)
    $size = $Bitmap.Width
    $xorSize = $size * $size * 4
    $andRowBytes = [int]([Math]::Ceiling($size / 32.0) * 4)
    $andSize = $andRowBytes * $size

    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    try {
        # BITMAPINFOHEADER (40 bytes)
        $bw.Write([UInt32]40)                 # biSize
        $bw.Write([Int32]$size)               # biWidth
        $bw.Write([Int32]($size * 2))         # biHeight (XOR + AND)
        $bw.Write([UInt16]1)                  # biPlanes
        $bw.Write([UInt16]32)                 # biBitCount
        $bw.Write([UInt32]0)                  # biCompression (BI_RGB)
        $bw.Write([UInt32]($xorSize + $andSize)) # biSizeImage
        $bw.Write([Int32]0)                   # biXPelsPerMeter
        $bw.Write([Int32]0)                   # biYPelsPerMeter
        $bw.Write([UInt32]0)                  # biClrUsed
        $bw.Write([UInt32]0)                  # biClrImportant

        # Bottom-up BGRA pixel data (XOR mask)
        $xorBytes = New-Object byte[] $xorSize
        $andBytes = New-Object byte[] $andSize
        for ($y = 0; $y -lt $size; $y++) {
            $srcY = $size - 1 - $y
            $andRowStart = $y * $andRowBytes
            for ($x = 0; $x -lt $size; $x++) {
                $px = $Bitmap.GetPixel($x, $srcY)
                $idx = (($y * $size) + $x) * 4
                $xorBytes[$idx]     = $px.B
                $xorBytes[$idx + 1] = $px.G
                $xorBytes[$idx + 2] = $px.R
                $xorBytes[$idx + 3] = $px.A

                if ($px.A -eq 0) {
                    $byteIdx = $andRowStart + [int][Math]::Floor($x / 8)
                    $bitMask = [byte](128 -shr ($x % 8))
                    $andBytes[$byteIdx] = [byte]($andBytes[$byteIdx] -bor $bitMask)
                }
            }
        }

        $bw.Write($xorBytes)
        $bw.Write($andBytes)
        $bw.Flush()
        return ,([byte[]]$ms.ToArray())
    } finally {
        $bw.Dispose()
        $ms.Dispose()
    }
}

function Get-PngBytes {
    param([System.Drawing.Bitmap]$Bitmap)
    $ms = New-Object System.IO.MemoryStream
    try {
        $Bitmap.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        return ,([byte[]]$ms.ToArray())
    } finally {
        $ms.Dispose()
    }
}

# Resolve output paths relative to current directory if not rooted
$resolvedInput = (Resolve-Path -LiteralPath $InputPath).Path
$outPngFull = if ([System.IO.Path]::IsPathRooted($OutputPngPath)) { $OutputPngPath } else { Join-Path (Get-Location).Path $OutputPngPath }
$outIcoFull = if ([System.IO.Path]::IsPathRooted($OutputIcoPath)) { $OutputIcoPath } else { Join-Path (Get-Location).Path $OutputIcoPath }

$pngDir = Split-Path -Parent $outPngFull
$icoDir = Split-Path -Parent $outIcoFull
if (-not (Test-Path -LiteralPath $pngDir)) { New-Item -ItemType Directory -Path $pngDir -Force | Out-Null }
if (-not (Test-Path -LiteralPath $icoDir)) { New-Item -ItemType Directory -Path $icoDir -Force | Out-Null }

# Load source image into 32bpp ARGB bitmap
$rawImg = [System.Drawing.Image]::FromFile($resolvedInput)
$srcBmp = New-Object System.Drawing.Bitmap($rawImg.Width, $rawImg.Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
try {
    $gSrc = [System.Drawing.Graphics]::FromImage($srcBmp)
    try {
        $gSrc.Clear([System.Drawing.Color]::Transparent)
        $gSrc.DrawImage($rawImg, 0, 0, $rawImg.Width, $rawImg.Height)
    } finally {
        $gSrc.Dispose()
    }
} finally {
    $rawImg.Dispose()
}

# Crop and render 512x512 master PNG with anti-aliased rounded-square transparent corners
$masterSize = 512
$masterBmp = New-Object System.Drawing.Bitmap($masterSize, $masterSize, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
try {
    $cropRect = if ($TrimWhiteMargin) { Get-ContentBounds -Bitmap $srcBmp } else { New-Object System.Drawing.Rectangle(0, 0, $srcBmp.Width, $srcBmp.Height) }
    $gMaster = [System.Drawing.Graphics]::FromImage($masterBmp)
    $clipPath = New-RoundedRectPath -X 0 -Y 0 -Width $masterSize -Height $masterSize -Radius ([float]($masterSize * $CornerRadiusRatio))
    try {
        $gMaster.Clear([System.Drawing.Color]::Transparent)
        $gMaster.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
        $gMaster.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $gMaster.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $gMaster.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $gMaster.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

        # Use TextureBrush with rounded-path fill for crisp anti-aliased outer corners
        $croppedBmp = New-Object System.Drawing.Bitmap($masterSize, $masterSize, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try {
            $gCrop = [System.Drawing.Graphics]::FromImage($croppedBmp)
            try {
                $gCrop.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
                $gCrop.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $gCrop.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $gCrop.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                $dstRect = New-Object System.Drawing.Rectangle(0, 0, $masterSize, $masterSize)
                $gCrop.DrawImage($srcBmp, $dstRect, $cropRect, [System.Drawing.GraphicsUnit]::Pixel)
            } finally {
                $gCrop.Dispose()
            }

            $texBrush = New-Object System.Drawing.TextureBrush($croppedBmp)
            try {
                $texBrush.WrapMode = [System.Drawing.Drawing2D.WrapMode]::Clamp
                $gMaster.FillPath($texBrush, $clipPath)
            } finally {
                $texBrush.Dispose()
            }
        } finally {
            $croppedBmp.Dispose()
        }
    } finally {
        $clipPath.Dispose()
        $gMaster.Dispose()
    }

    $masterBmp.Save($outPngFull, [System.Drawing.Imaging.ImageFormat]::Png)

    # Build multi-resolution ICO: 16, 24, 32, 48, 64 as 32-bit BGRA DIB + 128, 256 as PNG
    $sizes = @(16, 24, 32, 48, 64, 128, 256)
    $entries = @()
    foreach ($sz in $sizes) {
        $resized = Resize-SquareBitmap -Source $masterBmp -Size $sz
        try {
            $bytes = if ($sz -ge 128) { Get-PngBytes -Bitmap $resized } else { Get-DibIcoEntryBytes -Bitmap $resized }
            $entries += [PSCustomObject]@{
                Size  = $sz
                Bytes = $bytes
            }
        } finally {
            $resized.Dispose()
        }
    }

    $fs = New-Object System.IO.FileStream($outIcoFull, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $bw = New-Object System.IO.BinaryWriter($fs)
    try {
        # ICONDIR header (6 bytes)
        $bw.Write([UInt16]0)                 # Reserved
        $bw.Write([UInt16]1)                 # Type = 1 (ICO)
        $bw.Write([UInt16]$entries.Count)    # Image count

        $offset = 6 + (16 * $entries.Count)
        foreach ($entry in $entries) {
            $dimByte = if ($entry.Size -ge 256) { [byte]0 } else { [byte]$entry.Size }
            $bw.Write($dimByte)              # bWidth
            $bw.Write($dimByte)              # bHeight
            $bw.Write([byte]0)               # bColorCount
            $bw.Write([byte]0)               # bReserved
            $bw.Write([UInt16]1)             # wPlanes
            $bw.Write([UInt16]32)            # wBitCount
            $bw.Write([UInt32]$entry.Bytes.Length) # dwBytesInRes
            $bw.Write([UInt32]$offset)       # dwImageOffset
            $offset += $entry.Bytes.Length
        }

        foreach ($entry in $entries) {
            [byte[]]$buf = $entry.Bytes
            $bw.Write($buf, 0, $buf.Length)
        }
        $bw.Flush()
    } finally {
        $bw.Dispose()
        $fs.Dispose()
    }

    Write-Output "Generated PNG: $outPngFull"
    Write-Output "Generated ICO: $outIcoFull ($($entries.Count) frames: $($sizes -join ', '))"
} finally {
    $masterBmp.Dispose()
    $srcBmp.Dispose()
}
