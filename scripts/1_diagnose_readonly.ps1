<#
.SYNOPSIS
    Read-only Windows health and performance diagnostic audit.
.DESCRIPTION
    Collects system specs, storage health, temp/cache sizes, top RAM/CPU processes,
    startup items, pending reboot flags, Windows Update status, and TPM/Secure Boot
    readiness WITHOUT modifying any system settings or deleting files.
.PARAMETER OutDir
    Directory where Markdown and JSON reports are written. Defaults to ./reports.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\1_diagnose_readonly.ps1
#>
[CmdletBinding()]
param(
    [string]$OutDir = (Join-Path (Get-Location) "reports")
)

$ErrorActionPreference = "SilentlyContinue"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$mdPath = Join-Path $OutDir "diagnostic_$timestamp.md"
$jsonPath = Join-Path $OutDir "diagnostic_$timestamp.json"

function Get-FolderSizeMB {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue |
        Measure-Object -Property Length -Sum).Sum
    if (-not $sum) { return 0 }
    return [math]::Round($sum / 1MB, 1)
}

Write-Host "[1/6] Collecting OS and hardware summary..." -ForegroundColor Cyan
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$totalRamGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2)
$freeRamGB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
$uptime = (Get-Date) - $os.LastBootUpTime

Write-Host "[2/6] Checking disks and physical storage health..." -ForegroundColor Cyan
$volumes = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
    $sizeGB = [math]::Round($_.Size / 1GB, 1)
    $freeGB = [math]::Round($_.FreeSpace / 1GB, 1)
    $freePct = if ($_.Size -gt 0) { [math]::Round(($_.FreeSpace / $_.Size) * 100, 1) } else { 0 }
    [PSCustomObject]@{
        Drive   = $_.DeviceID
        Label   = $_.VolumeName
        SizeGB  = $sizeGB
        FreeGB  = $freeGB
        FreePct = $freePct
    }
}
$physDisks = Get-PhysicalDisk | Select-Object FriendlyName, MediaType, HealthStatus, OperationalStatus

Write-Host "[3/6] Measuring safe-to-clean temp and cache folders..." -ForegroundColor Cyan
$tempSizes = [ordered]@{
    UserTempMB         = Get-FolderSizeMB $env:TEMP
    WindowsTempMB      = Get-FolderSizeMB "C:\Windows\Temp"
    SoftwareDistribMB  = Get-FolderSizeMB "C:\Windows\SoftwareDistribution\Download"
}
$totalCleanableMB = ($tempSizes.Values | Measure-Object -Sum).Sum

Write-Host "[4/6] Listing startup entries and top RAM processes..." -ForegroundColor Cyan
$startupItems = Get-CimInstance Win32_StartupCommand |
    Select-Object Name, Command, Location |
    Sort-Object Name
$topRam = Get-Process |
    Sort-Object WorkingSet64 -Descending |
    Select-Object -First 10 Name, Id, @{Name = "RAM_MB"; Expression = { [math]::Round($_.WorkingSet64 / 1MB, 1) } }, CPU

Write-Host "[5/6] Checking power plan, pending reboot, and Win11 readiness..." -ForegroundColor Cyan
$powerPlan = (powercfg /getactivescheme) -join " "
$pendingReboot = (
    (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending") -or
    (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired")
)
$tpmStatus = try {
    $t = Get-Tpm
    if ($t) { "Present=$($t.TpmPresent), Ready=$($t.TpmReady)" } else { "Unknown" }
} catch { "Requires Admin or Unsupported" }

$secureBoot = try {
    Confirm-SecureBootUEFI
} catch { "Unknown (Legacy BIOS or Non-Admin)" }

$bitlocker = try {
    Get-BitLockerVolume | Select-Object MountPoint, ProtectionStatus, VolumeStatus
} catch { @() }

Write-Host "[6/6] Writing Markdown and JSON reports..." -ForegroundColor Cyan
$wingetAvailable = [bool](Get-Command winget -ErrorAction SilentlyContinue)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

$reportData = [ordered]@{
    GeneratedAt       = (Get-Date).ToString("o")
    ComputerName      = $env:COMPUTERNAME
    IsAdmin           = $isAdmin
    OS                = "$($os.Caption) ($($os.Version), Build $($os.BuildNumber))"
    ManufacturerModel = "$($cs.Manufacturer) $($cs.Model)"
    CPU               = $cpu.Name
    TotalRAM_GB       = $totalRamGB
    FreeRAM_GB        = $freeRamGB
    UptimeHours       = [math]::Round($uptime.TotalHours, 1)
    PowerPlan         = $powerPlan
    PendingReboot     = $pendingReboot
    TPM               = $tpmStatus
    SecureBoot        = "$secureBoot"
    WingetAvailable   = $wingetAvailable
    TempSizesMB       = $tempSizes
    TotalCleanableMB  = [math]::Round($totalCleanableMB, 1)
    Volumes           = @($volumes)
    PhysicalDisks     = @($physDisks)
    BitLocker         = @($bitlocker)
    StartupCount      = @($startupItems).Count
    StartupItems      = @($startupItems)
    TopRAMProcesses   = @($topRam)
}

$reportData | ConvertTo-Json -Depth 5 | Set-Content -Path $jsonPath -Encoding UTF8

$volLines = ($volumes | ForEach-Object {
    $warn = if ($_.FreePct -lt 15) { " (LOW SPACE)" } else { "" }
    "| $($_.Drive) | $($_.Label) | $($_.SizeGB) GB | $($_.FreeGB) GB | $($_.FreePct)%$warn |"
}) -join "`n"

$diskLines = ($physDisks | ForEach-Object {
    "| $($_.FriendlyName) | $($_.MediaType) | $($_.HealthStatus) | $($_.OperationalStatus) |"
}) -join "`n"

$ramLines = ($topRam | ForEach-Object {
    "| $($_.Name) | $($_.Id) | $($_.RAM_MB) MB |"
}) -join "`n"

$startupLines = ($startupItems | Select-Object -First 20 | ForEach-Object {
    "- **$($_.Name)** — ``$($_.Location)``"
}) -join "`n"

$md = @"
# Windows Diagnostic Report (Read-Only)

- **Generated:** $($reportData.GeneratedAt)
- **Device:** $($reportData.ComputerName) — $($reportData.ManufacturerModel)
- **OS:** $($reportData.OS)
- **CPU:** $($reportData.CPU)
- **Memory:** $freeRamGB GB free / $totalRamGB GB total
- **Uptime:** $([math]::Round($uptime.TotalHours, 1)) hours
- **Admin Context:** $isAdmin
- **Winget Available:** $wingetAvailable
- **Pending Reboot:** $pendingReboot
- **Power Plan:** ``$powerPlan``
- **TPM:** $tpmStatus
- **Secure Boot:** $secureBoot

## Storage Volumes
| Drive | Label | Size | Free | Free % |
| :--- | :--- | ---: | ---: | ---: |
$volLines

## Physical Disks
| Model | Type | Health | Status |
| :--- | :--- | :--- | :--- |
$diskLines

## Reclaimable Temp / Cache (Estimate)
- User Temp (`$env:TEMP`): **$($tempSizes.UserTempMB) MB**
- Windows Temp (`C:\Windows\Temp`): **$($tempSizes.WindowsTempMB) MB**
- Windows Update Download Cache: **$($tempSizes.SoftwareDistribMB) MB**
- **Estimated Total:** **$([math]::Round($totalCleanableMB, 1)) MB**

## Top 10 RAM Processes
| Process | PID | Working Set |
| :--- | ---: | ---: |
$ramLines

## Startup Entries ($($reportData.StartupCount) total; first 20)
$startupLines

## Recommended Next Step
1. Review this report with the owner before making changes.
2. Preview safe cleanup & health checks with:
   ``.\scripts\2_safe_optimize.ps1`` (DryRun is enabled by default).
3. Apply only after approval with:
   ``.\scripts\2_safe_optimize.ps1 -Apply``
4. For Windows 10/11 upgrade or clean reinstall prep, run:
   ``.\scripts\3_windows_upgrade_prep.ps1``
"@

Set-Content -Path $mdPath -Value $md -Encoding UTF8

Write-Host ""
Write-Host "Done (read-only). No changes were made." -ForegroundColor Green
Write-Host "Markdown Report : $mdPath"
Write-Host "JSON Report     : $jsonPath"
