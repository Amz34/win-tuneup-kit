<#
.SYNOPSIS
    Read-only, crash-proof Windows health and zero-degradation baseline audit.
.DESCRIPTION
    Collects system specs, storage health, temp/cache sizes, top RAM processes,
    startup items, Windows Defender/security state, battery/AC status, and
    TPM/Secure Boot/BitLocker readiness WITHOUT modifying any settings or files.
    Every probe is wrapped in try/catch so non-admin or policy-restricted laptops
    never crash or trigger permission blocks.
.PARAMETER OutDir
    Directory where Markdown and JSON reports are written. Defaults to ./reports.
.PARAMETER CompareWith
    Optional path to a previous diagnostic JSON report to print a Before/After
    zero-degradation check (disk free space, RAM, Defender, power plan, startup count).
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\1_diagnose_readonly.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\1_diagnose_readonly.ps1 -CompareWith .\reports\diagnostic_BEFORE.json
#>
[CmdletBinding()]
param(
    [string]$OutDir = (Join-Path (Get-Location) "reports"),
    [string]$CompareWith = ""
)

$ErrorActionPreference = "SilentlyContinue"
try {
    New-Item -ItemType Directory -Path $OutDir -Force -ErrorAction Stop | Out-Null
} catch {
    $OutDir = Join-Path $env:TEMP "win-tuneup-kit-reports"
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
    Write-Warning "Default OutDir was not writable; falling back to: $OutDir"
}

$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$mdPath = Join-Path $OutDir "diagnostic_$timestamp.md"
$jsonPath = Join-Path $OutDir "diagnostic_$timestamp.json"

function Get-FolderSizeMB {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return 0 }
    try {
        $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue |
            Measure-Object -Property Length -Sum).Sum
        if (-not $sum) { return 0 }
        return [math]::Round($sum / 1MB, 1)
    } catch { return 0 }
}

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

Write-Host "[1/7] Collecting OS and hardware summary..." -ForegroundColor Cyan
$os = Invoke-SafeProbe { Get-CimInstance Win32_OperatingSystem -ErrorAction Stop } $null
$cs = Invoke-SafeProbe { Get-CimInstance Win32_ComputerSystem -ErrorAction Stop } $null
$cpu = Invoke-SafeProbe { Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1 } $null
$totalRamGB = if ($cs -and $cs.TotalPhysicalMemory) { [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) } else { 0 }
$freeRamGB = if ($os -and $os.FreePhysicalMemory) { [math]::Round($os.FreePhysicalMemory / 1MB, 2) } else { 0 }
$uptimeHours = if ($os -and $os.LastBootUpTime) { [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalHours, 1) } else { 0 }

Write-Host "[2/7] Checking disks and physical storage health..." -ForegroundColor Cyan
$volumes = @(Invoke-SafeProbe {
    Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction Stop | ForEach-Object {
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
} @())
$physDisks = @(Invoke-SafeProbe {
    Get-PhysicalDisk -ErrorAction Stop | Select-Object FriendlyName, MediaType, HealthStatus, OperationalStatus
} @())

Write-Host "[3/7] Measuring safe-to-clean temp and cache folders..." -ForegroundColor Cyan
$tempSizes = [ordered]@{
    UserTempMB        = Get-FolderSizeMB $env:TEMP
    WindowsTempMB     = Get-FolderSizeMB "C:\Windows\Temp"
    SoftwareDistribMB = Get-FolderSizeMB "C:\Windows\SoftwareDistribution\Download"
}
$totalCleanableMB = [math]::Round((($tempSizes.Values | Measure-Object -Sum).Sum), 1)

Write-Host "[4/7] Listing startup entries and top RAM processes..." -ForegroundColor Cyan
$startupItems = @(Invoke-SafeProbe {
    Get-CimInstance Win32_StartupCommand -ErrorAction Stop |
        Select-Object Name, Command, Location |
        Sort-Object Name
} @())
$topRam = @(Invoke-SafeProbe {
    Get-Process -ErrorAction Stop |
        Sort-Object WorkingSet64 -Descending |
        Select-Object -First 10 Name, Id, @{Name = "RAM_MB"; Expression = { [math]::Round($_.WorkingSet64 / 1MB, 1) } }
} @())

Write-Host "[5/7] Checking power, battery, Defender, and policy state..." -ForegroundColor Cyan
$powerPlan = Invoke-SafeProbe { (powercfg /getactivescheme) -join " " } "Unavailable"
$battery = Invoke-SafeProbe {
    $b = Get-CimInstance Win32_Battery -ErrorAction Stop | Select-Object -First 1
    if ($b) { "Charge=$($b.EstimatedChargeRemaining)%, Status=$($b.BatteryStatus)" } else { "Desktop/NoBattery" }
} "Desktop/NoBattery"
$defenderRTP = Invoke-SafeProbe {
    $mp = Get-MpComputerStatus -ErrorAction Stop
    if ($null -ne $mp.RealTimeProtectionEnabled) { "$($mp.RealTimeProtectionEnabled)" } else { "Unknown" }
} "Restricted/Unavailable"
$execPolicyEffective = Invoke-SafeProbe { "$(Get-ExecutionPolicy)" } "Unknown"
$pendingReboot = Invoke-SafeProbe {
    (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending") -or
    (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired")
} $false

Write-Host "[6/7] Checking TPM, Secure Boot, and BitLocker..." -ForegroundColor Cyan
$tpmStatus = Invoke-SafeProbe {
    $t = Get-Tpm -ErrorAction Stop
    "Present=$($t.TpmPresent), Ready=$($t.TpmReady)"
} "Requires Admin or Unsupported"
$secureBoot = Invoke-SafeProbe { "$(Confirm-SecureBootUEFI -ErrorAction Stop)" } "Unknown (Legacy BIOS or Non-Admin)"
$bitlocker = @(Invoke-SafeProbe {
    Get-BitLockerVolume -ErrorAction Stop | Select-Object MountPoint, ProtectionStatus, VolumeStatus
} @())

$wingetAvailable = [bool](Get-Command winget -ErrorAction SilentlyContinue)
$isAdmin = Invoke-SafeProbe {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
} $false
$cVol = $volumes | Where-Object { $_.Drive -eq "C:" } | Select-Object -First 1
$cFreeGB = if ($cVol) { [double]$cVol.FreeGB } else { 0 }

$reportData = [ordered]@{
    SchemaVersion          = "1.1.0"
    GeneratedAt            = (Get-Date).ToString("o")
    ComputerName           = $env:COMPUTERNAME
    IsAdmin                = $isAdmin
    OS                     = if ($os) { "$($os.Caption) ($($os.Version), Build $($os.BuildNumber))" } else { "Unavailable" }
    ManufacturerModel      = if ($cs) { "$($cs.Manufacturer) $($cs.Model)" } else { "Unavailable" }
    CPU                    = if ($cpu) { "$($cpu.Name)" } else { "Unavailable" }
    TotalRAM_GB            = $totalRamGB
    FreeRAM_GB             = $freeRamGB
    UptimeHours            = $uptimeHours
    PowerPlan              = "$powerPlan"
    Battery                = "$battery"
    DefenderRealTime       = "$defenderRTP"
    ExecutionPolicyProcess = "$execPolicyEffective"
    PendingReboot          = $pendingReboot
    TPM                    = "$tpmStatus"
    SecureBoot             = "$secureBoot"
    WingetAvailable        = $wingetAvailable
    C_FreeGB               = $cFreeGB
    TempSizesMB            = $tempSizes
    TotalCleanableMB       = $totalCleanableMB
    Volumes                = $volumes
    PhysicalDisks          = $physDisks
    BitLocker              = $bitlocker
    StartupCount           = $startupItems.Count
    StartupItems           = $startupItems
    TopRAMProcesses        = $topRam
}

# Optional Zero-Degradation Before/After Comparison
$diffSection = ""
if ($CompareWith -and (Test-Path -LiteralPath $CompareWith)) {
    try {
        $before = Get-Content -LiteralPath $CompareWith -Raw | ConvertFrom-Json
        $diskDelta = [math]::Round($cFreeGB - [double]$before.C_FreeGB, 2)
        $ramDelta = [math]::Round($freeRamGB - [double]$before.FreeRAM_GB, 2)
        $startupDelta = $startupItems.Count - [int]$before.StartupCount
        $defOk = if ("$($before.DefenderRealTime)" -eq "True" -and "$defenderRTP" -ne "True") { "WARNING: Changed!" } else { "PASS (Unchanged/Protected)" }
        $planOk = if ("$($before.PowerPlan)" -eq "$powerPlan") { "PASS (Unchanged)" } else { "INFO: Changed" }
        $diskStatus = if ($diskDelta -ge -0.5) { "PASS" } else { "CHECK (Free space decreased)" }
        $diffSection = @"

## Zero-Degradation Check (vs ``$CompareWith``)
| Metric | Before | After | Delta / Status |
| :--- | ---: | ---: | :--- |
| C: Free Space (GB) | $($before.C_FreeGB) | $cFreeGB | $diskDelta GB ($diskStatus) |
| Free RAM (GB) | $($before.FreeRAM_GB) | $freeRamGB | $ramDelta GB |
| Startup Entries | $($before.StartupCount) | $($startupItems.Count) | $startupDelta |
| Defender Real-Time | $($before.DefenderRealTime) | $defenderRTP | $defOk |
| Power Plan | Unchanged check | - | $planOk |
"@
        Write-Host "Zero-Degradation Check: C: delta=${diskDelta}GB, RAM delta=${ramDelta}GB, Defender=$defOk" -ForegroundColor Green
    } catch {
        Write-Warning "Could not compare against ${CompareWith}: $($_.Exception.Message)"
    }
}

Write-Host "[7/7] Writing Markdown and JSON reports..." -ForegroundColor Cyan
$reportData | ConvertTo-Json -Depth 5 | Set-Content -Path $jsonPath -Encoding UTF8

$volLines = ($volumes | ForEach-Object {
    $warn = if ($_.FreePct -lt 15) { " (LOW SPACE)" } else { "" }
    "| $($_.Drive) | $($_.Label) | $($_.SizeGB) GB | $($_.FreeGB) GB | $($_.FreePct)%$warn |"
}) -join "`n"

$diskLines = if ($physDisks.Count -gt 0) {
    ($physDisks | ForEach-Object {
        "| $($_.FriendlyName) | $($_.MediaType) | $($_.HealthStatus) | $($_.OperationalStatus) |"
    }) -join "`n"
} else {
    "| Restricted/Non-Admin | - | - | - |"
}

$ramLines = ($topRam | ForEach-Object {
    "| $($_.Name) | $($_.Id) | $($_.RAM_MB) MB |"
}) -join "`n"

$startupLines = ($startupItems | Select-Object -First 20 | ForEach-Object {
    "- **$($_.Name)** — ``$($_.Location)``"
}) -join "`n"

$md = @"
# Windows Diagnostic Report (Read-Only, v1.1.0)

- **Generated:** $($reportData.GeneratedAt)
- **Device:** $($reportData.ComputerName) — $($reportData.ManufacturerModel)
- **OS:** $($reportData.OS)
- **CPU:** $($reportData.CPU)
- **Memory:** $freeRamGB GB free / $totalRamGB GB total
- **Uptime:** $uptimeHours hours
- **Admin Context:** $isAdmin
- **Power / Battery:** $battery
- **Power Plan:** ``$powerPlan``
- **Defender Real-Time Protection:** $defenderRTP
- **Effective ExecutionPolicy:** $execPolicyEffective
- **Winget Available:** $wingetAvailable
- **Pending Reboot:** $pendingReboot
- **TPM:** $tpmStatus
- **Secure Boot:** $secureBoot
$diffSection

## Storage Volumes
| Drive | Label | Size | Free | Free % |
| :--- | :--- | ---: | ---: | ---: |
$volLines

## Physical Disks
| Model | Type | Health | Status |
| :--- | :--- | :--- | :--- |
$diskLines

## Reclaimable Temp / Cache (Estimate)
- User Temp (``$env:TEMP``): **$($tempSizes.UserTempMB) MB**
- Windows Temp (``C:\Windows\Temp``): **$($tempSizes.WindowsTempMB) MB**
- Windows Update Download Cache: **$($tempSizes.SoftwareDistribMB) MB**
- **Estimated Total:** **$totalCleanableMB MB**

## Top 10 RAM Processes
| Process | PID | Working Set |
| :--- | ---: | ---: |
$ramLines

## Startup Entries ($($reportData.StartupCount) total; first 20)
$startupLines

## Recommended Next Step (Least Privilege)
1. Preview safe cleanup (DryRun default, makes zero changes):
   ``powershell -NoProfile -Scope Process -ExecutionPolicy Bypass -File .\scripts\2_safe_optimize.ps1``
2. Apply only after approval:
   ``powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\2_safe_optimize.ps1 -Apply``
3. Run again with ``-CompareWith "$jsonPath"`` to verify zero degradation.
"@

Set-Content -Path $mdPath -Value $md -Encoding UTF8

Write-Host ""
Write-Host "Done (read-only). No settings, permissions, or files were changed." -ForegroundColor Green
Write-Host "Markdown Report : $mdPath"
Write-Host "JSON Report     : $jsonPath"
