# Generates the COILFALL application icon in the game's own palette.
#
#   powershell -ExecutionPolicy Bypass -File tools/make_icon.ps1
#
# Writes:  icon.png         256x256, used by project.godot (window + taskbar)
#          icon.ico         multi-size Windows executable icon
#
# Everything is vector-drawn here so the icon can be regenerated on any machine
# without a design tool. Palette matches shaft_art.gd / coil_hud.gd.

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$SS   = 4                       # supersampling factor
$BASE = 256 * $SS               # draw at 1024 px, then downsample
$S    = [single]($BASE / 256.0) # design unit -> pixels

function C([int]$r, [int]$g, [int]$b, [int]$a = 255) {
    return [System.Drawing.Color]::FromArgb($a, $r, $g, $b)
}
function New-Pt([single]$x, [single]$y) { return [System.Drawing.PointF]::new($x, $y) }
function New-Rect([single]$x, [single]$y, [single]$w, [single]$h) {
    return [System.Drawing.RectangleF]::new($x, $y, $w, $h)
}
function New-Pen($color, [single]$w) { return [System.Drawing.Pen]::new($color, $w) }
function New-Brush($color) { return [System.Drawing.SolidBrush]::new($color) }

$INK   = C 10 17 27
$DEEP  = C 8 14 22
$EDGE  = C 68 100 117
$STEEL = C 38 63 77
$PALE  = C 217 247 237
$MINT  = C 126 242 206
$AMBER = C 255 180 118

# Rounded-rectangle path.
function New-RoundPath([System.Drawing.RectangleF]$rect, [single]$radius) {
    $p = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $d = 2 * $radius
    $p.AddArc($rect.X, $rect.Y, $d, $d, 180, 90)
    $p.AddArc($rect.Right - $d, $rect.Y, $d, $d, 270, 90)
    $p.AddArc($rect.Right - $d, $rect.Bottom - $d, $d, $d, 0, 90)
    $p.AddArc($rect.X, $rect.Bottom - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

function New-IconBitmap {
    $bmp = [System.Drawing.Bitmap]::new($BASE, $BASE, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode      = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.PixelOffsetMode    = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality

    # --- rounded dark plate: the shaft backdrop ---------------------------
    $pad  = 10 * $S
    $side = $BASE - 2 * $pad
    $rect = New-Rect $pad $pad $side $side
    $path = New-RoundPath $rect (46 * $S)

    $bg = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
        (New-Pt 0 0), (New-Pt 0 $BASE), (C 21 36 48), $DEEP)
    $g.FillPath($bg, $path)
    $g.DrawPath((New-Pen $EDGE (3.0 * $S)), $path)

    # --- faint shaft walls, behind everything -----------------------------
    $cx = [single]($BASE / 2)
    $saved = $g.Clip
    $g.SetClip($path, [System.Drawing.Drawing2D.CombineMode]::Intersect)
    $wallPen = New-Pen (C 30 50 61) ([single](1.4 * $S))
    foreach ($dx in @(-96, 96)) {
        $x = [single]($cx + $dx * $S)
        $g.DrawLine($wallPen, $x, [single](28 * $S), $x, [single](228 * $S))
        # rivet ticks along each wall
        for ($y = 46; $y -lt 224; $y += 30) {
            $g.DrawLine($wallPen, [single]($x - 8 * $S), [single]($y * $S), [single]($x + 8 * $S), [single]($y * $S))
        }
    }
    $g.Clip = $saved

    # --- falling arrows, left and right -----------------------------------
    $tickPen = New-Pen (C 58 88 104) ([single](5.0 * $S))
    $tickPen.EndCap = [System.Drawing.Drawing2D.LineCap]::ArrowAnchor
    foreach ($dx in @(-72, 72)) {
        $x = [single]($cx + $dx * $S)
        $g.DrawLine($tickPen, $x, [single](118 * $S), $x, [single](166 * $S))
    }

    # --- coil spring: a sine helix between head and foot ------------------
    # A sine wave whose ends sit on the centre line reads as a real coil and
    # stays symmetric, unlike a plain zigzag.
    $springTop = [single](92 * $S)
    $springBot = [single](172 * $S)
    $turns = 4.5
    $amp   = [single](28 * $S)
    $steps = 96
    $pts = [System.Collections.Generic.List[System.Drawing.PointF]]::new()
    for ($i = 0; $i -le $steps; $i++) {
        $t = $i / [double]$steps
        $y = [single]($springTop + ($springBot - $springTop) * $t)
        $x = [single]($cx + $amp * [Math]::Sin(2 * [Math]::PI * $turns * $t))
        $pts.Add((New-Pt $x $y))
    }

    # dark underlay makes the mint spring pop off the dark plate
    $coilShadow = New-Pen (C 8 14 22) ([single](13.0 * $S))
    $coilShadow.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $g.DrawLines($coilShadow, $pts.ToArray())

    $coilPen = New-Pen $MINT ([single](8.5 * $S))
    $coilPen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $coilPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $coilPen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
    $g.DrawLines($coilPen, $pts.ToArray())

    # --- head: pale block with a mint visor -------------------------------
    $hw = [single](58 * $S); $hh = [single](40 * $S)
    $headRect = New-Rect ([single]($cx - $hw / 2)) ([single](50 * $S)) $hw $hh
    $g.FillPath((New-Brush $PALE), (New-RoundPath $headRect ([single](11 * $S))))
    $g.FillRectangle((New-Brush (C 16 40 51)), [single]($cx - 24 * $S), [single]($headRect.Y + 11 * $S), [single](48 * $S), [single](13 * $S))
    $g.FillRectangle((New-Brush $MINT), [single]($cx - 16 * $S), [single]($headRect.Y + 15 * $S), [single](32 * $S), [single](5 * $S))

    # --- foot: steel plate -------------------------------------------------
    $fw = [single](100 * $S); $fh = [single](24 * $S)
    $footRect = New-Rect ([single]($cx - $fw / 2)) ([single]($springBot - 2 * $S)) $fw $fh
    $g.FillPath((New-Brush (C 173 202 199)), (New-RoundPath $footRect ([single](7 * $S))))
    $g.FillRectangle((New-Brush $STEEL), [single]($footRect.X + 5 * $S), [single]($footRect.Y + 14 * $S), [single]($footRect.Width - 10 * $S), [single](4 * $S))

    # --- cracked plate under the foot: amber hazard -----------------------
    $plate = New-Rect ([single]($cx - 84 * $S)) ([single](212 * $S)) ([single](168 * $S)) ([single](20 * $S))
    $g.FillRectangle((New-Brush (C 92 59 50)), $plate)
    $g.FillRectangle((New-Brush $AMBER), [single]($plate.X + 3 * $S), [single]($plate.Y + 2 * $S), [single]($plate.Width - 6 * $S), [single](5 * $S))

    $crackPen = New-Pen (C 36 26 32) ([single](3.0 * $S))
    $crackPen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Bevel
    $crack = @(
        (New-Pt ([single]($cx - 34 * $S)) $plate.Y),
        (New-Pt ([single]($cx - 8 * $S)) ([single]($plate.Y + 11 * $S))),
        (New-Pt ([single]($cx + 14 * $S)) ([single]($plate.Y + 2 * $S))),
        (New-Pt ([single]($cx + 36 * $S)) ([single]($plate.Y + 13 * $S)))
    )
    $g.DrawLines($crackPen, $crack)

    $g.Dispose()
    return $bmp
}

function Resize-Bitmap([System.Drawing.Bitmap]$src, [int]$size) {
    $dst = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($dst)
    $g.InterpolationMode  = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode    = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.DrawImage($src, [System.Drawing.Rectangle]::new(0, 0, $size, $size))
    $g.Dispose()
    return $dst
}

function Get-PngBytes([System.Drawing.Bitmap]$bmp) {
    $ms = [System.IO.MemoryStream]::new()
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $bytes = $ms.ToArray()
    $ms.Dispose()
    return ,$bytes
}

# --------------------------------------------------------------------------
$master = New-IconBitmap

$pngPath = Join-Path $root 'icon.png'
$png256 = Resize-Bitmap $master 256
$png256.Save($pngPath, [System.Drawing.Imaging.ImageFormat]::Png)
$png256.Dispose()

$icoDir = $root
$icoPath = Join-Path $icoDir 'icon.ico'

# PNG-compressed ICO (Vista+): 6-byte header, one 16-byte directory entry per
# image, then the PNG payloads. Explorer, the shell and Godot all read it.
$sizes  = @(16, 24, 32, 48, 64, 128, 256)
$images = @()
foreach ($sz in $sizes) {
    $b = Resize-Bitmap $master $sz
    $images += [pscustomobject]@{ Size = $sz; Bytes = (Get-PngBytes $b) }
    $b.Dispose()
}

$fs = [System.IO.File]::Create($icoPath)
$bw = [System.IO.BinaryWriter]::new($fs)
$bw.Write([uint16]0)
$bw.Write([uint16]1)
$bw.Write([uint16]$images.Count)

$offset = 6 + 16 * $images.Count
foreach ($img in $images) {
    $dim = if ($img.Size -ge 256) { 0 } else { $img.Size }
    $bw.Write([byte]$dim)
    $bw.Write([byte]$dim)
    $bw.Write([byte]0)
    $bw.Write([byte]0)
    $bw.Write([uint16]1)
    $bw.Write([uint16]32)
    $bw.Write([uint32]$img.Bytes.Length)
    $bw.Write([uint32]$offset)
    $offset += $img.Bytes.Length
}
foreach ($img in $images) { $bw.Write($img.Bytes) }
$bw.Flush(); $bw.Dispose(); $fs.Dispose()

$master.Dispose()

Write-Host ("icon.png   {0}" -f $pngPath)
Write-Host ("icon.ico   {0}  ({1} sizes, {2:N1} KB)" -f $icoPath, $images.Count, ((Get-Item $icoPath).Length / 1KB))
