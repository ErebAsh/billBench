# BillBench — Production Upgrade & Hardening Plan (Phases 56–100)

> **Scope:** Continuation of [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) (Phases 1–55). Every phase in **Phases 56–100** is a **substantial, production-grade capability (500+ LOC per phase)** covering full-stack vertical slices (Drift schema/migrations, domain logic, services, UI screens, and automated tests).
>
> **Authoritative Specs:** [README.md](README.md) • [PRD](docs/01_PRD_Product_Requirements_Document.md) • [SRS](docs/02_SRS_Software_Requirements_Specification.md) • [ADD](docs/03_ADD_Architecture_Design_Document.md) • [TST](docs/04_TST_Testing_Strategy.md) • [ADRs](docs/06_ADR_Architecture_Decision_Records.md) • [SECURITY.md](SECURITY.md)

---

## Stage Overview (Phases 56–100 across 7 Stages)

| Stage | Phases | Production Upgrade Scope (500+ LOC / Phase) |
| :--- | :--- | :--- |
| **10. Database Encryption, Keystore & Biometrics** | Phases 56–62 | SQLCipher (`sqlite3mc`), Argon2id KDF, V1→V2 migration, `local_auth`, `FLAG_SECURE`, auto-lock, key zeroization |
| **11. Backup V2, Tamper Detection & Crypto-Wipe** | Phases 63–68 | Argon2id + AES-256-GCM backup v2, pre-restore staging, `#`-fragment HMAC, progressive lockout, crypto-wipe |
| **12. FTS5 Search, Suppliers, FEFO Expiry & GST** | Phases 69–75 | SQLite FTS5, `suppliers`/`purchase_entries`, FEFO expiry, margin engine, CSV bulk import, optional GST/HSN |
| **13. Khata Reminders, Loyalty & DPDP Erasure** | Phases 76–81 | WhatsApp/SMS `upi://pay` reminders, pinned customers, credit-limit guard, PDF statements, loyalty points, DPDP erasure |
| **14. Voice V2, LAN Sync & Cart Crash Recovery** | Phases 82–87 | Voice undo/regional units/price-check, SQLite-persisted carts, mDNS LAN multi-counter outbox sync |
| **15. Thermal Print Queue, HID Wedge & Daylight UI** | Phases 88–93 | Raw socket/BT ESC/POS print queue, 58/80 mm layouts, HID barcode batch scan, sunlight theme, `>= 48 dp` linter, l10n |
| **16. Advanced QA, Fuzzing & V2.0 Release** | Phases 94–100 | 100-phrase noisy voice benchmark, SQLCipher stress tests, parser fuzzing, APK profiling, CI security gate, V2.0 release |

---

## Team Work Division (15 Phases Each)

| Owner | Phases (15 each) | Primary Ownership |
| :--- | :--- | :--- |
| **Himanshu** | **56–68, 95, 98, 100** | Security, SQLCipher Encryption, Backups, CI Security Gate & V2.0 Release |
| **Indrajit** | **69–81, 97, 99** | FTS5, Suppliers, FEFO Expiry, GST/HSN, Khata, Loyalty, Profiling & Pilot |
| **Chirag** | **82–94, 96** | Voice V2, LAN Sync, Cart Recovery, Print Queue, HID Batch Scan, UI & Fuzzing |

> **Handoff Rule:** Merge **Phase 58** (SQLCipher + Drift migration v1→v2) before Indrajit (**Phase 69**) and Chirag (**Phase 84**) add new Drift tables.

---

## Stage 10: Database Encryption, Keystore & Biometrics (Phases 56–62)

### Phase 56: SQLCipher / `sqlite3mc` Native Integration & Key Lifecycle (~550+ LOC)
- **Files:** `pubspec.yaml`, `android/app/build.gradle.kts`, `lib/data/database/encrypted_executor.dart`, `lib/data/database/app_database.dart`, `test/database/sqlcipher_open_test.dart`
- **Architecture & Implementation:**
  1. Integrate `sqlite3` + `sqlcipher_flutter_libs` (or `sqlite3mc`) into Drift's `NativeDatabase.createInBackground` `setup` hook.
  2. Configure `PRAGMA key`, `PRAGMA cipher_compatibility = 4`, `PRAGMA kdf_iter`, and WAL mode compatibility.
  3. Build an `EncryptedExecutorFactory` with structured error mapping (`WrongKeyFailure`, `CorruptCipherFailure`) and diagnostic health checks.
- **Verification:** DB test confirms raw `.sqlite` bytes are unreadable by standard `sqlite3` CLI without the key.

### Phase 57: Argon2id Key Derivation & Android Keystore Salt Vault (~550+ LOC)
- **Files:** `lib/services/security/kdf_service.dart`, `lib/services/security/keystore_vault.dart`, `lib/services/security/pin_hasher.dart`, `test/unit/kdf_service_test.dart`
- **Architecture & Implementation:**
  1. Implement Argon2id KDF (`m = 65536 KB`, `t = 3`, `p = 1`) for deriving 256-bit database master keys from shopkeeper PIN + 16-byte CSPRNG salt.
  2. Build `KeystoreVault` over `flutter_secure_storage` (Android Keystore) to store installation salts, wrapped master keys, and key-version metadata.
  3. Add adaptive parameter benchmarking on first run to keep derivation `< 400 ms` on 2 GB RAM devices.
- **Verification:** Unit tests verify deterministic derivation, unique salts, and constant-time verification.

### Phase 58: Atomic Plaintext-to-Encrypted V1→V2 Migration Engine (~600+ LOC)
- **Files:** `lib/data/database/migration_sqlcipher.dart`, `lib/features/settings/migration_progress_dialog.dart`, `test/database/sqlcipher_migration_test.dart`
- **Architecture & Implementation:**
  1. Detect legacy unencrypted V1 `.sqlite` files on app startup and run `sqlcipher_export()` into a staged encrypted database.
  2. Verify row counts and integer-paise checksums across all 11 tables before swapping files atomically.
  3. Securely overwrite/delete legacy plaintext `.sqlite`, `-wal`, and `-shm` files; show a non-dismissible migration progress dialog.
- **Verification:** DB test migrates a populated V1 database and asserts 100% row-count and paise-total parity.

### Phase 59: Biometric-First Unlock (`local_auth`) & Keystore Wrapping (~550+ LOC)
- **Files:** `lib/services/security/biometric_service.dart`, `lib/app/pin_session_provider.dart`, `lib/features/settings/biometric_setup_sheet.dart`, `test/widget/biometric_unlock_test.dart`
- **Architecture & Implementation:**
  1. Integrate `local_auth` to unlock the Keystore-wrapped database key via fingerprint/face with seamless PIN fallback.
  2. Handle hardware unavailability, enrollment changes, and `BiometricLockout` states cleanly.
  3. Add Settings toggle + enrollment verification flow.
- **Verification:** Widget/unit tests verify biometric success unlocks session and failure/cancel falls back to PIN.

### Phase 60: App-Switcher Privacy (`FLAG_SECURE`) & Lifecycle Blur Guard (~500+ LOC)
- **Files:** `android/app/src/main/kotlin/.../MainActivity.kt`, `lib/services/security/screen_privacy_channel.dart`, `lib/app/lifecycle_privacy_guard.dart`, `test/widget/privacy_guard_test.dart`
- **Architecture & Implementation:**
  1. Implement a `MethodChannel` toggling Android `WindowManager.LayoutParams.FLAG_SECURE` dynamically on sensitive routes (`khata_list`, `customer_ledger`, `reports`, `settings`).
  2. Wrap sensitive screens in `LifecyclePrivacyGuard` that renders an opaque privacy shield immediately on `AppLifecycleState.inactive` / `paused`.
- **Verification:** Widget tests verify privacy shield activates on lifecycle pause and clears on authenticated resume.

### Phase 61: Configurable Inactivity Auto-Lock & Background Timeout (~500+ LOC)
- **Files:** `lib/app/inactivity_timer.dart`, `lib/features/settings/security_settings_screen.dart`, `test/unit/inactivity_timer_test.dart`
- **Architecture & Implementation:**
  1. Build a global `Listener` + `InactivityTimer` tracking pointer/keyboard events and locking PIN-protected routes after `1`, `2`, or `5` minutes.
  2. Enforce immediate re-authentication if backgrounded longer than 30 seconds, using `AppClock` for deterministic testing.
- **Verification:** Unit/widget tests with `FixedClock` confirm lock triggers at exact threshold.

### Phase 62: Secure Memory Hygiene & Key Zeroization Framework (~500+ LOC)
- **Files:** `lib/services/security/secure_bytes.dart`, `lib/services/security/key_scope.dart`, `test/unit/secure_bytes_test.dart`
- **Architecture & Implementation:**
  1. Implement `SecureBytes` and `KeyScope.withKey(...)` wrappers that zero-fill `Uint8List` buffers in `finally` blocks immediately after `PRAGMA key` or backup crypto.
  2. Refactor all PIN/KDF/backup call sites to use `KeyScope` with lint-enforced disposal.
- **Verification:** Unit tests verify buffer contents are zeroed after `dispose()` and exception paths.

---

## Stage 11: Backup V2, Tamper Detection & Crypto-Wipe (Phases 63–68)

### Phase 63: Backup Format V2 (Argon2id + AES-256-GCM Envelope) (~600+ LOC)
- **Files:** `lib/services/backup/backup_crypto_v2.dart`, `lib/services/backup/backup_envelope.dart`, `test/unit/backup_crypto_v2_test.dart`
- **Architecture & Implementation:**
  1. Derive a dedicated backup key via Argon2id with a separate backup salt and domain-separation context string.
  2. Encrypt compressed SQLite/JSON archives with AES-256-GCM using a fresh 12-byte CSPRNG nonce per export and 16-byte auth tag.
  3. Support backward-compatible V1 `.bbbak` decryption during restore.
- **Verification:** Unit tests verify unique nonces, wrong-password rejection, and bit-flip tamper rejection.

### Phase 64: Pre-Restore Staging, Integrity & Schema Verification (~550+ LOC)
- **Files:** `lib/services/backup/backup_restore_service.dart`, `lib/features/settings/backup_restore_sheet.dart`, `test/database/backup_staging_test.dart`
- **Architecture & Implementation:**
  1. Decrypt and verify the AES-GCM tag, magic header, and `PRAGMA integrity_check` inside an isolated staging directory before touching the live database.
  2. Display backup metadata (shop name, bill count, timestamp) for user confirmation prior to atomic swap.
- **Verification:** Corrupted/truncated backup restore test leaves live database 100% untouched.

### Phase 65: Automated Export Verification & Weekly Backup Cue (~500+ LOC)
- **Files:** `lib/services/backup/backup_scheduler.dart`, `lib/features/home/widgets/backup_reminder_banner.dart`, `test/widget/backup_banner_test.dart`
- **Architecture & Implementation:**
  1. Re-read exported `.bbbak` headers post-write to verify non-zero size and valid GCM envelope.
  2. Surface a non-intrusive Home banner when `last_backup_at` exceeds 7 days, with one-tap jump to Backup.
- **Verification:** Widget test verifies banner appears when `last_backup_at > 7 days` and dismisses after export.

### Phase 66: Digital Bill `#`-Fragment HMAC Integrity Badge (~550+ LOC)
- **Files:** `lib/domain/digital_bill/bill_payload_encoder.dart`, `web_bill/app.js`, `web_bill/style.css`, `web_bill/test_web_bill.mjs`
- **Architecture & Implementation:**
  1. Append a compact truncated HMAC-SHA256 tag (derived from shop-local key) to the `#`-fragment payload.
  2. Update `web_bill/app.js` to verify the tag and render an **"Offline Digital Copy"** vs. **"Modified Link Warning"** badge.
- **Verification:** JS/Dart unit tests confirm tampered quantities trigger the warning badge.

### Phase 67: Persistent Progressive PIN Lockout & Audit Log (~550+ LOC)
- **Files:** `lib/services/security/lockout_store.dart`, `lib/features/settings/pin_prompt_dialog.dart`, `test/unit/lockout_store_test.dart`
- **Architecture & Implementation:**
  1. Persist failed PIN attempt counts and `locked_until` timestamps in `flutter_secure_storage` (surviving app restarts).
  2. Enforce progressive cooldowns (3 fails → 30s, 5 fails → 5m, 8 fails → 30m) with live countdown UI.
- **Verification:** Unit/widget tests verify cooldowns survive simulated app restart.

### Phase 68: Opt-In Self-Destruct / Crypto-Wipe Protocol (~550+ LOC)
- **Files:** `lib/services/security/crypto_wipe_service.dart`, `lib/features/settings/security_settings_screen.dart`, `test/integration/crypto_wipe_test.dart`
- **Architecture & Implementation:**
  1. Add an opt-in setting: after 10 consecutive failed PIN attempts, wipe the local SQLCipher database, salts, backups cache, and `flutter_secure_storage` keys, returning cleanly to Setup.
- **Verification:** Integration test verifies opt-in wipe clears all tables and keys after the 10th failure.

---

## Stage 12: FTS5 Search, Suppliers, FEFO Expiry & GST (Phases 69–75)

### Phase 69: SQLite FTS5 Full-Text Product Search Engine (~550+ LOC)
- **Files:** `lib/data/database/tables/fts_setup.dart`, `lib/data/repositories/product_search_repository.dart`, `lib/features/products/product_search_bar.dart`, `test/database/fts5_search_test.dart`
- **Architecture & Implementation:**
  1. Create `products_fts` virtual table (`name`, `barcode`, `aliases`) with `INSERT`/`UPDATE`/`DELETE` SQLite triggers.
  2. Implement sub-millisecond prefix-matching (`query*`) search with alias ranking for 10,000+ item catalogs.
- **Verification:** Benchmark test asserts `< 10 ms` search latency across 10,000 products.

### Phase 70: `suppliers` & `purchase_entries` Schema + Atomic Stock-In (~600+ LOC)
- **Files:** `lib/data/database/tables/purchase_tables.dart`, `lib/data/repositories/purchase_repository.dart`, `test/database/purchase_repository_test.dart`
- **Architecture & Implementation:**
  1. Add `suppliers` and `purchase_entries` (`cost_paise`, `expiry_date`, `batch_no`) plus nullable `cost_paise` on `products` in Drift migration v2.
  2. Implement `recordPurchase(...)` inside a single SQLite transaction: insert purchase, increment `stock_qty`, and append `stock_movements`.
- **Verification:** DB test confirms stock quantity and movement ledger stay in exact sync.

### Phase 71: Stock-In UI & Barcode Scan-to-Restock Flow (~550+ LOC)
- **Files:** `lib/features/products/stock_in_screen.dart`, `lib/features/products/widgets/supplier_picker_sheet.dart`, `test/widget/stock_in_screen_test.dart`
- **Architecture & Implementation:**
  1. Build a fast Stock-In screen supporting camera barcode scan, quantity, cost price, batch number, and optional expiry date.
- **Verification:** Widget test verifies scanning an existing product pre-fills details and updates stock.

### Phase 72: FEFO Batch & Expiry Alert Engine (~550+ LOC)
- **Files:** `lib/domain/inventory/expiry_checker.dart`, `lib/features/products/expiry_alerts_screen.dart`, `test/unit/expiry_checker_test.dart`
- **Architecture & Implementation:**
  1. Query `purchase_entries` for batches expiring within 14 days or already expired, sorted First-Expiry-First-Out (FEFO).
  2. Surface an expiry badge on Home/Products with one-tap write-off/adjustment.
- **Verification:** Unit/widget tests verify 14-day window, FEFO ordering, and stock write-off.

### Phase 73: Integer-Paise Gross Margin & Cost-vs-Selling Reports (~550+ LOC)
- **Files:** `lib/domain/reports/margin_calculator.dart`, `lib/features/reports/margin_report_view.dart`, `test/unit/margin_calculator_test.dart`
- **Architecture & Implementation:**
  1. Compute estimated gross margin in integer paise for billed items with `cost_paise`, clearly flagging items missing cost data.
- **Verification:** Unit tests verify zero-float integer-paise margin math across partial-cost carts.

### Phase 74: Supplier Ledger & Bulk CSV Catalog Import/Export (~600+ LOC)
- **Files:** `lib/features/products/suppliers_screen.dart`, `lib/services/import_export/catalog_csv_service.dart`, `test/unit/catalog_csv_test.dart`
- **Architecture & Implementation:**
  1. View purchase history per supplier and export shareable restock lists from low-stock items.
  2. Support UTF-8 CSV catalog import/export with strict integer-paise validation and line-level error reporting.
- **Verification:** Unit test verifies malformed CSV rows are rejected with exact line numbers.

### Phase 75: Optional GST / HSN Summary & B2B Tax Invoice Mode (~650+ LOC)
- **Files:** `lib/domain/tax/gst_calculator.dart`, `lib/features/settings/gst_settings_screen.dart`, `lib/features/reports/gstr_summary_screen.dart`, `test/unit/gst_calculator_test.dart`
- **Architecture & Implementation:**
  1. Add optional (off by default) HSN code & GST slab (`0%`, `5%`, `12%`, `18%`, `28%`) per product, computing CGST/SGST or IGST in integer paise.
  2. Generate CA-ready HSN-wise outward summary CSV/PDF for shops that opt in.
- **Verification:** Unit tests verify exact paise tax splits and zero impact when GST mode is disabled.

---

## Stage 13: Khata Reminders, Loyalty & DPDP Erasure (Phases 76–81)

### Phase 76: One-Tap WhatsApp / SMS Khata Reminders (`upi://pay`) (~550+ LOC)
- **Files:** `lib/domain/khata/reminder_formatter.dart`, `lib/features/khata/widgets/reminder_preview_sheet.dart`, `test/unit/reminder_formatter_test.dart`
- **Architecture & Implementation:**
  1. Generate polite Hindi/English payment reminders with customer name, exact due in `₹`, and URL-encoded `upi://pay` link.
  2. Launch OS share / WhatsApp intent strictly on explicit owner tap.
- **Verification:** Unit/widget tests verify message formatting and UPI link encoding.

### Phase 77: Pinned Top-10 Regular Khata Customers (~500+ LOC)
- **Files:** `lib/data/database/tables/core_tables.dart`, `lib/features/billing/widgets/pinned_customers_bar.dart`, `test/widget/pinned_customers_test.dart`
- **Architecture & Implementation:**
  1. Add `is_pinned` to `customers` and surface pinned/frequent customers as one-tap chips on Checkout.
- **Verification:** Widget test confirms pinned customers appear first without searching.

### Phase 78: Soft Credit-Limit Warning & Override Flow (~500+ LOC)
- **Files:** `lib/domain/khata/credit_limit_checker.dart`, `lib/features/billing/checkout_screen.dart`, `test/unit/credit_limit_test.dart`
- **Architecture & Implementation:**
  1. Warn when `current_balance + khata_paise > credit_limit_paise`, allowing explicit owner override before finalizing.
- **Verification:** Unit/widget tests verify warning triggers at exact paise boundary.

### Phase 79: Date-Range Customer Statement PDF Export (~550+ LOC)
- **Files:** `lib/services/pdf/khata_statement_pdf.dart`, `lib/features/khata/customer_ledger_screen.dart`, `test/unit/khata_statement_pdf_test.dart`
- **Architecture & Implementation:**
  1. Filter `khata_entries` by date range and generate a printable/shareable A4 PDF statement with opening/closing balances.
- **Verification:** PDF test produces valid non-empty bytes with itemized rows.

### Phase 80: Dispute-Proof Khata Entry Notes & Bill Jump (~500+ LOC)
- **Files:** `lib/features/khata/customer_ledger_screen.dart`, `lib/features/billing/bill_detail_screen.dart`, `test/widget/khata_bill_jump_test.dart`
- **Architecture & Implementation:**
  1. Make every bill-linked `khata_entries` row tappable to jump directly to `bill_detail_screen` for instant item-level verification.
- **Verification:** Widget navigation test verifies tap opens matching `bill_detail`.

### Phase 81: Customer Loyalty Points & DPDP Zero-Balance Erasure (~600+ LOC)
- **Files:** `lib/domain/loyalty/loyalty_calculator.dart`, `lib/data/repositories/khata_repository.dart`, `test/database/dpdp_erasure_test.dart`
- **Architecture & Implementation:**
  1. Add optional mobile-number loyalty points (earn on bill total, redeem in integer paise).
  2. Allow erasing/anonymizing customer PII (`name`, `phone`) only when `balance_paise == 0`, preserving anonymized financial totals.
- **Verification:** DB test blocks erasure when `balance_paise != 0` and succeeds when `0`.

---

## Stage 14: Voice V2, LAN Sync & Cart Crash Recovery (Phases 82–87)

### Phase 82: Voice Draft Undo & Edit Commands (*"hatao"*, *"kam karo"*) (~550+ LOC)
- **Files:** `lib/domain/voice/voice_command_parser.dart`, `lib/features/billing/voice_draft_sheet.dart`, `test/unit/voice_command_parser_test.dart`
- **Architecture & Implementation:**
  1. Parse removal/adjustment phrases (*"cheeni hatao"*, *"remove rice"*, *"do nahi ek kilo"*) against the staged voice draft card before confirmation.
- **Verification:** Unit/widget tests verify draft line removal and quantity replacement.

### Phase 83: Regional Unit Shortcuts (*dozen*, *pao*, *sava*, *dhai*) (~550+ LOC)
- **Files:** `lib/domain/voice/unit_normalizer.dart`, `test/unit/unit_normalizer_test.dart`
- **Architecture & Implementation:**
  1. Map regional spoken units (`dozen` = 12 pcs, `pao` = 250 g, `sava` = 1.25x, `dhai` = 2.5x) into canonical `piece`/`g`/`ml` quantities.
- **Verification:** Unit tests cover Hindi/English regional unit combinations.

### Phase 84: SQLite-Persisted Active & Parked Carts (Crash Recovery) (~600+ LOC)
- **Files:** `lib/data/database/tables/cart_tables.dart`, `lib/features/billing/cart_notifier.dart`, `test/database/cart_crash_recovery_test.dart`
- **Architecture & Implementation:**
  1. Persist active cart lines and `parked_carts` in SQLite so an OS process kill or battery drain mid-bill restores the exact cart and `SL` label locks on relaunch.
- **Verification:** DB/widget test simulates app restart mid-bill and verifies cart restoration.

### Phase 85: Customizable 12-Item Quick Grid & Spoken Price-Check (~550+ LOC)
- **Files:** `lib/features/billing/quick_items_bar.dart`, `lib/domain/voice/price_query_parser.dart`, `test/widget/quick_items_test.dart`
- **Architecture & Implementation:**
  1. Allow pinning up to 12 fast-moving unlabelled items to the Billing Quick-Item grid.
  2. Detect price-inquiry utterances (*"cheeni ka bhav kya hai"*) and speak back unit price via `flutter_tts` without mutating cart state.
- **Verification:** Unit/widget tests verify pinned order and non-mutating price-query intent.

### Phase 86: Voice Alias Auto-Suggest on Manual Correction (~500+ LOC)
- **Files:** `lib/features/billing/voice_draft_sheet.dart`, `lib/data/repositories/alias_repository.dart`, `test/widget/alias_autosuggest_test.dart`
- **Architecture & Implementation:**
  1. Track repeated manual corrections of an unrecognized spoken word to a catalog product and prompt once on the 2nd correction to save to `product_aliases`.
- **Verification:** Widget test verifies alias suggestion appears after 2nd correction.

### Phase 87: Optional LAN Multi-Counter Outbox Sync (`nsd` + WebSocket) (~700+ LOC)
- **Files:** `lib/data/database/tables/sync_outbox_table.dart`, `lib/services/sync/lan_sync_service.dart`, `test/unit/lan_sync_outbox_test.dart`
- **Architecture & Implementation:**
  1. Add a `sync_outbox` table with `UUIDv7` idempotency keys and delta-based stock/bill events.
  2. Discover peer counters on local Wi-Fi via `nsd` (mDNS) and sync over local HTTP/WebSocket with zero cloud dependency.
- **Verification:** Unit/integration tests verify idempotent delta sync between two local instances.

---

## Stage 15: Thermal Print Queue, HID Wedge & Daylight UI (Phases 88–93)

### Phase 88: Offline Thermal Print Queue & Raw Socket / BT Retry (~600+ LOC)
- **Files:** `lib/services/printer/print_queue_service.dart`, `lib/services/printer/raw_socket_printer.dart`, `lib/features/settings/printer_settings_screen.dart`, `test/unit/print_queue_test.dart`
- **Architecture & Implementation:**
  1. Queue failed Bluetooth/Wi-Fi ESC/POS print jobs locally with one-tap **Retry** so printer disconnects never block checkout.
  2. Support raw TCP socket printing (port 9100) for LAN/Wi-Fi thermal printers.
- **Verification:** Unit test with mocked printer verifies failed job queues and succeeds on retry.

### Phase 89: 58 mm / 80 mm ESC/POS Receipt & Barcode Batch Print (~550+ LOC)
- **Files:** `lib/services/printer/esc_pos_receipt_builder.dart`, `test/unit/esc_pos_receipt_test.dart`
- **Architecture & Implementation:**
  1. Support both 58 mm (32-char) and 80 mm (48-char) thermal receipt widths with shop header, itemized `₹` totals, split tender breakdown, and optional UPI QR.
- **Verification:** Byte-output unit tests verify column alignment for both widths.

### Phase 90: Hardware USB/BT HID Barcode Batch Scanner (~550+ LOC)
- **Files:** `lib/services/scanner/hid_batch_scanner.dart`, `lib/features/billing/widgets/batch_scan_banner.dart`, `test/unit/hid_batch_scanner_test.dart`
- **Architecture & Implementation:**
  1. Capture rapid keyboard-wedge HID scanner bursts, aggregate SKU counts in memory, and commit batch increments atomically.
- **Verification:** Unit test verifies 50-scan burst aggregates without dropping characters.

### Phase 91: High-Contrast Sunlight Theme & `>= 48 dp` Widget Linter (~550+ LOC)
- **Files:** `lib/app/theme_high_contrast.dart`, `test/helpers/touch_target_checker.dart`, `test/widget/touch_target_audit_test.dart`
- **Architecture & Implementation:**
  1. Add an optional high-contrast daylight theme (pure black/white/amber accents, thicker borders) for outdoor visibility.
  2. Build an automated widget test linter asserting all primary interactive controls measure `>= 48.0 × 48.0 dp`.
- **Verification:** CI runs `touch_target_audit_test.dart` and fails if any primary control is undersized.

### Phase 92: Regional Language Pack Expansion & Offline TTS Selection (~550+ LOC)
- **Files:** `lib/l10n/app_hi.arb`, `lib/l10n/app_mr.arb`, `lib/services/voice/tts_service.dart`, `test/unit/l10n_completeness_test.dart`
- **Architecture & Implementation:**
  1. Complete Hindi (`hi`) and add Marathi (`mr`) ARB translations, plus allow selecting installed offline Android TTS voices in Settings.
- **Verification:** `flutter gen-l10n` succeeds with zero missing keys.

### Phase 93: Icon Mode Guided Audio/Visual Onboarding Tour (~500+ LOC)
- **Files:** `lib/features/home/icon_mode_tour.dart`, `test/widget/icon_mode_tour_test.dart`
- **Architecture & Implementation:**
  1. Build a 3-step visual + `flutter_tts` audio walkthrough for new helpers using Icon Mode.
- **Verification:** Widget test verifies tour completes and persists `onboarding_seen` flag.

---

## Stage 16: Advanced QA, Fuzzing & V2.0 Release (Phases 94–100)

### Phase 94: 100-Phrase Noise-Injected Voice Regression Benchmark (~550+ LOC)
- **Files:** `test/voice/voice_benchmark_test.dart`, `test/fixtures/voice_phrases_v2.json`
- **Architecture & Implementation:**
  1. Build a 100-phrase Hindi/English/regional-unit regression suite covering `V1–V7`, undo commands, price queries, and noisy transcripts.
- **Verification:** CI asserts `>= 95%` exact parse accuracy on benchmark transcripts.

### Phase 95: SQLCipher Migration & 10,000-Bill Stress Benchmark (~550+ LOC)
- **Files:** `test/integration/upgrade_stress_test.dart`
- **Architecture & Implementation:**
  1. Stress-test V1 plaintext → V2 SQLCipher migration, backup v2 export/restore, and 10,000-bill / 10,000-product FTS5 query latency.
- **Verification:** All stress tests pass within target latency (`< 500 ms` dashboard/khata, `< 10 ms` FTS5).

### Phase 96: Parser & `#`-Fragment Decoder Fuzz Testing (~500+ LOC)
- **Files:** `test/unit/parser_fuzz_test.dart`
- **Architecture & Implementation:**
  1. Fuzz `PaiseFormatter.parseInput`, voice phrase parsers, barcode prefix decoders, and `#`-fragment decoders with 10,000+ malformed/unicode/extreme inputs.
- **Verification:** Zero unhandled exceptions across all generated inputs.

### Phase 97: Split-ABI APK Size & Low-RAM Cold-Start Profiling (~500+ LOC)
- **Files:** `docs/04_TST_Testing_Strategy.md`, `.github/workflows/release_check.yml`
- **Architecture & Implementation:**
  1. Profile split-ABI APK size and cold-start latency on 2–3 GB RAM Android hardware, ensuring Argon2id + SQLCipher init stays responsive.
- **Verification:** Release workflow logs APK size and passes size budget check.

### Phase 98: Automated CI Security Audit & AGPL-3.0 License Gate (~500+ LOC)
- **Files:** `.github/workflows/security_gate.yml`, `tool/license_audit.dart`
- **Architecture & Implementation:**
  1. Automate `flutter pub outdated`, AGPL-3.0 dependency license compatibility checks, and secret-scanning (`gitleaks` / regex) on every PR.
- **Verification:** CI security gate passes with zero high-severity findings.

### Phase 99: Extended V2.0 Shop Pilot & Field Telemetry (~500+ LOC)
- **Files:** `CHANGELOG.md`, `docs/05_RPM_Project_Roadmap_Sprint_Plan.md`
- **Architecture & Implementation:**
  1. Deploy V2.0 release candidate to pilot shops; validate SQLCipher migration, thermal print queue, and WhatsApp khata reminders in real rush-hour use.
- **Verification:** Pilot feedback logged and all critical/high issues resolved.

### Phase 100: Version 2.0 Signed Release & Public Security Advisory (~500+ LOC)
- **Files:** `CHANGELOG.md`, `SECURITY.md`, `README.md`
- **Architecture & Implementation:**
  1. Tag `v2.0.0`, publish signed split-ABI APKs, SHA-256 checksums, and updated documentation.
- **Verification:** Clean tag build passes full `flutter test`, `flutter analyze`, and release checklist.
