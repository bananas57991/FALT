#Requires -RunAsAdministrator
param(
    [switch]$AutoRenew
)

$ErrorActionPreference = "Stop"

$InstallDir  = "C:\ProgramData\FALT"
$CertDir     = "$InstallDir\certs"
$CertFile    = "$CertDir\falt.crt"
$KeyFile     = "$CertDir\falt.key"
$HostsPath   = "$env:SystemRoot\System32\drivers\etc\hosts"
$HostsEntry  = "127.0.0.1   FALT"
$DaemonTask  = "FALT-Daemon"
$RefreshTask = "FALT-CertRefresh"
$RepoUrl     = "https://github.com/bananas57991/FALT.git"

# 1. Verify Python 3
$PythonCmd = Get-Command python -ErrorAction SilentlyContinue
if (-not $PythonCmd) {
    $PythonCmd = Get-Command python3 -ErrorAction SilentlyContinue
}
if (-not $PythonCmd) {
    Write-Error "Python 3 was not found in PATH. Please install Python 3 first."
}
$PythonExe = $PythonCmd.Source

# 2. Deploy repository to C:\ProgramData\FALT
$LocalRepoRoot = Split-Path -Parent $PSScriptRoot
if (Test-Path "$InstallDir\.git") {
    Write-Host "[*] Updating existing repository in $InstallDir..."
    git -C $InstallDir pull --ff-only
} elseif (Test-Path "$LocalRepoRoot\falt_d.py") {
    Write-Host "[*] Copying local FALT repository to $InstallDir..."
    if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    Copy-Item -Path "$LocalRepoRoot\*" -Destination $InstallDir -Recurse -Force
} else {
    Write-Host "[*] Cloning FALT into $InstallDir..."
    if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
    git clone $RepoUrl $InstallDir
}

# 3. Configure Windows hosts file idempotently
$HostsContent = Get-Content -Path $HostsPath -Raw -ErrorAction SilentlyContinue
if ($HostsContent -match "(?m)^\s*127\.0\.0\.1\s+FALT(\s|$)") {
    Write-Host "[*] hosts file already contains FALT entry."
} else {
    Write-Host "[*] Adding '127.0.0.1   FALT' to $HostsPath..."
    Add-Content -Path $HostsPath -Value "`r`n$HostsEntry"
}

# 4. Generate SSL certificate & apply system trust via Refresh-FALT.ps1
$RefreshScript = Get-ChildItem -Path $InstallDir -Filter "Refresh-FALT.ps1" -Recurse | Select-Object -First 1
if (-not $RefreshScript) {
    Write-Error "Could not locate Refresh-FALT.ps1 inside $InstallDir."
}
& $RefreshScript.FullName

# 5. Register Task Scheduler job to run daemon at startup as SYSTEM
Write-Host "[*] Configuring Windows Task Scheduler daemon ($DaemonTask)..."
Unregister-ScheduledTask -TaskName $DaemonTask -Confirm:$false -ErrorAction SilentlyContinue

$Action    = New-ScheduledTaskAction -Execute $PythonExe -Argument "`"$InstallDir\falt_d.py`" --certfile `"$CertFile`" --keyfile `"$KeyFile`"" -WorkingDirectory $InstallDir
$Trigger   = New-ScheduledTaskTrigger -AtStartup
$Principal = New-ScheduledTaskPrincipal -UserId "NT AUTHORITY\SYSTEM" -LogonType ServiceAccount -RunLevel Highest
$Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Days 0) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)

Register-ScheduledTask -TaskName $DaemonTask -Action $Action -Trigger $Trigger -Principal $Principal -Settings $Settings | Out-Null
Start-ScheduledTask -TaskName $DaemonTask
Write-Host "[+] FALT daemon started and scheduled to run at startup."

# 6. Optional: Register 6-month auto-renewal task
if ($AutoRenew) {
    Write-Host "[*] Configuring automatic certificate renewal task ($RefreshTask)..."
    Unregister-ScheduledTask -TaskName $RefreshTask -Confirm:$false -ErrorAction SilentlyContinue

    $RefAction  = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$($RefreshScript.FullName)`""
    $RefTrigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddDays(180) -RepetitionInterval (New-TimeSpan -Days 180)
    $RefSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable

    Register-ScheduledTask -TaskName $RefreshTask -Action $RefAction -Trigger $RefTrigger -Principal $Principal -Settings $RefSettings | Out-Null
    Write-Host "[+] Automatic certificate renewal enabled (every 180 days)."
}
