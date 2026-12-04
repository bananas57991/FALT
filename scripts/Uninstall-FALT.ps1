#Requires -RunAsAdministrator
$ErrorActionPreference = "Stop"

$InstallDir  = "C:\ProgramData\FALT"
$HostsPath   = "$env:SystemRoot\System32\drivers\etc\hosts"
$DaemonTask  = "FALT-Daemon"
$RefreshTask = "FALT-CertRefresh"

# 1. Stop and remove Scheduled Tasks
foreach ($TaskName in @($DaemonTask, $RefreshTask)) {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Write-Host "[*] Stopping and removing scheduled task $TaskName..."
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    }
}

# Ensure any lingering python process running falt_d.py is terminated
Get-CimInstance Win32_Process -Filter "Name LIKE 'python%.exe'" |
    Where-Object { $_.CommandLine -like "*falt_d.py*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

# 2. Remove FALT certificate from Windows Trusted Root store
Write-Host "[*] Removing FALT certificate from Windows Trusted Root store..."
Get-ChildItem -Path Cert:\LocalMachine\Root |
    Where-Object { $_.Subject -eq "CN=FALT" } |
    Remove-Item -Force -ErrorAction SilentlyContinue

# 3. Clean FALT entry from hosts file
if (Test-Path $HostsPath) {
    $Lines = Get-Content -Path $HostsPath
    $Filtered = $Lines | Where-Object { $_ -notmatch "^\s*127\.0\.0\.1\s+FALT(\s|$)" }
    if ($Lines.Count -ne $Filtered.Count) {
        Write-Host "[*] Removing FALT entry from $HostsPath..."
        Set-Content -Path $HostsPath -Value $Filtered
    }
}

# 4. Delete installation directory
if (Test-Path $InstallDir) {
    Write-Host "[*] Removing $InstallDir..."
    Remove-Item -Recurse -Force $InstallDir
}

Write-Host "[+] FALT has been completely uninstalled from Windows."
