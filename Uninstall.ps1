# Removes the USB fix. Pro Control Studio stays installed.
$ErrorActionPreference = 'Stop'
$task = 'Pro Control USB driver'
if (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $task -Confirm:$false }
$dir = Join-Path $env:ProgramFiles 'ProControlUsb'
if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
Write-Host 'Removed.'
