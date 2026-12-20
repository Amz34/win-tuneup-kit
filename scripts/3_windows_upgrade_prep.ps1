<#
.SYNOPSIS
    Crash-proof official Windows 10/11 upgrade and clean reinstall prep assistant.
.DESCRIPTION
    Checks upgrade prerequisites (free disk space, battery/AC, TPM, Secure Boot,
    BitLocker, Windows Defender state) with full try/catch isolation, prints ONLY
    official Microsoft HTTPS download links, and optionally exports third-party
    drivers using Export-WindowsDriver after validating free destination space.
    Never modifies boot config, registry, Defender, UAC, or ExecutionPolicy.
.PARAMETER ExportDrivers
    Export installed third-party drivers to DriverBackupDir (requires Admin + >=3 GB free).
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

$ErrorActionPreference = "Continue"

function Invoke-SafeProbe {
    param([scriptblock]$Script, $Fallback = "Restricted/Unavailable")
    try {
        $res = & $Script
        if ($null -eq $res -or "$res" -eq "") { return $Fallback }
        return $res
    } catch {
        return $Fallback
    }
}

$isAdmin = Invoke-SafeProbe {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
} $false

Write-Host "=== Windows Upgrade & Official Download Prep v1.1.0 ===" -ForegroundColor Cyan
Write-Host "Admin Context : $isAdmin"

# 1. Free disk space check (recommend >= 25 GB free on C: for in-place upgrade)
$freeGB = Invoke-SafeProbe {
    $cDrive = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop
    [math]::Round($cDrive.FreeSpace / 1GB, 1)
} -1
if ($freeGB -ge 0) {
    $diskOk = if ($freeGB -ge 25) { "PASS" } else { "LOW (Need >= 25 GB free before upgrade)" }
    Write-Host ("Free Space C: : {0} GB -> {1}" -f $freeGB, $diskOk)
} else {
    Write-Host "Free Space C: : Restricted/Unavailable"
}

# 2. Battery / AC check (prevent power-loss bricking during upgrade)
$battery = Invoke-SafeProbe {
    $b = Get-CimInstance Win32_Battery -ErrorAction Stop | Select-Object -First 1
    if ($b) {
        $state = if ($b.BatteryStatus -eq 1) { "Discharging" } else { "AC/Charging" }
        "$($b.EstimatedChargeRemaining)% ($state)"
    } else { "Desktop / No Battery" }
} "Desktop / Unknown"
Write-Host "Power Status  : $battery"

# 3. Defender Real-Time status (verify protected before downloads)
$defStatus = Invoke-SafeProbe {
    "RealTimeProtection=$((Get-MpComputerStatus -ErrorAction Stop).RealTimeProtectionEnabled)"
} "Restricted/Unavailable"
Write-Host "Defender      : $defStatus"

# 4. TPM & Secure Boot check
$tpmText = Invoke-SafeProbe {
    $t = Get-Tpm -ErrorAction Stop
    "Present=$($t.TpmPresent), Ready=$($t.TpmReady)"
} "Requires Admin or Unsupported"
Write-Host "TPM Status    : $tpmText"

$sbText = Invoke-SafeProbe {
    "$(Confirm-SecureBootUEFI -ErrorAction Stop)"
} "Unknown (Legacy BIOS or Non-Admin)"
Write-Host "Secure Boot   : $sbText"

# 5. BitLocker reminder (critical before BIOS/OS reinstall)
Write-Host "BitLocker     :"
$bl = @(Invoke-SafeProbe {
    Get-BitLockerVolume -ErrorAction Stop | Select-Object MountPoint, ProtectionStatus, VolumeStatus
} @())
if ($bl.Count -gt 0) {
    foreach ($v in $bl) {
        Write-Host ("  {0} -> Protection={1}, Status={2}" -f $v.MountPoint, $v.ProtectionStatus, $v.VolumeStatus)
    }
    Write-Warning "If BitLocker is ON, verify the recovery key is saved in the owner's Microsoft account BEFORE reinstalling or updating BIOS."
} else {
    Write-Host "  Unable to query BitLocker (requires Admin, Pro/Enterprise, or policy access)."
}

# 6. Optional driver export with free-space guard
if ($ExportDrivers) {
    if (-not $isAdmin) {
        Write-Host "SKIPPED driver export: requires Administrator PowerShell." -ForegroundColor Yellow
    } else {
        try {
            New-Item -ItemType Directory -Path $DriverBackupDir -Force -ErrorAction Stop | Out-Null
            $targetRoot = (Split-Path -Qualifier (Resolve-Path -LiteralPath $DriverBackupDir).Path)
            $destFreeGB = Invoke-SafeProbe {
                $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$targetRoot'" -ErrorAction Stop
                [math]::Round($d.FreeSpace / 1GB, 1)
            } -1
            if ($destFreeGB -ge 0 -and $destFreeGB -lt 3) {
                Write-Host "SKIPPED driver export: destination $targetRoot has only $destFreeGB GB free (need >= 3 GB)." -ForegroundColor Yellow
            } else {
                Write-Host "Exporting third-party drivers to: $DriverBackupDir ..." -ForegroundColor Cyan
                Export-WindowsDriver -Online -Destination $DriverBackupDir -ErrorAction Stop | Out-Null
                Write-Host "OK: Driver export completed." -ForegroundColor Green
            }
        } catch {
            Write-Host "SKIPPED driver export (permission/policy error): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
} else {
    Write-Host "Tip: Run with -ExportDrivers (as Admin) to back up drivers before a clean reinstall."
}

# 7. Official download links ONLY (never unofficial mirrors or activators)
Write-Host ""
Write-Host "=== Official Download Sources (Verified HTTPS) ===" -ForegroundColor Green
Write-Host "Windows 11 ISO / Installation Assistant : https://www.microsoft.com/software-download/windows11"
Write-Host "Windows 10 ISO / Media Creation Tool    : https://www.microsoft.com/software-download/windows10"
Write-Host "PC Health Check (Win11 eligibility)     : https://aka.ms/GetPCHealthCheckApp"
Write-Host "Official Windows App Installer (winget) : https://aka.ms/getwinget"
Write-Host "Microsoft PowerShell Execution Policies : https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies"
Write-Host "RustDesk (open-source remote support)   : https://rustdesk.com/"
Write-Host ""
Write-Host "Compliance Note: Uses ONLY official Microsoft downloads and open-source tools."
Write-Host "Never disable Defender/SmartScreen/UAC or use unofficial ISOs or activators."
