# 把 src/ 里的分段源码拼成单文件 index.html。
#   pwsh -File tools/level_editor/build.ps1
# 目的：网页编辑器可以单文件分发（双击就能用），源码仍然按职责分文件维护。
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$src = Join-Path $here 'src'
$out = Join-Path $here 'index.html'

$parts = @('shell.html', 'data.js', 'physics.js', 'ui.js', 'shell-bottom.html')
$text = foreach ($part in $parts) {
  Get-Content (Join-Path $src $part) -Raw -Encoding UTF8
}
# 统一成 LF，避免 Windows 上 CRLF 混入 JS 字符串以外的部分。
$joined = ($text -join '') -replace "`r`n", "`n"
[System.IO.File]::WriteAllText($out, $joined, (New-Object System.Text.UTF8Encoding($false)))
Write-Host ("wrote {0} ({1:N0} bytes)" -f $out, (Get-Item $out).Length)
