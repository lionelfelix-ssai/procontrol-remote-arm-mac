# Removes the USB fix. Pro Control Studio stays installed.
$ErrorActionPreference = 'Stop'
if (Get-Process ProControlStudio -ErrorAction SilentlyContinue) { throw 'Close Pro Control Studio, then run this again.' }
$task = 'Pro Control USB driver'
if (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $task -Confirm:$false }
$dir = Join-Path $env:ProgramFiles 'ProControlUsb'
$target = Join-Path ${env:ProgramFiles(x86)} 'Pro Control\winusb.dll'; $record = Join-Path $dir 'winusb.dll'
if ((Test-Path -LiteralPath $target) -and (Test-Path -LiteralPath $record) -and
    (Get-FileHash -LiteralPath $target).Hash -eq (Get-FileHash -LiteralPath $record).Hash) { Remove-Item -LiteralPath $target -Force }
if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
Write-Host 'Removed.'
