# Remote Windows Tune-Up Service Playbook

Operational SOP for running safe, attended remote Windows optimization sessions with **RustDesk** or **Windows Quick Assist**.

## 1. Pre-Session Checklist (2 min)

- Confirm owner consent and schedule a live 30–45 min window.
- Clarify scope: **official Microsoft downloads, updates, OEM drivers, and safe optimization only** (no pirated software or activators).
- Confirm client backs up critical personal files if doing Stage 3 (Windows reinstall/upgrade).
- Ask client to open **Windows Quick Assist** (built-in) or download **[RustDesk](https://rustdesk.com/)** and share the **one-time session ID/code** only when ready.

## 2. Live Session SOP

1. **Connect** via attended RustDesk / Quick Assist session. Never install a persistent unattended agent unless explicitly contracted for ongoing IT support.
2. **Capture BEFORE Report**: Run `scripts/1_diagnose_readonly.ps1` using `powershell -NoProfile -ExecutionPolicy Bypass -File` (process-scoped only) and save the JSON path for the Before/After zero-degradation check. Review findings together (free space, disk health, Defender status, battery, startup bloat, pending reboots).
3. **Preview Changes**: Run `scripts/2_safe_optimize.ps1` (DryRun) and confirm which optional steps (`-RunIntegrityChecks`, `-RunTrim`) to run. Keep charger plugged in for DISM/SFC.
4. **Apply Safe Tune-Up**: Run `scripts/2_safe_optimize.ps1 -Apply` (with owner watching). Age-safe cleanup skips active temp files `<24h` old. Permission/policy blocks log `SKIPPED` cleanly — never weaken Defender, SmartScreen, UAC, or corporate policies. Review `winget upgrade` output and update only approved apps.
5. **Windows Download / Upgrade Assist (Stage 3)**: Run `scripts/3_windows_upgrade_prep.ps1` (add `-ExportDrivers` if reinstalling and `>=3 GB` free). Verify BitLocker recovery key is saved before any OS/BIOS change. Use ONLY official Microsoft links printed by the script.
6. **Verify Zero Degradation (AFTER Report)**: Re-run `scripts/1_diagnose_readonly.ps1 -CompareWith <BEFORE.json>` to confirm disk free space, RAM, Defender Real-Time status, and power plan did not degrade.
7. **Clean Exit**: Disconnect session, delete any temporary kit folder if the client prefers, and remind them to close RustDesk / Quick Assist. Note rollback path (`Win+R` → `rstrui.exe` → `WinTuneUpKit_PreOptimize`).

## 3. Before / After Case Study Template

```markdown
## Case Study: [Device Type / Windows Version]
- **Issue:** [e.g., slow boot, low C: space, pending Windows download]
- **Disk Free Space:** [Before GB] -> [After GB] (+X GB recovered)
- **Startup Entries Reviewed:** [Before count] -> [After count]
- **System Integrity (DISM/SFC):** [Clean / Repaired]
- **Windows Update / Official Downloads:** [Completed items]
- **Client Feedback:** "[Short quote / rating]"
```

## 4. Monetization Expansion Paths

- **Local Word-of-Mouth / WhatsApp:** Run 2–3 free/beta tune-ups in exchange for real Before/After screenshots and testimonials.
- **SME Fleet Pack:** Offer 5–10 office laptops at a bundled fixed rate (e.g., SAR 350–600 per office visit/session block).
- **Inbound via GitHub:** Share `win-tuneup-kit` publicly; link the README service table for anyone who wants a live engineer to handle it.
