<#
  从应用图标生成托盘用的单色图，输出 16/20/24/32 四档 × 深/浅两种墨色。

  为什么不是"整块按 alpha 填墨"：哲听的 logo 是黑色弹体 + 内部白色漩涡线，
  识别度全在那些白线上。按 alpha 填墨会得到一个没有细节的实心球（实测过，16px 下完全不可认）。
  所以蒙版取 **alpha × 暗度**：暗部上墨，白色纹路留成镂空负空间，漩涡才还在。

  用法: pwsh -NoProfile -File tools/gen-tray-icons.ps1
#>
param(
  [string]$Source = 'src-tauri/icons/128x128.png',
  [string]$OutDir = 'src-tauri/icons/tray',
  [int[]]$Sizes = @(16, 20, 24, 32)
)

Add-Type -AssemblyName System.Drawing

if (-not (Test-Path $Source)) { throw "找不到源图标: $Source" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# 墨色：深色任务栏用近白，浅色任务栏用近黑；都留一点灰度避免死板
$inks = [ordered]@{
  'dark'  = @{ R = 245; G = 245; B = 247 }   # 用于深色背景
  'light' = @{ R = 28;  G = 28;  B = 32  }   # 用于浅色背景
}

$src = [System.Drawing.Image]::FromFile((Resolve-Path $Source))
$made = @()

foreach ($size in $Sizes) {
  # 先高质量缩到目标尺寸，再在像素级做蒙版填色
  $scaled = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($scaled)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
  # 留 1px 安全边，16px 下边缘粘连最明显
  $pad = if ($size -le 16) { 1 } else { 0 }
  $rect = New-Object System.Drawing.Rectangle $pad, $pad, ($size - 2 * $pad), ($size - 2 * $pad)
  $g.DrawImage($src, $rect)
  $g.Dispose()

  foreach ($name in $inks.Keys) {
    $ink = $inks[$name]
    $out = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    for ($y = 0; $y -lt $size; $y++) {
      for ($x = 0; $x -lt $size; $x++) {
        $p = $scaled.GetPixel($x, $y)
        # 蒙版 = 原有 alpha × 暗度：亮的白色纹路变成镂空，黑色主体上墨
        $lum = ($p.R * 299 + $p.G * 587 + $p.B * 114) / 1000.0
        $coverage = (1.0 - ($lum / 255.0)) * ($p.A / 255.0)
        # 抬升一点对比，避免抗锯齿灰边让 16px 下整图发虚
        $a = [int]([Math]::Min(255.0, $coverage * 255.0 * 1.35))
        if ($a -lt 0) { $a = 0 }
        $out.SetPixel($x, $y, [System.Drawing.Color]::FromArgb($a, $ink.R, $ink.G, $ink.B))
      }
    }
    $path = Join-Path $OutDir "tray-$name-$size.png"
    $out.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $out.Dispose()
    $made += $path
  }
  $scaled.Dispose()
}
# 彩色 32px 回退（要在 $src.Dispose() 之前做）
$color = New-Object System.Drawing.Bitmap(32, 32, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gc = [System.Drawing.Graphics]::FromImage($color)
$gc.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$gc.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$gc.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, 32, 32))
$gc.Dispose()
$colorPath = Join-Path $OutDir 'tray-color-32.png'
$color.Save($colorPath, [System.Drawing.Imaging.ImageFormat]::Png)
$color.Dispose()
$made += $colorPath
$src.Dispose()

Write-Host "已生成 $($made.Count) 个托盘图标："
$made | ForEach-Object { Write-Host "  $_" }
