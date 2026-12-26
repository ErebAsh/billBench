# Changelog

All notable changes to **BillBench** are documented in this file.

## [2.0.0-rc.1] — 2026-12-27 (Extended V2.0 Pilot Candidate — Phase 99)

### Added & Hardened
- **Encryption, Key Hygiene & Session Privacy:** Added Argon2id + HKDF key derivation (`KdfService`), `EncryptedDriftExecutorFactory` SQLCipher / `sqlite3mc` PRAGMA setup, `KeyScope`, `SecureBytes` wiping (`CryptoWipeService`), `LockoutStore` exponential cooldown, `InactivityTimer`, `ScreenPrivacyChannel` (`FLAG_SECURE`), and `LifecyclePrivacyGuard`.
- **Encrypted Backup v2 & Upgrade Stress Assurance:** Added `BackupCryptoV2`, `BackupEnvelope`, `BackupRestoreService`, weekly `BackupScheduler` + `BackupReminderBanner`, and 2,000-product / 10,000-bill stress tests (`test/integration/upgrade_stress_test.dart`).
- **Purchase & Supplier Foundation:** Added `PurchaseRepository` atomic stock-in workflows alongside purchase & expiry database tracking.
- **Release & Security CI Gates (Phases 97–98):** Added `.github/workflows/release_check.yml`, `tool/apk_size_audit.dart` enforcing per-ABI split-APK size budgets (`<= 25 MiB` `armeabi-v7a`, `<= 28 MiB` `arm64-v8a`, `<= 30 MiB` `x86_64`), low-RAM cold-start profiler (`test/integration/cold_start_profile_test.dart`), and `.github/workflows/security_gate.yml` (`tool/license_audit.dart`).
- **V2.0 Pilot Field Telemetry Tracker (Phase 99):** Added offline PII-scrubbed `PilotTelemetryReport` (`lib/services/telemetry/pilot_telemetry_log.dart`) using `PiiScrubber` and updated pilot tracking & release-gate criteria in `docs/05_RPM_Project_Roadmap_Sprint_Plan.md §9` (physical shop pilot telemetry sign-off required prior to `v2.0.0` GA tag).

## [1.0.0+1] — 2026-12-15

### Added
- **Setup & Security Foundation (`F1`, `SECURITY.md`):** Singleton SQLite `shop` profile setup (`en`/`hi` language toggle, UPI ID, salted PBKDF2-SHA256 shopkeeper PIN), exponential PIN brute-force cooldown (`15s -> 30s -> 60s -> 120s`), background auto-lock, Device Keystore SQLCipher hook, and zero-PII log scrubbing.
- **Database Schema & Migrations:** 11 Drift SQLite tables (`shops`, `products`, `product_aliases`, `labels`, `customers`, `bills`, `bill_items`, `payments`, `khata_entries`, `stock_movements`, `day_closings`), foreign keys, integer-paise checks, query indexes, WAL checkpointing, and non-destructive DB recovery modal.
- **Home Launchpad & Catalog (`F2`, `F3`, `F13`, `F14`):** Live Today's Sales / Net Khata Due / Low Stock KPIs, 7-day backup reminder banner, offline product CRUD with scaled `<= 256px` thumbnails, manufacturer barcode lookup, `product_aliases` manager, low-stock restock screen, and WhatsApp/text reorder export.
- **Weighed Labels & Printing (`F4`, `F5`, `F6`, `T11`, `T14`):** Snapshotted `SL<id>` weight & `₹`-budget labels, static `SP<id>` labels, offline Unicode `NotoSans` / `NotoSansDevanagari` `3 x 8` A4 PDF label sheets, and `50 x 25 mm` ESC/POS Bluetooth thermal printing with automatic A4 PDF fallback.
- **Counter Billing, Hold Cart & Checkout (`F7–F12`, `F15`, `U5`, `T3–T10`, `T17`, `T18`):** Collapsible rear-camera scanner with ~1200 ms debounce and duplicate `SL` guard, `<= 3`-tap quick-item presets, file-backed Hold/Resume carts preserving active `SL` locks, balanced Cash/UPI/Khata split checkout, live NPCI `upi://pay` QR modal, atomic `saveBill`, PIN-gated bill cancellation reversing stock/Khata/`SL` locks, append-only Khata ledger with amortized customer repayments & PII erase on ₹0 settlement, and offline receipt PDF/text share.
- **Offline Voice Billing & Guided Icon Mode (`V1–V7`, `U1`, `U2`, `U7`, `F18`, `F19`):** On-device `sherpa_onnx` / STT abstraction with airplane-mode privacy guard, Hindi/Hinglish/Devanagari fraction & `₹`-budget parser (`pav`, `aadha`, `pauna`, `dedh`, `dhai`), `"aur"`/`"phir"` batch splitter, ambiguity picker (`chawal`), non-mutating Voice Draft Review Sheet, alias learning, spoken `flutter_tts` counter tally, full `en`/`hi` ARB localization, and oversized tile Icon Mode (`IconModeBillingView`).
- **Serverless `#`-Fragment Digital Bill (`B1–B6`):** Zero-backend deflated `#`-fragment payload excluding customer phone & total Khata due, standalone offline `web_bill/` viewer with `Pay by UPI`, Payment QR sheet, Share PDF QR, client-side PDF export, and 30+ item file-share fallback.
- **Reports, Daily Closing, Backup & Settings (`F16`, `F17`, `U3`, `T13`, `ADR-012`):** PIN-locked Sales Reports, cash drawer closing reconciliation (`opening + cash received - cash paid out`), AES-256-GCM `.bbbak` encrypted backup export & atomic restore, and Settings/About screens with DPDP 2025 offline privacy and AGPL-3.0 disclosures.
- **Verification & Release Tooling (`T1–T18`):** 50+ phrase deterministic voice corpus (`test/voice_corpus/50_phrases_corpus_test.dart`), `T1–T18` acceptance matrix, headless + `integration_test/` counter E2E suite, 2,000-product / 10,000-bill SQLite scale benchmark, GitHub Actions CI/CD, GitHub Pages deploy, R8/ProGuard rules, and `--split-per-abi` release APK build config.

### License
- Dual-verified **GNU AGPL-3.0-or-later** across Dart code, offline category SVGs, and `web_bill/` static assets.
