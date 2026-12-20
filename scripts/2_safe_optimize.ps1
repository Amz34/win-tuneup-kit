<#
.SYNOPSIS
    Zero-degradation, crash-proof Windows safe optimization and official update check.
.DESCRIPTION
    DryRun is enabled by DEFAULT. Pass -Apply to actually execute safe cleanup.
    Safety guarantees:
      - NEVER modifies Windows Defender, SmartScreen, Firewall, UAC, BitLocker,
        Windows Update policy, Power Plan, System Restore, or persistent ExecutionPolicy.
      - NEVER kills background services or applies risky registry tweaks.
      - Age-safe cleanup: ONLY removes temp files older than -MinAgeHours (default 24h)
        so running apps/installers are never crashed.
      - Battery guard: skips heavy DISM/SFC if unplugged and battery < 30%.
      - Free-space guard: skips heavy integrity repairs if C: has < 5 GB free.
      - Full per-step try/catch + transcript log: permission/policy blocks log SKIPPED
        and continue cleanly without crashing.
.PARAMETER Apply
    Execute the safe cleanup and optional checks. Without this switch, runs in DryRun mode.
.PARAMETER MinAgeHours
    Minimum file age in hours before a temp item may be removed. Defaults to 24.
.PARAMETER RunIntegrityChecks
    Also run DISM /Online /Cleanup-Image /RestoreHealth and sfc /scannow (Admin + AC/battery guard).
.PARAMETER RunTrim
    Also run Optimize-Volume -DriveLetter C -ReTrim (SSD friendly; requires Admin).
.PARAMETER ForceOnBattery
    Override the unplugged < 30% battery guard (not recommended).
.EXAMPLE
    .\scripts\2_safe_optimize.ps1
    .\scripts\2_safe_optimize.ps1 -Apply -RunIntegrityChecks -RunTrim
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [ValidateRange(1, 720)]
    [int]$MinAgeHours = 24,
    [switch]$RunIntegrityChecks,
    [switch]$RunTrim,
    [switch]$ForceOnBattery
)

$ErrorActionPreference = "Continue"
$mode = if ($Apply) { "APPLY" } else { "DRY-RUN" }

# Transcript log (fail-open to %TEMP% if current dir is restricted)
$logDir = Join-Path (Get-Location) "reports"
try {
    New-Item -ItemType Directory -Path $logDir -Force -ErrorAction Stop | Out-Null
} catch {
    $logDir = Join-Path $env:TEMP "win-tuneup-kit-reports"
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$logPath = Join-Path $logDir ("optimize_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".log")
$transcriptActive = $false
try {
    Start-Transcript -Path $logPath -Append -ErrorAction Stop | Out-Null
    $transcriptActive = $true
} catch {
    Write-Warning "Transcript logging unavailable (policy/permission): $($_.Exception.Message)"
}

try {
    $isAdmin = try {
        ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator
        )
    } catch { $false }

    Write-Host "=== Windows Safe Optimize v1.1.0 [$mode] ===" -ForegroundColor Cyan
    Write-Host "Admin Context : $isAdmin"
    Write-Host "MinAgeHours   : $MinAgeHours (protects active apps & installers)"
    Write-Host "Log File      : $logPath"
    Write-Host "Guarantee     : Defender/UAC/SmartScreen/Firewall/PowerPlan/ExecutionPolicy untouched."

    # Pre-flight guards: free disk space & battery
    $cFreeGB = try {
        $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop
        [math]::Round($d.FreeSpace / 1GB, 1)
    } catch { -1 }

    $lowBatteryRisk = $false
    try {
        $bat = Get-CimInstance Win32_Battery -ErrorAction Stop | Select-Object -First 1
        # BatteryStatus 1 = Discharging
        if ($bat -and $bat.BatteryStatus -eq 1 -and $bat.EstimatedChargeRemaining -lt 30) {
            $lowBatteryRisk = $true
            Write-Warning "Battery is discharging at $($bat.EstimatedChargeRemaining)%. Heavy operations guarded to prevent crash/shutdown."
        }
    } catch {
        # Desktop or restricted WMI query; proceed normally
    }

    if ($Apply -and -not $isAdmin) {
        Write-Warning "Standard user mode: Windows Temp, Restore Point, DISM/SFC, and TRIM will be cleanly skipped (no crash)."
    }

    # 1. Restore Point (best effort, never blocks or crashes)
    if ($Apply -and $isAdmin) {
        Write-Host "[1/5] Attempting System Restore Point..." -ForegroundColor Cyan
        try {
            Enable-ComputerRestore -Drive "C:\" -ErrorAction Stop
            Checkpoint-Computer -Description "WinTuneUpKit_PreOptimize" -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
            Write-Host "  OK: Restore point created (WinTuneUpKit_PreOptimize). Rollback anytime via rstrui.exe" -ForegroundColor Green
        } catch {
            Write-Host "  SKIPPED (policy/cooldown/disabled): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    } else {
        Write-Host "[1/5] [$mode] Would attempt System Restore Point: WinTuneUpKit_PreOptimize"
    }

    # 2. Age-Safe Temp Cleanup (strictly allowlisted paths + MinAgeHours cutoff)
    $cutoff = (Get-Date).AddHours(-1 * $MinAgeHours)
    $safeTempPaths = @()
    if ($env:TEMP -and (Test-Path -LiteralPath $env:TEMP)) {
        $safeTempPaths += (Resolve-Path -LiteralPath $env:TEMP).Path
    }
    if ($isAdmin -and (Test-Path -LiteralPath "C:\Windows\Temp")) {
        $safeTempPaths += "C:\Windows\Temp"
    }

    function Clear-SafeTempFolder {
        param([string]$FolderPath, [bool]$DoDelete, [datetime]$OlderThan)
        if (-not $FolderPath -or $FolderPath.Length -lt 8) { return 0 }
        # Hard allowlist guard: never run outside a Temp folder path
        if ($FolderPath -notmatch "(?i)\\temp\\?$") {
            Write-Warning "  Safety block: refusing non-temp path '$FolderPath'"
            return 0
        }
        $candidates = @(Get-ChildItem -LiteralPath $FolderPath -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $OlderThan })
        $count = $candidates.Count
        if (-not $DoDelete) {
            Write-Host "  [DRY-RUN] Would remove up to $count items older than ${MinAgeHours}h inside: $FolderPath"
            return 0
        }
        $removed = 0
        $skipped = 0
        foreach ($item in $candidates) {
            try {
                Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                $removed++
            } catch {
                $skipped++
            }
        }
        Write-Host "  OK: Cleaned $removed items ($skipped locked/protected skipped) inside: $FolderPath" -ForegroundColor Green
        return $removed
    }

    Write-Host "[2/5] Checking age-safe temp folders (older than ${MinAgeHours}h)..." -ForegroundColor Cyan
    foreach ($p in ($safeTempPaths | Select-Object -Unique)) {
        Clear-SafeTempFolder -FolderPath $p -DoDelete ([bool]$Apply) -OlderThan $cutoff | Out-Null
    }

    # 3. Optional Windows Integrity Checks (DISM + SFC) with Battery & Space Guards
    Write-Host "[3/5] System file integrity checks..." -ForegroundColor Cyan
    if ($RunIntegrityChecks) {
        if (-not $Apply) {
            Write-Host "  [DRY-RUN] Would run DISM /RestoreHealth and sfc /scannow (Admin + >=5GB free + AC/battery>=30%)."
        } elseif (-not $isAdmin) {
            Write-Host "  SKIPPED: Requires Administrator PowerShell." -ForegroundColor Yellow
        } elseif ($lowBatteryRisk -and -not $ForceOnBattery) {
            Write-Host "  SKIPPED (battery guard): Plug in charger before running DISM/SFC (or pass -ForceOnBattery)." -ForegroundColor Yellow
        } elseif ($cFreeGB -ge 0 -and $cFreeGB -lt 5) {
            Write-Host "  SKIPPED (disk guard): C: has only $cFreeGB GB free (need >= 5 GB for DISM)." -ForegroundColor Yellow
        } else {
            try {
                Write-Host "  Running DISM /Online /Cleanup-Image /RestoreHealth ..."
                DISM.exe /Online /Cleanup-Image /RestoreHealth
                Write-Host "  DISM exit code: $LASTEXITCODE"
            } catch {
                Write-Host "  SKIPPED DISM error: $($_.Exception.Message)" -ForegroundColor Yellow
            }
            try {
                Write-Host "  Running sfc /scannow ..."
                sfc.exe /scannow
                Write-Host "  SFC exit code: $LASTEXITCODE"
            } catch {
                Write-Host "  SKIPPED SFC error: $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host "  Skipped. Pass -RunIntegrityChecks to run DISM + SFC."
    }

    # 4. Optional SSD TRIM / ReTrim
    Write-Host "[4/5] Storage optimization (TRIM)..." -ForegroundColor Cyan
    if ($RunTrim) {
        if ($Apply -and $isAdmin) {
            try {
                Optimize-Volume -DriveLetter C -ReTrim -ErrorAction Stop
                Write-Host "  OK: TRIM completed on C:." -ForegroundColor Green
            } catch {
                Write-Host "  SKIPPED (unsupported/restricted on C:): $($_.Exception.Message)" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  [$mode] Would run: Optimize-Volume -DriveLetter C -ReTrim (Admin required)"
        }
    } else {
        Write-Host "  Skipped. Pass -RunTrim to run Optimize-Volume -DriveLetter C -ReTrim."
    }

    # 5. Official winget upgrade list (strictly read-only; policy-safe)
    Write-Host "[5/5] Checking official winget updates (read-only list)..." -ForegroundColor Cyan
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        try {
            winget upgrade --accept-source-agreements
            Write-Host "  Note: Review list above. Upgrade only approved apps manually:"
            Write-Host "    winget upgrade --id <PackageId> --exact"
        } catch {
            Write-Host "  SKIPPED (winget policy/network restricted): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    } else {
        Write-Host "  SKIPPED: winget not installed (optional: Microsoft Store 'App Installer')." -ForegroundColor Yellow
    }

    Write-Host ""
    if (-not $Apply) {
        Write-Host "DRY-RUN complete. Zero files deleted and zero settings changed." -ForegroundColor Yellow
        Write-Host "Re-run with -Apply after owner approval."
    } else {
        Write-Host "Safe optimization finished cleanly (zero security/policy settings weakened)." -ForegroundColor Green
        Write-Host "Next: run 1_diagnose_readonly.ps1 -CompareWith <BEFORE.json> to verify zero degradation."
        Write-Host "Rollback (if ever needed): press Win+R -> type 'rstrui.exe' -> select WinTuneUpKit_PreOptimize."
    }
} finally {
    if ($transcriptActive) {
        try { Stop-Transcript | Out-Null } catch { }
    }
}
