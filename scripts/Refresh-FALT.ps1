#Requires -RunAsAdministrator
$ErrorActionPreference = "Stop"

$InstallDir = "C:\ProgramData\FALT"
$CertDir    = "$InstallDir\certs"
$CertFile   = "$CertDir\falt.crt"
$KeyFile    = "$CertDir\falt.key"
$DaemonTask = "FALT-Daemon"

Write-Host "[*] Generating 3072-bit RSA SSL certificate (valid 825 days)..."
if (-not (Test-Path $CertDir)) {
    New-Item -ItemType Directory -Path $CertDir -Force | Out-Null
}
Remove-Item -Path $CertFile, $KeyFile -Force -ErrorAction SilentlyContinue

# Remove any previous FALT certificate from LocalMachine\Root
Get-ChildItem -Path Cert:\LocalMachine\Root | Where-Object { $_.Subject -eq "CN=FALT" } | Remove-Item -Force -ErrorAction SilentlyContinue

# Check for OpenSSL (e.g., from Git for Windows), otherwise use native PowerShell
$OpenSsl = Get-Command openssl -ErrorAction SilentlyContinue
if (-not $OpenSsl -and (Test-Path "C:\Program Files\Git\usr\bin\openssl.exe")) {
    $OpenSsl = @{ Source = "C:\Program Files\Git\usr\bin\openssl.exe" }
}

if ($OpenSsl) {
    & $OpenSsl.Source req -x509 -newkey rsa:3072 `
        -keyout $KeyFile `
        -out $CertFile `
        -sha256 -days 825 `
        -nodes `
        -subj "/CN=FALT" `
        -addext "subjectAltName=DNS:FALT" 2>$null
} else {
    # Native Windows fallback without OpenSSL
    $Cert = New-SelfSignedCertificate `
        -Subject "CN=FALT" `
        -DnsName "FALT" `
        -KeyAlgorithm RSA `
        -KeyLength 3072 `
        -HashAlgorithm SHA256 `
        -KeyExportPolicy Exportable `
        -NotAfter (Get-Date).AddDays(825) `
        -CertStoreLocation "Cert:\LocalMachine\My"

    # Export PEM certificate
    $CertPem = "-----BEGIN CERTIFICATE-----`r`n" + [Convert]::ToBase64String($Cert.RawData, [Base64FormattingOptions]::InsertLineBreaks) + "`r`n-----END CERTIFICATE-----"
    Set-Content -Path $CertFile -Value $CertPem -Encoding Ascii

    # Export PEM private key (.NET 5+ / PowerShell 7+ or RSACng fallback)
    $RsaKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($Cert)
    $KeyBytes = $RsaKey.ExportPkcs8PrivateKey()
    $KeyPem = "-----BEGIN PRIVATE KEY-----`r`n" + [Convert]::ToBase64String($KeyBytes, [Base64FormattingOptions]::InsertLineBreaks) + "`r`n-----END PRIVATE KEY-----"
    Set-Content -Path $KeyFile -Value $KeyPem -Encoding Ascii

    Remove-Item -Path "Cert:\LocalMachine\My\$($Cert.Thumbprint)" -Force
}

# Restrict key permissions to Administrators and SYSTEM only
icacls $KeyFile /inheritance:r /grant:r "Administrators:(F)" "SYSTEM:(F)" | Out-Null

Write-Host "[*] Installing certificate into Windows Trusted Root Certification Authorities..."
certutil.exe -addstore -f "ROOT" $CertFile | Out-Null

# Restart daemon task if running so it loads the new certificate
$Task = Get-ScheduledTask -TaskName $DaemonTask -ErrorAction SilentlyContinue
if ($Task -and $Task.State -eq "Running") {
    Write-Host "[*] Restarting $DaemonTask to load new certificates..."
    Stop-ScheduledTask -TaskName $DaemonTask
    Start-ScheduledTask -TaskName $DaemonTask
}

Write-Host "[+] FALT certificates refreshed and Windows trust store updated."
