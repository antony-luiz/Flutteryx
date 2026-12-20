# Measures cold start of the release build: process launch -> first frame.
# Usage: powershell -File tool/measure_startup.ps1 [-Runs 5]
param([int]$Runs = 5, [string]$Exe = '')
$exe = if ($Exe) { $Exe } else { Join-Path $PSScriptRoot '..\build\windows\x64\runner\Release\flutteryx.exe' }
$probe = Join-Path $env:TEMP 'flutteryx_startup.txt'
$results = @()
for ($i = 0; $i -lt $Runs; $i++) {
  Remove-Item $probe -ErrorAction SilentlyContinue
  $env:FLUTTERLOOM_STARTUP_PROBE = $probe
  $start = [DateTimeOffset]::Now.ToUnixTimeMilliseconds()
  $p = Start-Process -FilePath $exe -PassThru
  $p.WaitForExit(20000) | Out-Null
  if (Test-Path $probe) {
    $parts = (Get-Content $probe).Split(' ')
    $total = [int64]$parts[0] - $start
    $results += $total
    Write-Output ("run {0}: {1} ms (main->frame {2} ms)" -f ($i + 1), $total, $parts[1])
  }
  Start-Sleep -Milliseconds 500
}
Remove-Item Env:FLUTTERLOOM_STARTUP_PROBE
if ($results.Count -gt 0) {
  $sorted = $results | Sort-Object
  Write-Output ("median: {0} ms" -f $sorted[[int]($sorted.Count / 2)])
}
