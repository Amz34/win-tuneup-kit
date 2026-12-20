# win-tuneup-kit

Safe, transparent, MIT-licensed Windows diagnostic, optimization, and official download/upgrade prep kit — built for **attended remote support** (`RustDesk` / Windows `Quick Assist`) with **zero persistent agents** and **zero shady registry tweaks**.

## Why This Exists

Most "PC optimizer" tools are bloated, closed-source, or break Windows features. This kit uses **built-in PowerShell**, **read-only audits first**, **DryRun by default**, and **official Microsoft downloads only**.

## Included Scripts

| Script | Mode | What It Does |
| :--- | :--- | :--- |
| [`scripts/1_diagnose_readonly.ps1`](scripts/1_diagnose_readonly.ps1) | Read-only | Exports Markdown + JSON health report (OS, RAM, disk health, free space, temp sizes, startup entries, top RAM apps, TPM/Secure Boot/BitLocker). |
| [`scripts/2_safe_optimize.ps1`](scripts/2_safe_optimize.ps1) | DryRun default (`-Apply` to execute) | Best-effort restore point, cleans `%TEMP%` & `C:\Windows\Temp`, optional `DISM`/`SFC` (`-RunIntegrityChecks`), optional SSD TRIM (`-RunTrim`), lists official `winget` updates. |
| [`scripts/3_windows_upgrade_prep.ps1`](scripts/3_windows_upgrade_prep.ps1) | Pre-flight (`-ExportDrivers` optional) | Checks C: free space (`>=25 GB`), TPM, Secure Boot, BitLocker warning, optional driver backup (`Export-WindowsDriver`), and prints **official Microsoft HTTPS download links only**. |

## Quick Start (Windows PowerShell)

```powershell
# 1. Generate the BEFORE diagnostic report (makes zero changes)
powershell -ExecutionPolicy Bypass -File .\scripts\1_diagnose_readonly.ps1

# 2. Preview safe optimization (DryRun by default)
powershell -ExecutionPolicy Bypass -File .\scripts\2_safe_optimize.ps1

# 3. Apply after owner approval (Admin PowerShell recommended)
powershell -ExecutionPolicy Bypass -File .\scripts\2_safe_optimize.ps1 -Apply -RunIntegrityChecks -RunTrim

# 4. Prepare for official Windows 10/11 upgrade or clean reinstall
powershell -ExecutionPolicy Bypass -File .\scripts\3_windows_upgrade_prep.ps1 -ExportDrivers
```

## Remote Support Security Model

- Uses **attended, one-time** sessions via **Windows Quick Assist** (built-in) or **[RustDesk](https://rustdesk.com/)**.
- **No persistent background agent** left on the client's PC.
- **No private VPN / mesh** required (never add external laptops to your personal network).
- **100% legitimate software**: official Microsoft ISOs, Windows Update, `winget`, and OEM drivers only. No activators, cracks, or pirated ISOs.

## Done-For-You Remote Service Tiers

Want a software engineer to run this live on your laptop with a Before/After report?

| Tier | Scope | Typical Time | Indicative Price |
| :--- | :--- | :--- | :--- |
| **Stage 1: Diagnostic Audit** | Read-only health report (`1_diagnose_readonly.ps1`) + plain-English recommendations | 5–10 min | Free |
| **Stage 2: Safe Tune-Up + Official Downloads** | Restore point, temp cleanup, startup review, DISM/SFC, SSD TRIM, `winget` + Windows Update + OEM driver check, Before/After report | 30–45 min | SAR 75–120 / \$20–35 |
| **Stage 3: Upgrade / Clean Reinstall Prep** | Stage 2 + official Windows 10/11 ISO / Media Creation Tool guidance, BitLocker check, driver backup/restore | 60–90 min | SAR 150–250 / \$40–65 |

*(See [`SERVICE_PLAYBOOK.md`](SERVICE_PLAYBOOK.md) for the full attended session SOP and Before/After report template.)*

## License

MIT — see [`LICENSE`](LICENSE).
