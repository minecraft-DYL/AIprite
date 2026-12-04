# Bilibili cover generator (meme edition): edits the ORIGINAL whale image in place -
# erases the old bubble text and draws new text with a matching font. NO pixelation.
#
# Usage (from any ASCII-safe directory; GDI+ throws a generic error on non-ASCII paths):
#   powershell -NoProfile -ExecutionPolicy Bypass -File examples/make_covers_bubble.ps1 <srcJpg> <outDir>
#   <outDir> MUST be an ASCII path (e.g. %TEMP%\opencode); copy the PNGs into output/ afterwards.
#
# Outputs: jingjing_cover_1026.png (master), cover_16x9.png (1280x720), cover_4x3.png (960x720).
# The 1026x1026 master is scaled to a 720x720 square and centred on the page background colour.
param(
  [string]$srcPath = "D:\else\deepseek-o-jing-jing.jpg",
  [string]$outDir = "$env:TEMP\opencode"
)
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = "Stop"

$src = New-Object System.Drawing.Bitmap($srcPath)
Write-Host ("src size: {0}x{1}" -f $src.Width, $src.Height)

# --- sample colors ---
$bg = $src.GetPixel(10, 10)                       # page background
$bub = $src.GetPixel(520, 110)                    # bubble interior (above text, right side)
# text colour = darkest pixel in the old text area
$navy = [System.Drawing.Color]::Black
$best = 999999
for ($y = 160; $y -le 320; $y += 3) {
  for ($x = 120; $x -le 560; $x += 3) {
    $p = $src.GetPixel($x, $y)
    $lum = $p.R * 299 + $p.G * 587 + $p.B * 114
    if ($lum -lt $best) { $best = $lum; $navy = $p }
  }
}
Write-Host ("bg={0},{1},{2} bub={3},{4},{5} navy={6},{7},{8}" -f $bg.R,$bg.G,$bg.B,$bub.R,$bub.G,$bub.B,$navy.R,$navy.G,$navy.B)

# --- erase old text: replace non-white strokes with per-row bright average (keeps gradient) ---
# boxes are in source coords, tuned to stop just inside the bubble border:
# main text block + a small patch for the rightmost ellipsis dot.
$boxes = @(
  @(118, 550, 155, 335),
  @(518, 564, 298, 338)
)
$rowAvg = @{}
foreach ($b in $boxes) {
  for ($y = $b[2]; $y -le $b[3]; $y++) {
    if (-not $rowAvg.ContainsKey($y)) { $rowAvg[$y] = @{ r = 0; g = 0; b = 0; n = 0 } }
    $acc = $rowAvg[$y]
    for ($x = $b[0]; $x -le $b[1]; $x++) {
      $p = $src.GetPixel($x, $y)
      $lum = ($p.R * 299 + $p.G * 587 + $p.B * 114) / 1000
      if ($lum -ge 249) { $acc.r += $p.R; $acc.g += $p.G; $acc.b += $p.B; $acc.n++ }
    }
  }
}
foreach ($b in $boxes) {
  for ($y = $b[2]; $y -le $b[3]; $y++) {
    $acc = $rowAvg[$y]
    if ($acc.n -eq 0) { continue }
    $rep = [System.Drawing.Color]::FromArgb(255, [int]($acc.r / $acc.n), [int]($acc.g / $acc.n), [int]($acc.b / $acc.n))
    for ($x = $b[0]; $x -le $b[1]; $x++) {
      $p = $src.GetPixel($x, $y)
      $lum = ($p.R * 299 + $p.G * 587 + $p.B * 114) / 1000
      if ($lum -lt 249) { $src.SetPixel($x, $y, $rep) }
    }
  }
}

$g = [System.Drawing.Graphics]::FromImage($src)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

# --- draw new text, two centred lines, matching original navy ---
$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
$font = New-Object System.Drawing.Font("Microsoft YaHei", 100, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
$ink = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, $navy.R, $navy.G, $navy.B))
$t1 = [string][char]0x6211 + [char]0x4E5F + [char]0x8981          # wo ye yao
$t2 = [string][char]0x753B + [char]0x5417 + [char]0xFF1F          # hua ma ?
$sf = New-Object System.Drawing.StringFormat
$sf.Alignment = [System.Drawing.StringAlignment]::Center
$sf.LineAlignment = [System.Drawing.StringAlignment]::Center
$r1 = New-Object System.Drawing.RectangleF(60, 125, 550, 125)
$r2 = New-Object System.Drawing.RectangleF(60, 250, 550, 125)
$g.DrawString($t1, $font, $ink, $r1, $sf)
$g.DrawString($t2, $font, $ink, $r2, $sf)
$g.Dispose()

if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$mid = Join-Path $outDir "jingjing_cover_1026.png"
$src.Save($mid, [System.Drawing.Imaging.ImageFormat]::Png)
$src.Dispose()

# --- export 16:9 (1280x720) and 4:3 (960x720), square centred on bg colour ---
foreach ($spec in @(@{w=1280;h=720;name="cover_16x9.png"}, @{w=960;h=720;name="cover_4x3.png"})) {
  $W = $spec.w; $H = $spec.h
  $out = New-Object System.Drawing.Bitmap($W, $H)
  $g2 = [System.Drawing.Graphics]::FromImage($out)
  $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g2.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $fillBg = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, $bg.R, $bg.G, $bg.B))
  $g2.FillRectangle($fillBg, 0, 0, $W, $H)
  $side = $H
  $x0 = [int](($W - $side) / 2)
  $g2.DrawImage([System.Drawing.Image]::FromFile($mid), $x0, 0, $side, $side)
  $g2.Dispose()
  $p = Join-Path $outDir $spec.name
  $out.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $out.Dispose()
  Write-Host ("saved {0} ({1}x{2})" -f $p, $W, $H)
}
Write-Host "done"
