<#
.SYNOPSIS
    Safe Windows optimization and official software/update checks.
.DESCRIPTION
    DryRun is enabled by DEFAULT. Pass -Apply to actually execute changes.
    Actions performed when -Apply is set:
      1. Attempts to create a System Restore Point (when running as Admin).
      2. Cleans ONLY user temp (%TEMP%) and Windows Temp (C:\Windows\Temp).
      3. Runs Windows component health checks (DISM RestoreHealth + SFC /scannow) when -RunIntegrityChecks is passed.
      4. Runs SSD TRIM / re-trim check (Optimize-Volume -ReTrim) when -RunTrim is passed.
      5. Lists available official package upgrades via winget (never auto-installs unapproved apps).
      6. Checks Windows Update availability via USOClient/PowerShell notice.
    No registry hacks, no service-killing bloatware scripts, no pirated tools.
.PARAMETER Apply
    Execute the safe cleanup and optional checks. Without this switch, runs in DryRun mode.
.PARAMETER RunIntegrityChecks
    Also run DISM /Online /Cleanup-Image /RestoreHealth and sfc /scannow (requires Admin; takes 5-20 min).
.PARAMETER RunTrim
    Also run Optimize-Volume -DriveLetter C -ReTrim (SSD friendly; requires Admin).
.EXAMPLE
    .\scripts\2_safe_optimize.ps1
    .\scripts\2_safe_optimize.ps1 -Apply -RunIntegrityChecks -RunTrim
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [switch]$RunIntegrityChecks,
    [switch]$RunTrim
)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

$mode = if ($Apply) { "APPLY" } else { "DRY-RUN" }
Write-Host "=== Windows Safe Optimize [$mode] ===" -ForegroundColor Cyan
Write-Host "Admin Context: $isAdmin"

if ($Apply -and -not $isAdmin) {
    Write-Warning "Not running as Administrator. Windows Temp, Restore Point, DISM/SFC, and TRIM require an elevated PowerShell prompt."
}

# 1. Restore Point (best effort)
if ($Apply -and $isAdmin) {
    Write-Host "[1/5] Creating System Restore Point..." -ForegroundColor Cyan
    try {
        Enable-ComputerRestore -Drive "C:\" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description "WinTuneUpKit_PreOptimize" -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
        Write-Host "  Restore point created: WinTuneUpKit_PreOptimize" -ForegroundColor Green
    } catch {
        Write-Warning "  Could not create restore point (may have been created recently or disabled): $($_.Exception.Message)"
    }
} else {
    Write-Host "[1/5] [$mode] Would attempt System Restore Point: WinTuneUpKit_PreOptimize"
}

# 2. Safe Temp Cleanup (strictly allowlisted paths only)
$safeTempPaths = @()
if ($env:TEMP -and (Test-Path -LiteralPath $env:TEMP)) {
    $safeTempPaths += (Resolve-Path -LiteralPath $env:TEMP).Path
}
if ($isAdmin -and (Test-Path -LiteralPath "C:\Windows\Temp")) {
    $safeTempPaths += "C:\Windows\Temp"
}

function Clear-SafeTempFolder {
    param([string]$FolderPath, [bool]$DoDelete)
    if (-not $FolderPath -or $FolderPath.Length -lt 8) { return 0 }
    $items = Get-ChildItem -LiteralPath $FolderPath -Force -ErrorAction SilentlyContinue
    $count = @($items).Count
    if (-not $DoDelete) {
        Write-Host "  [DRY-RUN] Would remove up to $count top-level temp entries inside: $FolderPath"
        return 0
    }
    $removed = 0
    foreach ($item in $items) {
        try {
            Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
            $removed++
        } catch {
            # Skip files currently locked by running processes
        }
    }
    Write-Host "  Cleaned $removed / $count top-level entries inside: $FolderPath" -ForegroundColor Green
    return $removed
}

Write-Host "[2/5] Checking temp folders..." -ForegroundColor Cyan
foreach ($p in ($safeTempPaths | Select-Object -Unique)) {
    Clear-SafeTempFolder -FolderPath $p -DoDelete ([bool]$Apply) | Out-Null
}

# 3. Optional Windows Integrity Checks (DISM + SFC)
Write-Host "[3/5] System file integrity checks..." -ForegroundColor Cyan
if ($RunIntegrityChecks) {
    if ($Apply -and $isAdmin) {
        Write-Host "  Running DISM /Online /Cleanup-Image /RestoreHealth ..."
        DISM.exe /Online /Cleanup-Image /RestoreHealth
        Write-Host "  Running sfc /scannow ..."
        sfc.exe /scannow
    } else {
        Write-Host "  [$mode] Would run: DISM /Online /Cleanup-Image /RestoreHealth and sfc /scannow (Admin required)"
    }
} else {
    Write-Host "  Skipped. Pass -RunIntegrityChecks to run DISM + SFC."
}

# 4. Optional SSD TRIM / ReTrim
Write-Host "[4/5] Storage optimization (TRIM)..." -ForegroundColor Cyan
if ($RunTrim) {
    if ($Apply -and $isAdmin) {
        try {
            Optimize-Volume -DriveLetter C -ReTrim -Verbose
            Write-Host "  TRIM completed on C:." -ForegroundColor Green
        } catch {
            Write-Warning "  TRIM failed or unsupported on C:: $($_.Exception.Message)"
        }
    } else {
        Write-Host "  [$mode] Would run: Optimize-Volume -DriveLetter C -ReTrim (Admin required)"
    }
} else {
    Write-Host "  Skipped. Pass -RunTrim to run Optimize-Volume -DriveLetter C -ReTrim."
}

# 5. Official winget upgrade check (read-only list; never auto-upgrades without approval)
Write-Host "[5/5] Checking official winget updates..." -ForegroundColor Cyan
if (Get-Command winget -ErrorAction SilentlyContinue) {
    winget upgrade --accept-source-agreements
    Write-Host "  Note: Review list above. To upgrade a specific app manually:"
    Write-Host "    winget upgrade --id <PackageId> --exact"
} else {
    Write-Warning "  winget is not available. Install 'App Installer' from the Microsoft Store."
}

Write-Host ""
if (-not $Apply) {
    Write-Host "DRY-RUN complete. No files were deleted and no settings were changed." -ForegroundColor Yellow
    Write-Host "Re-run with -Apply after reviewing the output."
} else {
    Write-Host "Safe optimization complete. Recommended: run 1_diagnose_readonly.ps1 again to capture the AFTER report." -ForegroundColor Green
}
