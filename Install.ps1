# Installs Pro Control Studio (without its incompatible USB driver) and the USB fix.
#   -StudioInstaller <path>  use this copy of the vendor's installer
#   -FixOnly                 skip Studio, install only the USB fix
#   -UnpackOnly <folder>     unpack and verify the vendor's installer there, install nothing
param([string]$StudioInstaller, [switch]$FixOnly, [string]$UnpackOnly)
$ErrorActionPreference = 'Stop'
$home_ = Join-Path $env:ProgramFiles 'ProControlUsb'
$studioDir = Join-Path ${env:ProgramFiles(x86)} 'Pro Control'
$studioExe = Join-Path $studioDir 'ProControlStudio.exe'
$taskName = 'Pro Control USB driver'
$addon = Join-Path $PSScriptRoot 'addon\winusb.dll'

$me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run Install.cmd, or start PowerShell as administrator.' }
if ((Get-CimInstance Win32_Processor | Select-Object -First 1).Architecture -ne 12) {
    throw 'This is not Windows on ARM. Use the normal Pro Control Studio installer; its own USB driver works here.' }

if (-not $UnpackOnly) {
    if (-not (Test-Path -LiteralPath $addon)) { throw 'addon\winusb.dll is missing. Extract the whole ZIP, then run this again.' }
    if (Get-Process ProControlStudio -ErrorAction SilentlyContinue) { throw 'Close Pro Control Studio, then run this again.' }
}

function Expand-Studio($exe, $dir) {
    # The vendor's installer is a WiX bundle: cabinets appended to an exe. The first holds a manifest, the next the packages.
    Add-Type -TypeDefinition @'
using System; using System.IO; using System.Collections.Generic;
public static class Cabs { public static List<string> Split(string exe, string dir) {
  byte[] d = File.ReadAllBytes(exe); var r = new List<string>();
  for (int i = 0; i < d.Length - 36; i++) {
    if (d[i] != 'M' || d[i+1] != 'S' || d[i+2] != 'C' || d[i+3] != 'F' || BitConverter.ToInt32(d, i+4) != 0) continue;
    int n = BitConverter.ToInt32(d, i + 8); if (n < 1000 || n > d.Length - i || d[i+25] != 1) continue;
    string f = Path.Combine(dir, "c" + r.Count + ".cab");
    using (var o = File.Create(f)) o.Write(d, i, n);
    r.Add(f); i += n - 1; }
  return r; } }
'@
    $cabs = [Cabs]::Split($exe, $dir)
    if ($cabs.Count -lt 2) { throw 'This file is not the offline Pro Control Studio installer.' }
    foreach ($n in 0, 1) {
        New-Item -ItemType Directory -Force "$dir\$n" | Out-Null
        & "$env:WINDIR\System32\expand.exe" $cabs[$n] '-F:*' "$dir\$n" | Out-Null
        if ($LASTEXITCODE) { throw "Could not unpack the installer (expand.exe: $LASTEXITCODE)." }
        Remove-Item -LiteralPath $cabs[$n]
    }
    $x = New-Object Xml.XmlDocument; $x.Load("$dir\0\0")
    $files = @{}
    foreach ($p in $x.BurnManifest.Payload) {
        $f = "$dir\1\$($p.SourcePath)"
        if ((Get-FileHash -LiteralPath $f -Algorithm SHA1).Hash -ne $p.Hash) { throw "$($p.Id) is damaged. Download the installer again." }
        $files[$p.Id] = $f
    }
    foreach ($p in $x.BurnManifest.Chain.ChildNodes) {
        # Left out: the USB driver (no ARM version) and the bundle's own helper program.
        if ($p.Id -like 'ProControlUSB*' -or $p.Id -eq 'InstallerHelper') { continue }
        $ext = if ($p.LocalName -eq 'MsiPackage') { 'msi' } else { 'exe' }
        $new = "$dir\$($p.Id).$ext"; Move-Item -LiteralPath $files[$p.Id] $new -Force
        [pscustomobject]@{ Id = $p.Id; Type = $ext; Path = $new; Args = $p.InstallArguments
            NeedsDir = [bool](@($p.MsiProperty) | Where-Object { $_.Id -eq 'TARGETDIR' }) }
    }
}

function Find-StudioInstaller {
    $places = $PSScriptRoot, (Join-Path $env:USERPROFILE 'Downloads'), '\\Mac\Home\Downloads'
    foreach ($p in $places) {
        $f = Get-ChildItem -Path $p -Filter 'Pro*Control*Studio*.exe' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($f) { return $f.FullName }
    }
}

if ($UnpackOnly) {
    if (-not $StudioInstaller) { $StudioInstaller = Find-StudioInstaller }
    New-Item -ItemType Directory -Force $UnpackOnly | Out-Null
    Expand-Studio $StudioInstaller (Resolve-Path $UnpackOnly).Path; return
}

# Program Files is writable only by administrators, which matters because the task runs as SYSTEM.
New-Item -ItemType Directory -Force $home_ | Out-Null

if (-not $FixOnly -and -not (Test-Path -LiteralPath $studioExe)) {
    if (-not $StudioInstaller) { $StudioInstaller = Find-StudioInstaller }
    if (-not $StudioInstaller) { throw 'Pro Control Studio installer not found. Download it, put it next to Install.cmd, and run this again.' }
    Write-Host "Unpacking $StudioInstaller"
    $stage = Join-Path $home_ 'setup'
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    New-Item -ItemType Directory $stage | Out-Null
    Copy-Item -LiteralPath $StudioInstaller "$stage\studio.exe"
    foreach ($p in @(Expand-Studio "$stage\studio.exe" $stage)) {
        Write-Host "  Installing $($p.Id)"
        if ($p.Type -eq 'msi') {
            $a = "/i `"$($p.Path)`" /qn /norestart ALLUSERS=1 /l*v `"$home_\$($p.Id).log`""
            if ($p.NeedsDir) { $a += " TARGETDIR=`"$studioDir`"" }
            $r = Start-Process msiexec.exe -ArgumentList $a -Wait -PassThru
        } else { $r = Start-Process $p.Path -ArgumentList $p.Args -Wait -PassThru }
        # 3010: restart needed. 1638 and 5100: this or a newer version is already installed.
        if ($r.ExitCode -notin 0, 3010, 1638, 5100) { throw "$($p.Id) failed with code $($r.ExitCode). Logs are in $home_" }
    }
    Remove-Item -LiteralPath $stage -Recurse -Force
}

Write-Host 'Installing the USB fix'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'bind.ps1') $home_ -Force
Unblock-File -LiteralPath "$home_\bind.ps1"

# The download fix: a small winusb.dll beside Studio. See addon\winusb.c.
# The copy in $home_ records which file is ours, so nobody else's file is replaced or removed.
$target = Join-Path $studioDir 'winusb.dll'; $record = Join-Path $home_ 'winusb.dll'
$ours = @($addon, $record | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { (Get-FileHash -LiteralPath $_).Hash })
if (-not (Test-Path -LiteralPath $studioDir)) {
    Write-Warning 'Pro Control Studio is not installed, so the download fix was skipped. Run this again after installing Studio.'
} elseif ((Test-Path -LiteralPath $target) -and (Get-FileHash -LiteralPath $target).Hash -notin $ours) {
    Write-Warning "$target is not from this project, so it was left alone and the download fix was skipped."
} else {
    foreach ($f in $target, $record) { Copy-Item -LiteralPath $addon $f -Force; Unblock-File -LiteralPath $f }
}

# Windows logs event 400 with no driver name when it sets up a device it has no driver for.
$query = '<QueryList><Query Id="0" Path="Microsoft-Windows-Kernel-PnP/Configuration"><Select Path="Microsoft-Windows-Kernel-PnP/Configuration">*[System[EventID=400]] and *[EventData[Data[@Name="DriverName"]="null"]]</Select></Query></QueryList>'
$class = Get-CimClass MSFT_TaskEventTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
$trigger = New-CimInstance -CimClass $class -ClientOnly
$trigger.Subscription = $query; $trigger.Enabled = $true; $trigger.Delay = 'PT1S'
$action = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$home_\bind.ps1`""
$principal = New-ScheduledTaskPrincipal -UserId SYSTEM -LogonType ServiceAccount -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -MultipleInstances Queue
Register-ScheduledTask -TaskName $taskName -Description 'Gives Pro Control USB devices the built-in WinUSB driver.' -Trigger $trigger -Action $action -Principal $principal -Settings $settings -Force | Out-Null

# Covers a remote that is already plugged in.
Start-ScheduledTask -TaskName $taskName
Write-Host 'Done. Plug in the remote, wait about 15 seconds, then open Pro Control Studio and click Download.' -ForegroundColor Green
