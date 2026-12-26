# BillBench — Production Upgrade & Hardening Plan (Phases 56–100)

> **Scope:** Continuation of [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) (Phases 1–55). Phases **56–100** cover **V1.5–V2.0** production upgrades: SQLCipher database encryption, biometric-first + Argon2id security hardening, purchase/supplier stock-in & expiry tracking, WhatsApp/SMS khata reminders, voice undo & regional unit shortcuts, thermal print resilience, high-contrast daylight UI, and automated QA/release hardening.
>
> **Authoritative Specs:** [README.md](README.md) • [PRD](docs/01_PRD_Product_Requirements_Document.md) • [SRS](docs/02_SRS_Software_Requirements_Specification.md) • [ADD](docs/03_ADD_Architecture_Design_Document.md) • [TST](docs/04_TST_Testing_Strategy.md) • [ADRs](docs/06_ADR_Architecture_Decision_Records.md) • [SECURITY.md](SECURITY.md)

---

## Stage Overview (Phases 56–100 across 7 Stages)

| Stage | Phases | Production Upgrade Scope |
| :--- | :--- | :--- |
| **10. Database Encryption & Keystore Hardening** | Phases 56–62 | SQLCipher (`sqlite3mc`), Argon2id key derivation, Android Keystore, biometric unlock, screen-privacy & auto-lock |
| **11. Backup Integrity, Tamper Detection & Crypto-Wipe** | Phases 63–68 | Argon2id + AES-256-GCM backup v2, pre-restore MAC verification, `#`-fragment HMAC badge, brute-force lockout |
| **12. Supplier Stock-In, Margin & Expiry Tracking** | Phases 69–75 | `suppliers` & `purchase_entries` tables, batch expiry alerts, cost-vs-selling margin view, stock-in UI |
| **13. Khata Reminders, Pinned Customers & Dispute Logs** | Phases 76–81 | One-tap WhatsApp/SMS reminders with `upi://pay`, pinned top-10 customers, credit-limit soft warnings |
| **14. Voice V2, Regional Units & Cart Crash Recovery** | Phases 82–87 | Voice undo/edit (*"hatao"*), regional unit shortcuts (*dozen*, *pao*), SQLite-persisted active/parked carts |
| **15. Thermal Print Queue, Daylight UI & Accessibility** | Phases 88–93 | Offline thermal print queue/retry, high-contrast sunlight theme, `>= 48 dp` widget linter, Hindi/regional TTS |
| **16. Advanced QA, Voice Benchmarks & V2.0 Release** | Phases 94–100 | Noise-injected voice regression suite, SQLCipher migration tests, fuzzing, performance profiling, V2.0 release |

---

## Team Work Division (15 Phases Each)

| Owner | Phases (15 each) | Primary Ownership |
| :--- | :--- | :--- |
| **Himanshu** | **56–68, 95, 98, 100** | Security, SQLCipher Encryption, Backups, CI Security Gate & V2.0 Release |
| **Indrajit** | **69–81, 97, 99** | Suppliers, Stock-In, Expiry, Margin, Khata Reminders, Profiling & Pilot |
| **Chirag** | **82–94, 96** | Voice V2, Cart Crash Recovery, Thermal Print Queue, Daylight UI, l10n & Fuzzing |

> **Handoff Rule:** Merge **Phase 58** (SQLCipher + Drift migration v1→v2) before Indrajit (**Phase 69**) and Chirag (**Phase 84**) add new Drift tables.

---

## Stage 10: Database Encryption & Keystore Hardening (Phases 56–62)

### Phase 56: SQLCipher / `sqlite3mc` Native Integration
- **Files:** `pubspec.yaml`, `lib/data/database/app_database.dart`, `android/app/build.gradle.kts`
- **Coding Tasks:**
  1. Integrate `sqlite3` / `sqlcipher_flutter_libs` (or `sqlite3mc`) with Drift `NativeDatabase.createInBackground` `setup` hook.
  2. Execute `PRAGMA key` and `PRAGMA cipher_compatibility = 4;` before any table access.
- **Verification:** Database opens encrypted on-device; raw `.sqlite` file is unreadable by standard `sqlite3` CLI without the key.

### Phase 57: Argon2id Key Derivation & Salt Management
- **Files:** `lib/services/security/kdf_service.dart`, `test/unit/kdf_service_test.dart`
- **Coding Tasks:**
  1. Implement Argon2id KDF (`m = 65536 KB`, `t = 3`, `p = 1`) for deriving the 256-bit database master key from the shopkeeper PIN + 16-byte CSPRNG salt.
  2. Store the unique installation salt in `flutter_secure_storage` (Android Keystore).
- **Verification:** Unit tests verify deterministic derivation, unique salts, and `< 400 ms` mobile derivation latency.

### Phase 58: Plaintext-to-Encrypted SQLite Migration
- **Files:** `lib/data/database/migration_sqlcipher.dart`, `test/database/sqlcipher_migration_test.dart`
- **Coding Tasks:**
  1. Detect legacy unencrypted V1 `.sqlite` files on upgrade and migrate via `sqlcipher_export()` into a new encrypted database atomically.
  2. Securely delete the legacy plaintext file and WAL/SHM sidecars after checksum verification.
- **Verification:** DB test migrates a populated V1 database and asserts 100% row-count and paise-total parity.

### Phase 59: Biometric-First Unlock (`local_auth`)
- **Files:** `lib/services/security/biometric_service.dart`, `lib/app/pin_session_provider.dart`
- **Coding Tasks:**
  1. Integrate `local_auth` to unlock the Keystore-wrapped database key via fingerprint/face where available, with PIN fallback.
  2. Allow shopkeepers to toggle biometric unlock in Settings.
- **Verification:** Widget/integration test verifies biometric success unlocks session and failure falls back to PIN.

### Phase 60: App-Switcher Privacy & `FLAG_SECURE`
- **Files:** `android/app/src/main/kotlin/.../MainActivity.kt`, `lib/app/lifecycle_privacy_guard.dart`
- **Coding Tasks:**
  1. Enable Android `WindowManager.LayoutParams.FLAG_SECURE` on sensitive routes (`khata_list`, `customer_ledger`, `reports`, `settings`) to block screenshots and OS task-switcher previews.
  2. Obscure sensitive UI immediately on `AppLifecycleState.inactive` / `paused`.
- **Verification:** Manual/instrumentation check confirms blank/blurred preview in Android recents.

### Phase 61: Configurable Inactivity Auto-Lock
- **Files:** `lib/app/inactivity_timer.dart`, `lib/features/settings/security_settings_screen.dart`
- **Coding Tasks:**
  1. Track user pointer/keyboard activity and auto-lock PIN-protected routes after configurable timeout (`1`, `2`, `5` minutes).
  2. Require re-authentication on resume if backgrounded longer than 30 seconds.
- **Verification:** Unit/widget tests with `FixedClock` confirm lock triggers at exact threshold.

### Phase 62: Secure Memory Hygiene & Key Zeroization Helpers
- **Files:** `lib/services/security/secure_bytes.dart`
- **Coding Tasks:**
  1. Wrap derived key buffers in a `SecureBytes` helper that overwrites `Uint8List` with zeros in `dispose()` immediately after `PRAGMA key` or backup operations.
- **Verification:** Unit test verifies buffer contents are zeroed after `dispose()`.

---

## Stage 11: Backup Integrity, Tamper Detection & Crypto-Wipe (Phases 63–68)

### Phase 63: Backup Format V2 (Argon2id + AES-256-GCM)
- **Files:** `lib/services/backup/backup_crypto_v2.dart`, `test/unit/backup_crypto_v2_test.dart`
- **Coding Tasks:**
  1. Derive a dedicated backup key using Argon2id with a separate backup salt and domain-separation context string.
  2. Encrypt compressed archive with AES-256-GCM using a fresh 12-byte CSPRNG nonce per export and 16-byte auth tag.
- **Verification:** Unit tests verify unique nonces, wrong-password rejection, and bit-flip tamper rejection.

### Phase 64: Pre-Restore Integrity & Schema Verification
- **Files:** `lib/services/backup/backup_restore_service.dart`
- **Coding Tasks:**
  1. Verify AES-GCM authentication tag, archive magic header, and SQLite `PRAGMA integrity_check` in a staging directory before touching the live database.
  2. Roll back cleanly if any check fails.
- **Verification:** Corrupted/truncated backup restore test leaves live database untouched.

### Phase 65: Automated Export Verification & Weekly Backup Cue
- **Files:** `lib/services/backup/backup_scheduler.dart`, `lib/features/home/home_screen.dart`
- **Coding Tasks:**
  1. After each backup export, re-read the file header and verify non-zero size + valid GCM envelope.
  2. Show a non-intrusive Home banner if `last_backup_at` is older than 7 days.
- **Verification:** Widget test verifies banner appears when `last_backup_at > 7 days` and dismisses after export.

### Phase 66: Digital Bill `#`-Fragment HMAC Integrity Badge
- **Files:** `lib/domain/digital_bill/bill_payload_encoder.dart`, `web_bill/app.js`
- **Coding Tasks:**
  1. Append a compact truncated HMAC-SHA256 tag (derived from shop-local key) to the `#`-fragment payload.
  2. Display a clear **"Offline Digital Copy"** vs. **"Modified Link Warning"** badge in `web_bill/app.js` if the URL fragment is altered.
- **Verification:** JS/Dart unit tests confirm tampered quantities trigger the warning badge.

### Phase 67: Progressive PIN Lockout & Attempt Counter Persistence
- **Files:** `lib/services/security/lockout_store.dart`, `test/unit/lockout_store_test.dart`
- **Coding Tasks:**
  1. Persist failed PIN attempt counts and `locked_until` timestamp in `flutter_secure_storage` (survives app restarts).
  2. Enforce progressive cooldowns: 3 fails -> 30s, 5 fails -> 5m, 8 fails -> 30m.
- **Verification:** Unit tests verify cooldowns survive simulated app restart.

### Phase 68: Optional Self-Destruct / Crypto-Wipe Protocol
- **Files:** `lib/services/security/crypto_wipe_service.dart`, `lib/features/settings/security_settings_screen.dart`
- **Coding Tasks:**
  1. Add an opt-in setting: after 10 consecutive failed PIN attempts, wipe the local SQLCipher database, salts, and `flutter_secure_storage` keys, returning to clean Setup.
- **Verification:** Integration test verifies opt-in wipe clears all tables and keys after 10th failure.

---

## Stage 12: Supplier Stock-In, Margin & Expiry Tracking (Phases 69–75)

### Phase 69: `suppliers` & `purchase_entries` Drift Tables
- **Files:** `lib/data/database/tables/purchase_tables.dart`, `lib/data/database/app_database.dart`
- **Coding Tasks:**
  1. Add `suppliers` (`id`, `name`, `phone`, `notes`) and `purchase_entries` (`id`, `supplier_id`, `product_id`, `qty`, `cost_paise`, `expiry_date`, `created_at`).
  2. Add `cost_paise` (nullable) to `products` in Drift migration v2.
- **Verification:** Migration test upgrades v1 -> v2 without data loss.

### Phase 70: Atomic Stock-In / Purchase Repository
- **Files:** `lib/data/repositories/purchase_repository.dart`, `test/database/purchase_repository_test.dart`
- **Coding Tasks:**
  1. Implement `recordPurchase(...)` inside a single SQLite transaction: insert `purchase_entries`, increment `products.stock_qty`, and append `stock_movements` (`type = 'purchase'`).
- **Verification:** DB test confirms stock quantity and movement ledger stay in exact sync.

### Phase 71: Stock-In UI & Barcode Scan-to-Restock
- **Files:** `lib/features/products/stock_in_screen.dart`
- **Coding Tasks:**
  1. Build a fast Stock-In screen supporting camera barcode scan, quantity, cost price, and optional expiry date.
- **Verification:** Widget test verifies scanning an existing product pre-fills details and updates stock.

### Phase 72: Expiry & Near-Expiry Alerts
- **Files:** `lib/domain/inventory/expiry_checker.dart`, `lib/features/products/expiry_alerts_screen.dart`
- **Coding Tasks:**
  1. Query `purchase_entries` where `expiry_date` is within 14 days or already expired.
  2. Surface a badge on the Products/Home screen for near-expiry batches.
- **Verification:** Unit tests verify 14-day window and expired-item sorting.

### Phase 73: Basic Margin & Cost-vs-Selling Summary
- **Files:** `lib/domain/reports/margin_calculator.dart`, `lib/features/reports/reports_screen.dart`
- **Coding Tasks:**
  1. Compute estimated gross margin in integer paise for billed items that have `cost_paise` recorded, clearly marking items without cost data.
- **Verification:** Unit tests verify zero-float integer-paise margin math.

### Phase 74: Supplier Ledger & Quick Restock List
- **Files:** `lib/features/products/suppliers_screen.dart`
- **Coding Tasks:**
  1. Allow viewing purchase history per supplier and exporting a shareable restock list from low-stock items.
- **Verification:** Widget test confirms low-stock items export cleanly to share sheet.

### Phase 75: Bulk Price & Stock CSV Import/Export (Local Only)
- **Files:** `lib/services/import_export/catalog_csv_service.dart`
- **Coding Tasks:**
  1. Support exporting/importing `products` as UTF-8 CSV for shops migrating from spreadsheets, with strict paise validation.
- **Verification:** Unit test verifies malformed CSV rows are rejected with line-level error messages.

---

## Stage 13: Khata Reminders, Pinned Customers & Dispute Logs (Phases 76–81)

### Phase 76: One-Tap WhatsApp / SMS Khata Reminder Templates
- **Files:** `lib/domain/khata/reminder_formatter.dart`, `lib/features/khata/customer_ledger_screen.dart`
- **Coding Tasks:**
  1. Generate polite Hindi/English payment reminder messages containing customer name, exact due in `₹`, and an embedded `upi://pay` link.
  2. Launch OS share / WhatsApp intent only on explicit shopkeeper tap.
- **Verification:** Unit tests verify message formatting and URL-encoded UPI link.

### Phase 77: Pinned Top-10 Regular Khata Customers
- **Files:** `lib/data/database/tables/core_tables.dart`, `lib/features/billing/checkout_screen.dart`
- **Coding Tasks:**
  1. Add `is_pinned` boolean to `customers` and surface pinned/frequent customers as one-tap chips on the Checkout Khata selector.
- **Verification:** Widget test confirms pinned customers appear first without searching.

### Phase 78: Soft Credit-Limit Warning on Checkout
- **Files:** `lib/domain/khata/credit_limit_checker.dart`, `lib/features/billing/checkout_screen.dart`
- **Coding Tasks:**
  1. When `current_balance + khata_paise > credit_limit_paise`, show a clear warning banner (allowing owner override) before finalizing.
- **Verification:** Unit & widget tests verify warning triggers at exact paise boundary.

### Phase 79: Customer Statement Date-Range Filter & PDF Export
- **Files:** `lib/services/pdf/khata_statement_pdf.dart`
- **Coding Tasks:**
  1. Add date-range filtering to `customer_ledger_screen` and generate a printable/shareable A4 PDF statement with opening/closing balances.
- **Verification:** PDF generation test produces valid non-empty bytes with itemized rows.

### Phase 80: Dispute-Proof Khata Entry Notes & Bill Jump
- **Files:** `lib/features/khata/customer_ledger_screen.dart`
- **Coding Tasks:**
  1. Make every bill-linked `khata_entries` row tappable to jump directly to `bill_detail_screen` for instant item-level verification.
- **Verification:** Widget navigation test verifies tap opens matching `bill_detail`.

### Phase 81: Zero-Balance Customer Archival / Erasure (DPDP Alignment)
- **Files:** `lib/data/repositories/khata_repository.dart`, `lib/features/khata/customer_ledger_screen.dart`
- **Coding Tasks:**
  1. Allow erasing/anonymizing customer PII (`name`, `phone`) only when `balance_paise == 0`, preserving anonymized financial totals.
- **Verification:** DB test blocks erasure when `balance_paise != 0` and succeeds when `0`.

---

## Stage 14: Voice V2, Regional Units & Cart Crash Recovery (Phases 82–87)

### Phase 82: Voice Draft Undo & Edit Commands (*"hatao"*, *"kam karo"*)
- **Files:** `lib/domain/voice/voice_command_parser.dart`, `test/unit/voice_command_parser_test.dart`
- **Coding Tasks:**
  1. Parse removal/adjustment phrases (*"cheeni hatao"*, *"remove rice"*, *"do nahi ek kilo"*) against the staged voice draft card before confirmation.
- **Verification:** Unit tests verify draft line removal and quantity replacement.

### Phase 83: Regional Unit Shortcuts (*dozen*, *pao*, *chhatank*)
- **Files:** `lib/domain/voice/unit_normalizer.dart`
- **Coding Tasks:**
  1. Map common regional spoken units (`dozen` = 12 pcs, `pao` = 250 g, `sava` = 1.25x, `dhai` = 2.5x) into canonical `piece`/`g`/`ml` quantities.
- **Verification:** Unit tests cover Hindi/English regional unit combinations.

### Phase 84: SQLite-Persisted Active & Parked Carts (Crash Recovery)
- **Files:** `lib/data/database/tables/cart_tables.dart`, `lib/features/billing/cart_notifier.dart`
- **Coding Tasks:**
  1. Persist active cart lines and `parked_carts` in SQLite so an OS process kill or battery drain mid-bill restores the exact cart and `SL` label locks on relaunch.
- **Verification:** DB/widget test simulates app restart mid-bill and verifies cart restoration.

### Phase 85: Quick-Item Grid Customization
- **Files:** `lib/features/billing/quick_items_bar.dart`, `lib/features/products/product_form_screen.dart`
- **Coding Tasks:**
  1. Allow pinning up to 12 fast-moving unlabelled items (e.g., *loose tea*, *coriander*, *carry bag*) to the Billing Quick-Item grid.
- **Verification:** Widget test verifies pinned items appear in order and add to cart in 1 tap.

### Phase 86: Spoken Price-Check Mode (*"cheeni ka bhav kya hai"*)
- **Files:** `lib/domain/voice/price_query_parser.dart`, `lib/features/billing/billing_screen.dart`
- **Coding Tasks:**
  1. Detect price-inquiry utterances and speak back the current unit price via `flutter_tts` without adding to cart.
- **Verification:** Unit test verifies price-query intent does not mutate cart state.

### Phase 87: Voice Alias Auto-Suggest on Manual Correction
- **Files:** `lib/features/billing/voice_draft_sheet.dart`
- **Coding Tasks:**
  1. When a shopkeeper corrects an unrecognized spoken word to a catalog product twice, prompt once to save it to `product_aliases`.
- **Verification:** Widget test verifies alias suggestion appears after 2nd correction.

---

## Stage 15: Thermal Print Queue, Daylight UI & Accessibility (Phases 88–93)

### Phase 88: Offline Thermal Print Queue & Auto-Retry
- **Files:** `lib/services/printer/print_queue_service.dart`, `lib/features/settings/printer_settings_screen.dart`
- **Coding Tasks:**
  1. Queue failed Bluetooth thermal print jobs locally with one-tap **Retry** so printer disconnects never block checkout.
- **Verification:** Unit test with mocked BT printer verifies failed job queues and succeeds on retry.

### Phase 89: 58 mm / 80 mm ESC/POS Receipt Layout Polish
- **Files:** `lib/services/printer/esc_pos_receipt_builder.dart`
- **Coding Tasks:**
  1. Support both 58 mm (32-char) and 80 mm (48-char) thermal receipt widths with shop header, itemized `₹` totals, split tender breakdown, and optional UPI QR.
- **Verification:** Byte-output unit tests verify column alignment for both widths.

### Phase 90: High-Contrast Sunlight Theme
- **Files:** `lib/app/theme_high_contrast.dart`, `lib/features/settings/appearance_settings_screen.dart`
- **Coding Tasks:**
  1. Add an optional high-contrast daylight theme (pure black/white/amber accents, thicker borders) for outdoor or bright-counter visibility.
- **Verification:** Widget test verifies theme switch updates `ThemeData` contrast tokens.

### Phase 91: Automated `>= 48 dp` Touch-Target Widget Linter
- **Files:** `test/helpers/touch_target_checker.dart`, `test/widget/touch_target_audit_test.dart`
- **Coding Tasks:**
  1. Write a reusable test helper that walks `ElevatedButton`, `IconButton`, `InkWell`, and `ListTile` widgets on all primary screens and asserts `size >= 48.0 × 48.0`.
- **Verification:** CI runs `touch_target_audit_test.dart` and fails if any primary control is undersized.

### Phase 92: Regional Language Pack Expansion & TTS Voice Selection
- **Files:** `lib/l10n/app_hi.arb`, `lib/l10n/app_mr.arb`, `lib/services/voice/tts_service.dart`
- **Coding Tasks:**
  1. Complete Hindi (`hi`) and add Marathi (`mr`) / regional ARB scaffolding, plus allow selecting installed offline Android TTS voice in Settings.
- **Verification:** `flutter gen-l10n` succeeds with zero missing keys.

### Phase 93: Icon Mode Guided Onboarding Tour
- **Files:** `lib/features/home/icon_mode_tour.dart`
- **Coding Tasks:**
  1. Add a 3-step visual + `flutter_tts` audio walkthrough for new helpers using Icon Mode.
- **Verification:** Widget test verifies tour completes and persists `onboarding_seen` flag.

---

## Stage 16: Advanced QA, Voice Benchmarks & V2.0 Release (Phases 94–100)

### Phase 94: Noise-Injected Voice Regression Benchmark Suite
- **Files:** `test/voice/voice_benchmark_test.dart`, `test/fixtures/voice_phrases_v2.json`
- **Coding Tasks:**
  1. Build a 100-phrase Hindi/English/regional-unit regression suite covering `V1–V7`, undo commands, and noisy transcripts.
- **Verification:** CI asserts `>= 95%` exact parse accuracy on benchmark transcripts.

### Phase 95: Backup & SQLCipher Upgrade Stress Tests
- **Files:** `test/integration/upgrade_stress_test.dart`
- **Coding Tasks:**
  1. Test V1 plaintext -> V2 SQLCipher migration, backup v2 export/restore, and 10,000-bill query performance.
- **Verification:** All stress tests pass within target latency (`< 500 ms` for dashboard/khata queries).

### Phase 96: Fuzz Testing for Parsers & `#`-Fragment Decoder
- **Files:** `test/unit/parser_fuzz_test.dart`
- **Coding Tasks:**
  1. Fuzz `PaiseFormatter.parseInput`, voice phrase parsers, barcode prefix decoders, and `#`-fragment decoders with malformed/unicode/extreme inputs.
- **Verification:** Zero unhandled exceptions across 10,000+ generated inputs.

### Phase 97: APK Size & Cold-Start Profiling
- **Files:** `docs/04_TST_Testing_Strategy.md`, `.github/workflows/release_check.yml`
- **Coding Tasks:**
  1. Measure split-ABI APK size and cold-start time on low-cost Android hardware (2–3 GB RAM), ensuring Argon2id + SQLCipher init stays responsive.
- **Verification:** Release workflow logs APK size and passes size budget check.

### Phase 98: Security Audit & Dependency License Gate
- **Files:** `.github/workflows/security_gate.yml`
- **Coding Tasks:**
  1. Automate `flutter pub outdated`, license compatibility check (AGPL-3.0), and secret-scanning (`gitleaks` / regex) on every PR.
- **Verification:** CI security gate passes with zero high-severity findings.

### Phase 99: Extended Shop Pilot (V2.0 Field Validation)
- **Files:** `CHANGELOG.md`, `docs/05_RPM_Project_Roadmap_Sprint_Plan.md`
- **Coding Tasks:**
  1. Deploy V2.0 release candidate to pilot shops; validate SQLCipher migration, thermal print queue, and WhatsApp khata reminders in real rush-hour use.
- **Verification:** Pilot feedback logged and all critical/high issues resolved.

### Phase 100: Version 2.0 Signed Release & Public Advisory
- **Files:** `CHANGELOG.md`, `SECURITY.md`, `README.md`
- **Coding Tasks:**
  1. Tag `v2.0.0`, publish signed split-ABI APKs, checksums, and updated documentation.
- **Verification:** Clean tag build passes full `flutter test`, `flutter analyze`, and release checklist.
