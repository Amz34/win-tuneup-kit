<#
.SYNOPSIS
    Official Windows 10/11 upgrade and clean reinstall preparation assistant.
.DESCRIPTION
    Checks upgrade prerequisites (free disk space, TPM, Secure Boot, BitLocker status),
    prints ONLY official Microsoft download URLs, and optionally exports third-party
    drivers to a local folder using Export-WindowsDriver.
.PARAMETER ExportDrivers
    Export installed third-party drivers to DriverBackupDir (requires Admin).
.PARAMETER DriverBackupDir
    Destination folder for exported drivers. Defaults to ./driver-backup.
.EXAMPLE
    .\scripts\3_windows_upgrade_prep.ps1
    .\scripts\3_windows_upgrade_prep.ps1 -ExportDrivers -DriverBackupDir D:\driver-backup
#>
[CmdletBinding()]
param(
    [switch]$ExportDrivers,
    [string]$DriverBackupDir = (Join-Path (Get-Location) "driver-backup")
)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

Write-Host "=== Windows Upgrade & Download Prep ===" -ForegroundColor Cyan

# 1. Free disk space check (recommend >= 25 GB free on C: for in-place upgrade)
$cDrive = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$freeGB = [math]::Round($cDrive.FreeSpace / 1GB, 1)
$diskOk = if ($freeGB -ge 25) { "PASS" } else { "LOW (Need >= 25 GB free)" }
Write-Host ("Free Space on C: : {0} GB -> {1}" -f $freeGB, $diskOk)

# 2. TPM & Secure Boot check
$tpmText = try {
    $t = Get-Tpm
    if ($t) { "Present=$($t.TpmPresent), Ready=$($t.TpmReady)" } else { "Unknown" }
} catch { "Requires Admin or Unsupported" }
Write-Host "TPM Status       : $tpmText"

$sbText = try {
    Confirm-SecureBootUEFI
} catch { "Unknown (Legacy BIOS or Non-Admin)" }
Write-Host "Secure Boot      : $sbText"

# 3. BitLocker reminder (critical before BIOS/OS reinstall)
Write-Host "BitLocker Check  :"
try {
    $bl = Get-BitLockerVolume
    foreach ($v in $bl) {
        Write-Host ("  {0} -> Protection={1}, Status={2}" -f $v.MountPoint, $v.ProtectionStatus, $v.VolumeStatus)
    }
    Write-Warning "If BitLocker is ON, confirm the recovery key is saved in the owner's Microsoft account BEFORE reinstalling or updating BIOS."
} catch {
    Write-Host "  Unable to query BitLocker (requires Admin or Home edition)."
}

# 4. Optional driver export
if ($ExportDrivers) {
    if (-not $isAdmin) {
        Write-Warning "Driver export requires an elevated (Administrator) PowerShell session."
    } else {
        New-Item -ItemType Directory -Path $DriverBackupDir -Force | Out-Null
        Write-Host "Exporting third-party drivers to: $DriverBackupDir ..." -ForegroundColor Cyan
        Export-WindowsDriver -Online -Destination $DriverBackupDir | Out-Null
        Write-Host "Driver export completed." -ForegroundColor Green
    }
} else {
    Write-Host "Tip: Run with -ExportDrivers (as Admin) to back up drivers before a clean reinstall."
}

# 5. Official download links ONLY (never unofficial mirrors or activators)
Write-Host ""
Write-Host "=== Official Download Sources (Verified HTTPS) ===" -ForegroundColor Green
Write-Host "Windows 11 ISO / Installation Assistant : https://www.microsoft.com/software-download/windows11"
Write-Host "Windows 10 ISO / Media Creation Tool    : https://www.microsoft.com/software-download/windows10"
Write-Host "PC Health Check (Win11 eligibility)     : https://aka.ms/GetPCHealthCheckApp"
Write-Host "RustDesk (open-source remote support)   : https://rustdesk.com/"
Write-Host "Official Windows App Installer (winget) : https://aka.ms/getwinget"
Write-Host ""
Write-Host "Compliance Note: This kit uses ONLY official Microsoft downloads and open-source tools."
Write-Host "Do NOT use unauthorized activators, cracked ISOs, or unverified driver packs."
