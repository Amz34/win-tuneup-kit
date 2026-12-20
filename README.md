# win-tuneup-kit (v1.1.0)

Safe, crash-proof, transparent, MIT-licensed Windows diagnostic, optimization, and official download/upgrade prep kit — built for **attended remote support** (`RustDesk` / Windows `Quick Assist`) with **zero persistent agents** and **zero degradation**.

## Zero-Degradation & Official Permissions Guarantee

- **Never degrades speed or capabilities:** No service-killing scripts, no registry hacks, no power-plan downgrades, and no forced app removals.
- **Never weakens official Windows security:** Leaves **Windows Defender, SmartScreen, Firewall, UAC, BitLocker, Windows Update, System Restore, and persistent `ExecutionPolicy`** completely untouched.
- **Crash-proof & restriction-safe:** Every probe and action is isolated in `try/catch`; non-admin or corporate-policy blocks log `SKIPPED` cleanly and continue without crashing.
- **Active-app protection:** Only removes temp files **older than 24 hours** (`-MinAgeHours 24`) inside allowlisted `\Temp` directories.
- **Battery & free-space guards:** Skips heavy `DISM`/`SFC` when unplugged below 30% battery or when `C:` has `< 5 GB` free; checks `>= 3 GB` free before driver exports.
- **Verifiable Before/After check:** Run `1_diagnose_readonly.ps1 -CompareWith <BEFORE.json>` to confirm free disk space, RAM, Defender state, and power plan did not degrade.
- **Least-privilege execution:** Always pass `-NoProfile -Scope Process -ExecutionPolicy Bypass` (temporary for that single command only — **never** run `Set-ExecutionPolicy Unrestricted` permanently).

## Included Scripts

| Script | Mode | What It Does |
| :--- | :--- | :--- |
| [`scripts/1_diagnose_readonly.ps1`](scripts/1_diagnose_readonly.ps1) | Read-only | Crash-proof Markdown + JSON baseline (OS, RAM, disk health, temp sizes, startup entries, Defender/policy/battery/TPM/Secure Boot/BitLocker) + optional `-CompareWith` zero-degradation diff. |
| [`scripts/2_safe_optimize.ps1`](scripts/2_safe_optimize.ps1) | DryRun default (`-Apply` to execute) | Best-effort restore point, age-safe (`>=24h`) `\Temp` cleanup only, battery/disk-guarded `DISM`/`SFC` (`-RunIntegrityChecks`), optional SSD TRIM (`-RunTrim`), read-only `winget` update list, transcript log. |
| [`scripts/3_windows_upgrade_prep.ps1`](scripts/3_windows_upgrade_prep.ps1) | Pre-flight (`-ExportDrivers` optional) | Checks `C:` free space (`>=25 GB`), battery/AC, Defender, TPM, Secure Boot, BitLocker warning, free-space-guarded driver backup (`Export-WindowsDriver`), and prints **official Microsoft HTTPS links only**. |

## Quick Start (Windows PowerShell — Least Privilege)

```powershell
# 1. Capture BEFORE baseline (read-only, zero changes)
powershell -NoProfile -Scope Process -ExecutionPolicy Bypass -File .\scripts\1_diagnose_readonly.ps1

# 2. Preview safe optimization (DryRun by default)
powershell -NoProfile -Scope Process -ExecutionPolicy Bypass -File .\scripts\2_safe_optimize.ps1

# 3. Apply after owner approval (Admin PowerShell recommended for DISM/SFC/TRIM/Restore Point)
powershell -NoProfile -Scope Process -ExecutionPolicy Bypass -File .\scripts\2_safe_optimize.ps1 -Apply -RunIntegrityChecks -RunTrim

# 4. Verify ZERO degradation with AFTER comparison
powershell -NoProfile -Scope Process -ExecutionPolicy Bypass -File .\scripts\1_diagnose_readonly.ps1 -CompareWith .\reports\diagnostic_YYYYMMDD_HHMMSS.json

# 5. Prepare for official Windows 10/11 upgrade or clean reinstall
powershell -NoProfile -Scope Process -ExecutionPolicy Bypass -File .\scripts\3_windows_upgrade_prep.ps1 -ExportDrivers
```

*(Note: If a corporate laptop blocks unsigned local scripts via Group Policy, stop and inspect the policy with IT — do not bypass official organizational controls. Windows Defender / SmartScreen remain fully active.)*

## Safe Rollback

When run as Admin with System Restore enabled, `2_safe_optimize.ps1 -Apply` attempts to create restore point **`WinTuneUpKit_PreOptimize`**:
1. Press **Win + R**, type `rstrui.exe`, press **Enter**.
2. Select **`WinTuneUpKit_PreOptimize`** and follow the wizard.

## Done-For-You Remote Service Tiers

| Tier | Scope | Typical Time | Indicative Price |
| :--- | :--- | :--- | :--- |
| **Stage 1: Diagnostic Audit** | Read-only baseline report (`1_diagnose_readonly.ps1`) + plain-English recommendations | 5–10 min | Free |
| **Stage 2: Safe Tune-Up + Official Downloads** | Restore point, age-safe cleanup, startup review, DISM/SFC, SSD TRIM, `winget` + Windows Update check, verified Before/After diff | 30–45 min | SAR 75–120 / \$20–35 |
| **Stage 3: Upgrade / Clean Reinstall Prep** | Stage 2 + official Windows 10/11 ISO / Media Creation Tool guidance, BitLocker check, driver backup/restore | 60–90 min | SAR 150–250 / \$40–65 |

*(See [`SERVICE_PLAYBOOK.md`](SERVICE_PLAYBOOK.md) for the attended session SOP and Before/After report template.)*

## License

MIT — see [`LICENSE`](LICENSE).
