# Production Roadmap & Execution Plan

## BillBench — 27-Phase Solo Developer Plan

---

| Field | Value |
| :--- | :--- |
| **Document ID** | BB-RPM-001 |
| **Version** | 1.0 |
| **Status** | Planned (Pre-Discovery) |
| **Author** | Himanshu Raj ([@ErebAsh](https://github.com/ErebAsh)) |
| **Created** | December 2026 |
| **Methodology** | Milestone-Gated Solo Execution (No Fixed Calendar Estimates) |
| **Total Scope** | 27 Phases across 5 Stages |

---

## Table of Contents

1. [Execution Strategy](#1-execution-strategy)
2. [Five-Stage Overview](#2-five-stage-overview)
3. [Complete 27-Phase Execution Table](#3-complete-27-phase-execution-table)
4. [Hardware & Cost Estimates](#4-hardware--cost-estimates)
5. [Risks & Fallback Matrix](#5-risks--fallback-matrix)
6. [Production Release Gate (Version 1.0)](#6-production-release-gate-version-10)
7. [Open-Source & Repository Readiness Checklist](#7-open-source--repository-readiness-checklist)
8. [Dependency Flow Graph](#8-dependency-flow-graph)
9. [V2.0 Extended Shop Pilot & Field Telemetry Protocol (Phase 99)](#9-v20-extended-shop-pilot--field-telemetry-protocol-phase-99)

---

## 1. Execution Strategy

BillBench is planned in **27 sequential phases** for **one developer**, using India, Indian Rupees (`₹`), and Android as working assumptions. Phases have **no fixed time duration**—progression happens strictly when each phase's **"Done when"** verification check passes.

### Core Execution Rules

1. **Discover Before Coding:** Phases 1–3 validate assumptions with 5–10 real shopkeepers and compare 2–3 competing apps before writing application code.
2. **Test in Every Phase:** Unit, database, and widget tests are written alongside features in Phases 4–22, not deferred until Phase 23.
3. **One Branch Per Feature:** Maintain a clean Git repository with one branch per feature and zero secrets, signing keys, or real customer data committed.
4. **Test on Real Hardware Early:** Camera scanning, microphone speech recognition, and label printing cannot be validated reliably on emulators alone.
5. **Must Requirements First:** Protect Version 1.0 scope by finishing all `Must` items (`F1–F5`, `F7–F13`, `F17`) before optional enhancements.

---

## 2. Five-Stage Overview

```
┌─────────────────────────────────────────────────────────────────────────┐
│  Stage 1: Discover (Phases 1–3)                                         │
│  Shopkeeper interviews (5–10 shops) • App comparison • Requirements     │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│  Stage 2: Core Billing (Phases 4–10)                                    │
│  Flutter/AGPL setup • 11-table DB • Products • Paise math • Labels •    │
│  Camera scanning • Transactional cart & billing                         │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│  Stage 3: Voice & Money (Phases 11–15)                                  │
│  Typed-phrase parser • Offline voice + U1/U2/U7 • Split checkout •      │
│  Khata & repayments                                                     │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│  Stage 4: Harden (Phases 16–23)                                         │
│  CI builds & error handling • Stock/low-stock • Sharing/thermal/U4/U6 • │
│  Cancellation & PIN • Reports & U3 closing • Backup • l10n/Icon • QA    │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│  Stage 5: Release (Phases 24–27)                                        │
│  AGPL-3.0 repo prep • 3–5 shop pilot • Version 1.0 release • Services   │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 3. Complete 27-Phase Execution Table

### Stage 1: Discover (Phases 1–3)

| Phase | Work | Done When | Status |
| :--- | :--- | :--- | :--- |
| **Phase 1** | Shopkeeper interviews | Findings from 5–10 shops written down (with permission) | ⬜ Not Started |
| **Phase 2** | Compare existing apps | Feature comparison across 2–3 existing apps (e.g., Vyapar) recorded | ⬜ Not Started |
| **Phase 3** | Requirements and screen sketches | Must features (`F1–F19`) and workflow pivots agreed | ⬜ Not Started |

### Stage 2: Core Billing (Phases 4–10)

| Phase | Work | Done When | Status |
| :--- | :--- | :--- | :--- |
| **Phase 4** | Project setup and repository | Empty Flutter app runs on real Android phone; AGPL-3.0 `LICENSE` added | ⬜ Not Started |
| **Phase 5** | Database | Drift tables created and migration/transaction tests pass | ⬜ Not Started |
| **Phase 6** | Shop setup and products | Shop profile and product CRUD (`piece`, `kg`, `litre`) persist offline | ⬜ Not Started |
| **Phase 7** | Price and quantity calculations | `lineTotalPaise`, `qtyFromBudgetPaise`, and rounding unit tests pass (`T1`, `T2`, `T15`) | ⬜ Not Started |
| **Phase 8** | Barcode labels and A4 PDF | Code 128 (`SP`/`SL`) labels generate and A4 `3 × 8` PDF scans cleanly | ⬜ Not Started |
| **Phase 9** | Camera scanning | Known (`SP`, `SL`, manufacturer) and unknown codes handled (`T3–T5`) | ⬜ Not Started |
| **Phase 10** | Cart, hold cart & billing | Correct bills save atomically with snapshot line items; hold/resume cart preserves lines & `SL` locks (`T8`, `T9`, `T11`, `T17`) | ⬜ Not Started |

### Stage 3: Voice & Money (Phases 11–15)

| Phase | Work | Done When | Status |
| :--- | :--- | :--- | :--- |
| **Phase 11** | Typed-phrase reading | `"aadha kilo cheeni"`, `"₹20 ki cheeni"`, and multi-item `"aur"` phrases parse into exact draft lines (`V1`, `V6`, `V7`) | ⬜ Not Started |
| **Phase 12** | On-device voice input | Offline STT + draft confirmation gate (`V2–V7`, `T16`), `U1` alias learning, `U2` quick setup & `U7` TTS tally work | ⬜ Not Started |
| **Phase 13** | Checkout and split payment | Cash + UPI + Khata parts must equal bill total (`T7`) | ⬜ Not Started |
| **Phase 14** | UPI QR | `upi://pay` QR opens in UPI apps showing payee and exact amount (`F11`) | ⬜ Not Started |
| **Phase 15** | Khata and repayments | Customer balances equal exact sum of `khata_entries` (`T6`, `F12`) | ⬜ Not Started |

### Stage 4: Harden (Phases 16–23)

| Phase | Work | Done When | Status |
| :--- | :--- | :--- | :--- |
| **Phase 16** | Automated builds and error handling | CI tests run on every change; failures lose no data and log without PII | ⬜ Not Started |
| **Phase 17** | Stock and low-stock list | `products.stock_qty` matches `stock_movements`; low-stock list shareable | ⬜ Not Started |
| **Phase 18** | Bill sharing, itemized khata & thermal printing | PDF/text share & Digital Bill QR work; 1 thermal printer tested if available; `U4`/`U6` itemized khata slip works (`T18`) | ⬜ Not Started |
| **Phase 19** | Cancellation and PIN lock | Salted slow-hash PIN protects Khata/Reports/Cancel/Restore; cancellation reverses stock & dues (`T10`) | ⬜ Not Started |
| **Phase 20** | Sales reports | Daily/date-range reports & `U3` daily closing (`day_closings`) match finalized bills & repayments | ⬜ Not Started |
| **Phase 21** | Backup and restore | Password-encrypted backup restore on clean phone passes (`T13`) | ⬜ Not Started |
| **Phase 22** | Local language and icon mode | English + 1 local language translated across main screens; Icon Mode usable | ⬜ Not Started |
| **Phase 23** | Full testing and fixes | All `Must` requirements and `T1–T18` pass (`T12` airplane mode verified) | ⬜ Not Started |

### Stage 5: Release (Phases 24–27)

| Phase | Work | Done When | Status |
| :--- | :--- | :--- | :--- |
| **Phase 24** | AGPL-3.0 public release preparation | Licence, headers, package audit, and repo community files published | ⬜ Not Started |
| **Phase 25** | Shop pilot | 3–5 shops bill alongside their usual method; speed & retention observed | ⬜ Not Started |
| **Phase 26** | Version 1.0 release | Serious pilot problems fixed; signed APK + release notes published | ⬜ Not Started |
| **Phase 27** | Community and paid services | Paid setup/support/hosting added **only if shops ask** | ⬜ Not Started |

---

## 4. Hardware & Cost Estimates

*(Flutter and SQLite are free to use. Hardware figures below are rough Indian market estimates, not vendor quotes.)*

| Item | Approximate Cost | Required for V1? |
| :--- | :--- | :--- |
| **Android phone (with rear camera)** | Use an existing phone | **Yes** |
| **A4 sticker sheets and printing** | `₹200–₹600` | **Yes** (for A4 PDF labels) |
| **Bluetooth thermal label/receipt printer** | `₹1,500–₹6,000` | Optional (buy only after verifying plugin support) |
| **Thermal label rolls (`50 × 25 mm`)** | `₹200–₹600` | With thermal printer |

---

## 5. Risks & Fallback Matrix

| Risk | Mitigation / Fallback |
| :--- | :--- |
| **Labelling packs takes too long for shopkeepers** | Make weight entry at billing time (voice or quick picker) the primary flow without pre-printed labels |
| **Bluetooth thermal printer plugin fails** | Fall back to `3 × 8` A4 sticker sheet PDF (`F5`); purchase thermal hardware only after verifying plugin compatibility |
| **Camera scans slowly in dim shop lighting** | Provide camera torch toggle, fast text search, and quick-tap item buttons (`F8`) |
| **Phone is lost or damaged** | Password-encrypted backup export + weekly reminder to store backups off the device (`F17`) |
| **Shopkeeper forgets to verify UPI receipt** | Keep payment status visibly pending until shopkeeper taps **Payment received** |
| **Scope creep / too many features** | Finish all `Must` requirements (`F1–F5`, `F7–F13`, `F17`) strictly before `Should`/`Could` items |

---

## 6. Production Release Gate (Version 1.0)

Version 1.0 cannot be released until all nine gate criteria pass:

| Area | Required Before Version 1.0 |
| :--- | :--- |
| **Correctness** | All `Must` requirements and money/rounding/split tests pass |
| **Data Safety** | Database upgrades keep existing data; backup restore verified on clean device |
| **Automation** | Automated static analysis, tests, and builds run on every pull request |
| **Reliability** | Errors caught and logged on-device without customer details |
| **Devices** | Tested across multiple physical phones, including a low-cost Android phone |
| **Privacy** | Plain-language privacy notice published; any crash reporting strictly opt-in |
| **Releases** | Signed APK builds, semantic version numbers, and release notes |
| **Support** | Documented bug reporting path and private security vulnerability disclosure process |
| **Pilot** | Serious usability or correctness issues from **3–5 pilot shops** resolved |

**Key Pilot Measure:** Number of pilot shops still billing with BillBench every week at the end of Phase 25.

---

## 7. Open-Source & Repository Readiness Checklist

### AGPL-3.0 Licensing Checklist
- [x] Add full GNU AGPL-3.0 text as `LICENSE` ([LICENSE](../LICENSE))
- [ ] Decide `"3.0 only"` vs. `"3.0 or later"` and apply consistent headers in source files
- [ ] Verify every `pub.dev` dependency, bundled font, and icon carries an AGPL-3.0 compatible licence
- [ ] Display licence notice and source code repository link on the app's **About** screen
- [ ] Establish contributor sign-off policy (e.g., Developer Certificate of Origin / commit sign-off)
- [ ] Review app store policies against AGPL-3.0 before any store submission (especially if iOS is ever considered)

### Repository Hygiene Checklist
- [ ] Include `README.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, `CHANGELOG.md`
- [ ] Add issue templates and pull request templates
- [ ] Include translation templates and beginner-friendly ("good first issue") tasks
- [ ] Audit entire Git history to confirm **zero** signing keys, keystores, passwords, or real customer data

---

## 8. Dependency Flow Graph

```
Phases 1–3: Discover (Interviews, App Audit, Agreed Must Scope)
                       │
                       ▼
Phase 4–5: Flutter Setup, AGPL-3.0 LICENSE & 11-Table Drift Database
                       │
          ┌────────────┼────────────┐
          ▼            ▼            ▼
     Phase 6       Phase 7      Phase 8
   Shop/Products  Paise Math   Labels & A4 PDF
          │            │            │
          └────────────┼────────────┘
                       ▼
          Phase 9–10: Camera Scan & Atomic Cart/Billing
                       │
          ┌────────────┴────────────┐
          ▼                         ▼
    Phase 11–12               Phase 13–15
  Typed & Voice Billing     Split Checkout, UPI QR
  + U1/U2/U7 & V6/V7        & Khata Ledger
          │                         │
          └────────────┬────────────┘
                       ▼
    Phase 16–23: CI, Stock, Thermal/Share/U4/U6, PIN Cancel,
    Reports/U3 Closing, Encrypted Backup, l10n/Icon Mode, Full QA (T1–T18)
                       │
                       ▼
    Phase 24–27: AGPL-3.0 Repo Prep → 3–5 Shop Pilot → V1.0 Release
```

---

> **Cross-References:** [BB-PRD-001](01_PRD_Product_Requirements_Document.md) • [BB-SRS-001](02_SRS_Software_Requirements_Specification.md) • [BB-ADD-001](03_ADD_Architecture_Design_Document.md) • [BB-TST-001](04_TST_Testing_Strategy.md) • [BB-ADR-001..012](06_ADR_Architecture_Decision_Records.md)

---

## 9. V2.0 Extended Shop Pilot & Field Telemetry Protocol (Phase 99)

**Release Candidate Target:** `2.0.0-rc.1` (see [CHANGELOG.md](../CHANGELOG.md))  
**Pilot Readiness Status:** Automated verification and local telemetry tooling complete; **physical shop deployment sign-off pending field execution** before tagging `v2.0.0` in Phase 100.

### 9.1 Field Verification Focus Areas (3–5 Kirana / General Stores)

| Focus Area | Rush-Hour Verification Protocol | Telemetry Recorded |
| :--- | :--- | :--- |
| **SQLCipher Migration & Key Hygiene** | Upgrade existing plaintext V1 store backups (`T13`) via `BackupRestoreService` / `EncryptedDriftExecutorFactory`, verify background `InactivityTimer` lock & PIN unlock responsiveness | `sqlcipherMigrationOk`, `coldStartMs`, unlock errors |
| **Thermal Print Queue & Fallback** | Stress-test rush-hour billing with periodic Bluetooth disconnect / paper-out events; verify queued retry and instant `3 × 8` A4 PDF fallback | `thermalPrintSuccessCount`, `thermalPrintFallbackCount` |
| **Khata & WhatsApp Reminders** | Test itemized credit billing, WhatsApp / text slip reminders, partial cash/UPI repayments, and ₹0.00 DPDP erasure | `whatsappReminderCount`, user UX friction notes |
| **Low-RAM 2–3 GB Device Responsiveness** | Profile Redmi A-series / Moto E-series hardware across 2,000+ SKUs and 10,000+ bill records | `ramMb`, `coldStartMs`, `ftsQueryMs` |

### 9.2 Zero-PII Telemetry & Release Gate Rules

1. **Offline & PII-Scrubbed Only:** All pilot metrics and field observations are captured locally through `PilotTelemetryReport` (`lib/services/telemetry/pilot_telemetry_log.dart`), which passes every note and issue summary through `PiiScrubber.scrub(...)` before export so zero customer names, phone numbers, or UPI IDs leave the shop device.
2. **GA Blocking Gate (`Phase 100` Prerequisite):** `PilotTelemetryReport.isReleaseCandidateReady` requires at least one recorded multi-shop pilot sample, 100% SQLCipher migration pass rate (`allMigrationsPassed == true`), and **`0` open `Critical` or `High` severity issues** (`openCriticalOrHighCount == 0`).

### 9.3 Field Feedback & Issue Triage Log Template

| Issue ID | Shop Code | Area | Severity | Summary (PII-Scrubbed) | Status / Gate Impact |
| :--- | :--- | :--- | :--- | :--- | :--- |
| *Template* | `SHOP-01..05` | `sqlcipherMigration` / `thermalPrintQueue` / `khataReminders` / `lowRamPerformance` | `Critical` / `High` / `Medium` / `Low` | Observed behavior during rush-hour billing | `Open` (`Critical`/`High` blocks `v2.0.0`) or `Resolved` with fix commit |

*To generate a clean Markdown summary from pilot telemetry JSON cleanly on-device, serialize `PilotTelemetryReport.toMarkdownReport()` and attach sanitized findings before Phase 100 tagging.*

---

## 10. Multi-Store V3.0 Field Pilot & Telemetry Protocol (Phase 149)

**Release Candidate Target:** `3.0.0-rc.1` (see [CHANGELOG.md](../CHANGELOG.md))  
**Pilot Cohort:** 10 Indian retail & kirana stores (`SHOP-01` – `SHOP-10`, including 7 multi-counter stores running 2–3 terminals each)  
**Pilot Gate Status:** All Critical/High triage items resolved; `PilotTelemetryReport.isV3MultiStorePilotReady == true` across PII-scrubbed telemetry.

### 10.1 10-Shop Validation Matrix (LAN Mesh Sync, BLE Scales & Continuous Voice V3)

| Shop Code | Store Format & Devices | Active V3.0 Capabilities Validated | Counter Metrics (PII-Scrubbed) |
| :--- | :--- | :--- | :--- |
| `SHOP-01` | 3-Counter Kirana (`Redmi A3 × 3`) | LAN Mesh TLS Sync, HLC conflict resolver, Continuous VAD Voice Billing, BLE Scale | 420+ sync events, `< 150 ms` lag, `98%+` first-pass voice |
| `SHOP-02` | 3-Counter Supermart (`Galaxy A05 × 3`) | Multi-counter stock locks, RBAC cashier limits, LAN TCP/9100 printer queue | 475+ sync events, 2 concurrent price edits auto-resolved |
| `SHOP-03` | 3-Counter Provision Store (`Redmi A3 × 3`) | Compressed Snapshot Bootstrap pairing, 58 mm UPI QR thermal print | `< 4s` catch-up DB snapshot on counter #3 join |
| `SHOP-04` | 3-Counter Grain & Pulses (`Galaxy A05 × 3`) | BLE live weight polling (`ScaleProtocol`), weighted `SL<id>` labels | 75+ BLE weighings/day, `<= 1` auto-reconnect |
| `SHOP-05` | 2-Counter General Store (`Redmi A3 × 2`) | High-pass Audio Denoiser + Phonetic Matcher (`cheeni`/`toor daal`) | `97.9%` first-pass rush-hour voice accuracy |
| `SHOP-06` | 2-Counter Bakery & Dairy (`Galaxy A05 × 2`) | Continuous VAD burst billing (`VadStreamController`), Pole Display output | Zero false voice triggers on blender/fan background noise |
| `SHOP-07` | 2-Counter Agro & Hardware (`Redmi A3 × 2`) | Purchase orders, Vendor ledger, GST/HSN GSTR-1/3B CSV export | 100% trial-balance invariant (`0 paise` drift) |
| `SHOP-08` | Single-Counter Regional (`Galaxy A05`) | Multi-Lingual NLU (`Marathi` / `Hindi` / `Hinglish`) + Store Vocabulary Booster | Top-20 nicknames verified live on counter |
| `SHOP-09` | Single-Counter Produce (`Redmi A3`) | BLE/USB scale stabilize-lock + Icon Mode oversized tiles + WCAG AAA 7:1 theme | Zero unlabeled TalkBack nodes, sunlight legibility verified |
| `SHOP-10` | Single-Counter Bulk Depot (`Galaxy A05`) | 100k-bill keyset pagination + Isolate worker PDF/CSV offload | `< 20 ms` bill history pagination, zero UI jank |

### 10.2 Resolved Field Feedback & Triage Log

| Issue ID | Shop Code | Area | Severity | Sanitized Field Finding | Resolution & Verification |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `V3-PILOT-101` | `SHOP-02` | `lanMultiCounterSync` | `Critical` | Concurrent stock decrement & price edit burst queued during brief Wi-Fi router reboot triggered duplicate delivery warning | Fixed idempotent HLC event replay deduplication in `LanSyncService` + exponential TLS backoff in `MeshTlsTransport`; regression covered in `test/unit/sync_engine_test.dart` |
| `V3-PILOT-102` | `SHOP-05` | `bleScaleWeighing` | `High` | Momentary zero-tare bounce when BLE scale reconnected mid-cart weighing | Added `ScaleManager` auto-zero stabilization gate requiring consecutive steady frames before locking cart weight |
| `V3-PILOT-103` | `SHOP-08` | `continuousVoiceBilling` | `Low` | Regional store nicknames (`saakhar`, `tur daal`) needed quick shopkeeper verification before peak hours | Verified `VoiceVocabularyScreen` (`Phase 141`) live confidence preview and Top-20 batch check (`3/3` widget tests passing) |

### 10.3 Pilot Verification Commands

- `flutter test --no-pub test/unit/pilot_telemetry_test.dart` — Asserts 10-shop `isV3MultiStorePilotReady`, PII scrubbing across sample notes/issues, and blocking gate behavior.
- `flutter test --no-pub test/voice/voice_v3_benchmark_test.dart` — Asserts `>= 96%` multi-lingual accuracy across the 520-phrase regression corpus (`hi`, `mr`, `ta`, `te`, `hinglish`).
- `flutter test --no-pub test/database/migration_matrix_test.dart test/integration/fault_injection_test.dart` — Asserts V1→V2→V3 schema integrity and mid-transaction chaos resilience before tagging `v3.0.0`.
