# BillBench — Offline Retail OS, Native Voice Runtime & Multi-Branch Plan (Phases 151–200)

> **Scope:** Continuation of [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) (Phases 1–55), [IMPLEMENTATION_PLAN_2.md](IMPLEMENTATION_PLAN_2.md) (Phases 56–100), and [IMPLEMENTATION_PLAN_3.md](IMPLEMENTATION_PLAN_3.md) (Phases 101–150).
> **Mandatory Rule:** Every phase in **Phases 151–200** is a **1,000+ LOC** full-stack vertical slice (Drift schema/migrations, integer-paise domain engine, native Kotlin/device bridges, offline UI screens, and comprehensive unit/widget/integration tests).
>
> **Authoritative Specs:** [README.md](../README.md) • [PRD](01_PRD_Product_Requirements_Document.md) • [SRS](02_SRS_Software_Requirements_Specification.md) • [ADD](03_ADD_Architecture_Design_Document.md) • [TST](04_TST_Testing_Strategy.md) • [ADRs](06_ADR_Architecture_Decision_Records.md) • [SECURITY.md](../SECURITY.md)

---

## Stage Overview (Phases 151–200 across 7 Stages — 1,000+ LOC / Phase)

| Stage | Phases | Production Scope (Mandatory 1,000+ LOC / Phase) |
| :--- | :--- | :--- |
| **24. Native Android STT/VAD Runtime, Audio DSP & Offline Speech** | Phases 151–157 | Kotlin `AudioRecord` PCM channel, SHA-256 verified Sherpa-ONNX packs, regional lexicons, voice edits/returns |
| **25. Kirana Batch Lots, FEFO Expiry & Smart Reorder Engine** | Phases 158–164 | Lot/MRP tracking (`schema v19`), FEFO allocation, pre-expiry markdowns, cycle counts, supplier PO PDFs |
| **26. Loyalty Wallet, Risk Scoring, UPI Matching & Pre-Orders** | Phases 165–171 | Integer loyalty points (`schema v20`), credit risk guard, morning order parser, UTR bank matching, bottle deposits |
| **27. Multi-Branch Ledger Consolidation & Air-Gapped Sync** | Phases 172–178 | Branch namespaces (`schema v21`), hub-spoke sync, stock transfer vouchers, owner consolidated dashboard, `.bbbnd` |
| **28. Zero-Friction Android UX, Raster Thermal Print & OCR** | Phases 179–185 | Android SAF pickers, raster Devanagari ESC/POS renderer, label calibration, invoice table OCR, kiosk cashier lock |
| **29. Compliance, DPDP Lifecycle, Signing & Recovery Tooling** | Phases 186–192 | GST B2B/B2C export, DPDP erasure/consent export, CI release keystore verification, `.bbinc` differential backups |
| **30. Extreme Low-RAM Scale, Burn-In QA & V1.0.2 General Availability** | Phases 193–200 | API 24 / 2 GB RAM budget, 250k-bill FTS5 search, responsive layout matrix, 72h burn-in, 25-shop pilot, `v1.0.2` |

---

## Stage 24: Native Android STT/VAD Runtime, Audio DSP & Offline Speech (Phases 151–157)

### Phase 151: Native Kotlin `AudioRecord` PCM Capture & `billbench/audio_pcm` Bridge (~1,100+ LOC)
- **Files:** `android/app/src/main/kotlin/io/github/erebash/billbench/audio/AudioPcmBridge.kt`, `android/app/src/main/kotlin/io/github/erebash/billbench/MainActivity.kt`, `lib/services/voice/native_audio_probe.dart`, `test/unit/audio_pcm_bridge_test.dart`
- **Coding Tasks:**
  1. Implement native Android `AudioRecord` streaming at `16 kHz` mono PCM (`Float32` frames) over `billbench/audio_pcm` and `billbench/audio_pcm_stream` strictly in RAM with `0` disk writes.
  2. Enforce runtime `RECORD_AUDIO` permission checks, automatic background teardown on `onPause()`, and ring-buffer overrun counters.
  3. Wire frame validation and fallback status reporting cleanly into `VadStreamController` and `OnDeviceSttEngine`.
- **Verification:** Unit & channel tests verify PCM chunk framing, permission denial mapping, and clean zeroing on stop/pause.

### Phase 152: Bundled & Downloadable Sherpa-ONNX Streaming Model Manager (~1,200+ LOC)
- **Files:** `lib/services/voice/sherpa_model_manager.dart`, `lib/services/voice/sherpa_model_manifest.dart`, `lib/features/settings/offline_voice_models_screen.dart`, `test/unit/sherpa_model_manager_test.dart`
- **Coding Tasks:**
  1. Implement atomic model-pack installer verifying exact SHA-256 digests (`encoder.onnx`, `decoder.onnx`, `joiner.onnx`, `tokens.txt`) before activating `OnDeviceSttEngine`.
  2. Build `OfflineVoiceModelsScreen` showing installed Hindi/English packs, storage footprint, and explicit delete/re-verify controls.
  3. Support zero-downtime switching between bundled on-device inference and OS `RecognitionService` fallback.
- **Verification:** Unit & widget tests assert corrupted model checksums are rejected without leaving partial model directories.

### Phase 153: Multi-Accent Hinglish, Marathi, Tamil & Telugu Lexicon Pack (~1,100+ LOC)
- **Files:** `lib/domain/voice/regional_lexicons.dart`, `lib/domain/voice/phonetic_matcher.dart`, `test/unit/regional_lexicon_test.dart`
- **Coding Tasks:**
  1. Expand regional unit, fraction, and common kirana staple mappings across Hindi, Marathi, Tamil, Telugu, and Romanized Hinglish transliterations.
  2. Tune phonetic edit-distance scoring with store-frequency weighting so common store items break phonetic ties deterministically.
- **Verification:** Unit tests achieve `>= 98%` exact resolution across 300+ regional phonetic variant fixtures.

### Phase 154: On-Device Spoken Quantity Confirmation & Barge-In TTS Controller (~1,000+ LOC)
- **Files:** `lib/services/voice/barge_in_voice_coordinator.dart`, `lib/services/voice/counter_tts_service.dart`, `test/unit/barge_in_coordinator_test.dart`
- **Coding Tasks:**
  1. Pause TTS audio prompts automatically during active VAD speech onset so counter speakers never trigger self-echo loops.
  2. Resume or queue post-confirmation price readouts deterministically once mic capture stops.
- **Verification:** Unit tests verify mutual exclusion between mic recording and TTS playback across rapid barge-in bursts.

### Phase 155: Real-Time Noise Floor Calibration & Counter Mic Diagnostics UI (~1,000+ LOC)
- **Files:** `lib/domain/voice/noise_floor_calibrator.dart`, `lib/features/settings/voice_diagnostics_screen.dart`, `test/widget/voice_diagnostics_test.dart`
- **Coding Tasks:**
  1. Measure 3-second ambient shop floor RMS/SNR baseline (street traffic, ceiling fans) and persist calibrated VAD thresholds locally.
  2. Render live waveform/SNR meter and OS vs Offline STT health diagnostics in Settings.
- **Verification:** Widget & unit tests verify calibrated thresholds reduce false triggers under synthetic fan-noise fixtures.

### Phase 156: Offline Intent Classifier for Voice Returns, Edits & Held Carts (~1,100+ LOC)
- **Files:** `lib/domain/voice/voice_command_parser.dart`, `lib/domain/voice/voice_cart_macro_engine.dart`, `test/unit/voice_cart_macro_test.dart`
- **Coding Tasks:**
  1. Parse voice commands for holding current cart (*"hold bill"*), recalling named parked carts, removing lines, and opening credit return lookup.
  2. Gate destructive or monetary commands cleanly behind explicit visual draft confirmation.
- **Verification:** Unit tests verify zero false cart mutations on ambiguous spoken command phrases.

### Phase 157: Native Android Audio & Offline Speech Regression Suite (~1,000+ LOC)
- **Files:** `test/voice/native_audio_pipeline_test.dart`, `test/fixtures/voice_phrases_v4.json`
- **Coding Tasks:**
  1. Exercise end-to-end audio-frame -> denoiser -> VAD -> decoder -> NLU -> `VoiceDraftSheet` staging under simulated packet loss and locale changes.
- **Verification:** 100% pass across 600+ scripted utterances and zero leaked PCM buffers in RAM.

---

## Stage 25: Kirana Batch Lots, FEFO Expiry & Smart Reorder Engine (Phases 158–164)

### Phase 158: Batch/Lot & MRP Tracking Schema Extensions (`schema v19`) (~1,100+ LOC)
- **Files:** `lib/data/database/tables/batch_tables.dart`, `lib/data/database/migrations.dart`, `lib/data/repositories/batch_repository.dart`, `test/database/batch_migration_test.dart`
- **Coding Tasks:**
  1. Add `product_batches` and `batch_allocations` tables (`batch_no`, `mrp_paise`, `cost_paise`, `qty_remaining`, `expiry_date`, `purchase_entry_id`) with forward-only `v18 -> v19` migration.
  2. Backfill opening unbatched stock safely so existing inventory sums conserve 100%.
- **Verification:** Migration and repository tests enforce `SUM(batch.qty_remaining) == product.stock_qty`.

### Phase 159: FEFO (First-Expired-First-Out) Automated Batch Allocation Engine (~1,000+ LOC)
- **Files:** `lib/domain/inventory/fefo_allocator.dart`, `lib/data/repositories/bill_repository.dart`, `test/unit/fefo_allocator_test.dart`
- **Coding Tasks:**
  1. Allocate sold quantities deterministically across earliest-expiring active batches inside `BillRepository.saveBill`, with support for explicit batch override at checkout.
  2. Reverse exact `batch_allocations` cleanly on bill cancellation or sales return.
- **Verification:** Unit & DB tests assert exact FIFO/FEFO order and atomic batch restoration on return/cancel.

### Phase 160: Expiry Markdown Schemes & Pre-Expiry Clearance Alerts (~1,000+ LOC)
- **Files:** `lib/domain/inventory/expiry_markdown_planner.dart`, `lib/features/products/expiry_clearance_screen.dart`, `test/widget/expiry_clearance_test.dart`
- **Coding Tasks:**
  1. Flag batches within configurable 7/15/30-day expiry windows and propose integer-paise markdown percentages respecting margin floor rules.
  2. Support one-tap clearance shelf-label printing from the alert queue.
- **Verification:** Widget & unit tests verify clearance discounts never produce negative unit prices or float rounding.

### Phase 161: Weighted Moving-Average Velocity & Smart Reorder Forecasting (~1,100+ LOC)
- **Files:** `lib/domain/inventory/reorder_forecaster.dart`, `lib/features/reports/reorder_planner_screen.dart`, `test/unit/reorder_forecaster_test.dart`
- **Coding Tasks:**
  1. Compute integer-scaled daily sales velocity excluding anomalous stockout days and estimate days-of-cover per SKU.
  2. Group suggested order quantities by primary supplier and budget ceiling.
- **Verification:** Unit tests verify deterministic reorder quantities across seasonal bursts and zero-sales edge cases.

### Phase 162: Cycle-Count Physical Stock Audit & Variance Reconciliation UI (~1,100+ LOC)
- **Files:** `lib/data/database/tables/stock_audit_tables.dart`, `lib/data/repositories/stock_audit_repository.dart`, `lib/features/products/cycle_count_screen.dart`, `test/database/cycle_count_test.dart`
- **Coding Tasks:**
  1. Support blind aisle/category cycle counts with barcode scan increments, scale-read weights, and PIN-approved shrinkage adjustment postings.
- **Verification:** DB test verifies variance adjustments append balanced `stock_movements` and P&L loss entries.

### Phase 163: One-Tap Supplier Restock PO PDF & Printable Order Sheet (~1,000+ LOC)
- **Files:** `lib/services/printer/purchase_order_pdf_service.dart`, `lib/features/products/po_preview_sheet.dart`, `test/unit/purchase_order_pdf_test.dart`
- **Coding Tasks:**
  1. Generate clean bilingual English/Hindi supplier purchase orders with SKU, pack unit, last cost `₹`, and requested qty as A4 PDF or 80mm thermal slip.
- **Verification:** Unit tests validate PDF byte generation and exact integer line totals.

### Phase 164: Batch Inventory Conservation & FEFO Property Test Suite (~1,000+ LOC)
- **Files:** `test/unit/fefo_property_test.dart`
- **Coding Tasks:**
  1. Run 3,000+ randomized purchase, FEFO sale, cancel, write-off, and cycle-count sequences asserting zero batch/stock divergence.
- **Verification:** 100% invariant compliance across all property runs.

---

## Stage 26: Loyalty Wallet, Credit Scoring, UPI Matching & Pre-Orders (Phases 165–171)

### Phase 165: Integer-Points Loyalty Wallet & Store-Credit Ledger (`schema v20`) (~1,100+ LOC)
- **Files:** `lib/data/database/tables/loyalty_tables.dart`, `lib/domain/pricing/loyalty_calculator.dart`, `lib/data/repositories/loyalty_repository.dart`, `test/database/loyalty_ledger_test.dart`
- **Coding Tasks:**
  1. Track append-only integer loyalty points (`1 point = exact N paise`), configurable earning thresholds, expiry, and atomic redemption at checkout (`v19 -> v20`).
- **Verification:** DB tests verify points balance strictly equals `SUM(loyalty_entries.signed_points)` across voids and returns.

### Phase 166: Khata Risk Scoring, Soft/Hard Limit Override & Recovery Reminders (~1,000+ LOC)
- **Files:** `lib/domain/accounting/khata_risk_scorer.dart`, `lib/features/khata/khata_aging_screen.dart`, `test/unit/khata_risk_scorer_test.dart`
- **Coding Tasks:**
  1. Compute deterministic days-past-due aging buckets and repayment regularity scores per customer without cloud scoring.
  2. Enforce Manager PIN override when extending credit past risk/limit thresholds and generate polite Hindi/English payment reminder slips.
- **Verification:** Unit & widget tests assert override gating and exact aging bucket totals.

### Phase 167: Morning Order Intake Parser & Neighborhood Packing Queue (~1,100+ LOC)
- **Files:** `lib/domain/voice/order_list_parser.dart`, `lib/data/repositories/preorder_repository.dart`, `lib/features/billing/preorder_queue_screen.dart`, `test/widget/preorder_queue_test.dart`
- **Coding Tasks:**
  1. Parse pasted text/voice household grocery lists into editable pre-order packing cards, track pack completion, and convert directly into a checkout bill.
- **Verification:** Widget & repository tests verify no stock deduction occurs until pre-order converts to finalized checkout.

### Phase 168: UPI Transaction Reference & Bank Settlement Matching Book (~1,100+ LOC)
- **Files:** `lib/data/database/tables/upi_reconcile_tables.dart`, `lib/features/reports/upi_reconciliation_screen.dart`, `test/database/upi_reconciliation_test.dart`
- **Coding Tasks:**
  1. Capture optional 12-digit UTR / reference codes on UPI receipts and reconcile daily total UPI collections against shopkeeper bank statement entries.
- **Verification:** DB test verifies matched vs unsettled UPI paise totals balance exactly with `payments`.

### Phase 169: Container / Bottle Deposit & Exchange Return Tracking (~1,000+ LOC)
- **Files:** `lib/domain/inventory/deposit_ledger.dart`, `lib/features/khata/container_deposits_sheet.dart`, `test/unit/deposit_ledger_test.dart`
- **Coding Tasks:**
  1. Track returnable crates, milk bottles, and oil cans with refundable security deposits billed and refunded cleanly in integer paise.
- **Verification:** Unit tests verify deposit liabilities reconcile cleanly on partial container returns.

### Phase 170: Monthly Family Khata Consolidated Statement PDF Generator (~1,000+ LOC)
- **Files:** `lib/services/printer/monthly_khata_statement_pdf.dart`, `test/unit/monthly_khata_pdf_test.dart`
- **Coding Tasks:**
  1. Generate itemized monthly household passbook PDFs listing opening balance, dated bill summaries, payments, returns, and closing due.
- **Verification:** Unit tests verify opening + debits - credits == closing across 12-month fixtures.

### Phase 171: Customer Credit & Loyalty Accounting Parity Test Suite (~1,000+ LOC)
- **Files:** `test/unit/credit_loyalty_parity_test.dart`
- **Coding Tasks:**
  1. Verify joint Cash + UPI + Khata + Loyalty + Deposit bills balance `0` paise variance across `AccountingInvariantVerifier`.
- **Verification:** 100% pass across all composite payment scenarios.

---

## Stage 27: Multi-Branch Ledger Consolidation & Air-Gapped Sync (Phases 172–178)

### Phase 172: Store-ID & Branch Registry + CRDT Namespace Partitioning (`schema v21`) (~1,100+ LOC)
- **Files:** `lib/data/database/tables/branch_tables.dart`, `lib/domain/sync/branch_namespace.dart`, `lib/data/database/migrations.dart`, `test/database/branch_migration_test.dart`
- **Coding Tasks:**
  1. Add `branches` and branch-scoped `node_id` metadata (`v20 -> v21`) so multi-shop owners separate per-branch stock/cash while sharing global catalog IDs.
- **Verification:** Migration tests confirm existing single-store data cleanly defaults to `branch_id = 1`.

### Phase 173: Hub-and-Spoke Encrypted Branch Delta Aggregator (~1,200+ LOC)
- **Files:** `lib/services/sync/branch_hub_aggregator.dart`, `lib/services/sync/delta_packet_codec.dart`, `test/integration/branch_hub_sync_test.dart`
- **Coding Tasks:**
  1. Sync branch counters into an owner tablet/phone hub over mutual-TLS Wi-Fi with per-branch HLC cursors and idempotent delta replay.
- **Verification:** Integration test syncs 2 branches concurrently into 1 owner hub with zero duplicate ledger entries.

### Phase 174: Inter-Branch Stock Transfer Vouchers & In-Transit Inventory States (~1,100+ LOC)
- **Files:** `lib/data/repositories/stock_transfer_repository.dart`, `lib/features/products/stock_transfer_screen.dart`, `test/database/stock_transfer_test.dart`
- **Coding Tasks:**
  1. Issue two-phase `dispatched` -> `received` transfer vouchers moving integer stock between branches while keeping conservation provable.
- **Verification:** DB test guarantees `source.qty + in_transit.qty + dest.qty` remains constant across partial/cancelled receipts.

### Phase 175: Consolidated Owner Multi-Branch Dashboard & Comparison UI (~1,100+ LOC)
- **Files:** `lib/domain/reports/consolidated_branch_metrics.dart`, `lib/features/reports/multi_branch_dashboard_screen.dart`, `test/widget/multi_branch_dashboard_test.dart`
- **Coding Tasks:**
  1. Render side-by-side daily sales, gross margin, cash variance, and low-stock counts across all synced branches offline.
- **Verification:** Widget & unit tests verify exact cross-branch paise summation.

### Phase 176: Branch-Level Catalog Lock & Centralized Price Push Policy (~1,000+ LOC)
- **Files:** `lib/domain/sync/catalog_authority_policy.dart`, `lib/features/settings/branch_governance_screen.dart`, `test/unit/catalog_authority_test.dart`
- **Coding Tasks:**
  1. Enforce head-branch authority for MRP/selling prices while optionally permitting local branch stock adjustments.
- **Verification:** Unit tests verify unauthorized branch price overrides are quarantined cleanly for owner review.

### Phase 177: Air-Gapped Encrypted Transfer Bundle (`.bbbnd`) Over Bluetooth/USB (~1,000+ LOC)
- **Files:** `lib/services/backup/offline_delta_bundle_service.dart`, `lib/features/settings/offline_bundle_sync_screen.dart`, `test/database/offline_bundle_sync_test.dart`
- **Coding Tasks:**
  1. Export password/key-encrypted incremental `.bbbnd` delta files transferable via share sheet/OTG pen drive when shops lack shared Wi-Fi.
- **Verification:** DB test verifies tampered or replayed `.bbbnd` bundles are rejected safely.

### Phase 178: 5-Node Multi-Branch Convergence & Stock-Transfer Chaos Suite (~1,000+ LOC)
- **Files:** `test/integration/multi_branch_chaos_test.dart`
- **Coding Tasks:**
  1. Simulate 5 nodes across 2 branches exchanging mixed LAN deltas, `.bbbnd` bundles, and stock transfers out of order.
- **Verification:** All 5 nodes converge identically with zero ledger or stock variance.

---

## Stage 28: Zero-Friction Android UX, Raster Thermal Print & OCR (Phases 179–185)

### Phase 179: Native Android SAF Document/Media Pickers & Share Intents (~1,000+ LOC)
- **Files:** `android/app/src/main/kotlin/io/github/erebash/billbench/FilePickerBridge.kt`, `lib/services/platform/native_file_picker.dart`, `test/unit/native_file_picker_test.dart`
- **Coding Tasks:**
  1. Standardize all photo, `.bbbak` restore, `.bbbnd`, and `.csv` upload/export flows on Android `ACTION_OPEN_DOCUMENT` / SAF with zero storage permission prompts and desktop fallbacks.
- **Verification:** Kotlin compilation & method-channel unit tests verify MIME routing, byte limits, and cancel behavior.

### Phase 180: Printer Capability Probe, Bitmap Logo Dithering & Raster ESC/POS (~1,200+ LOC)
- **Files:** `lib/services/printer/escpos_raster_encoder.dart`, `lib/services/printer/floyd_steinberg_dither.dart`, `test/unit/escpos_raster_test.dart`
- **Coding Tasks:**
  1. Rasterize Devanagari Hindi text, shop logos, and UPI QRs using pure-Dart bitmap Floyd-Steinberg dithering (`GS v 0`) for cheap thermal printers lacking Hindi codepages.
- **Verification:** Unit tests validate exact `GS v 0` packet headers and 58mm (`384 px`) / 80mm (`576 px`) line widths.

### Phase 181: Label Calibration Wizard (Margins, DPI & Roll Offsets) (~1,000+ LOC)
- **Files:** `lib/domain/labels/label_calibration_config.dart`, `lib/features/labels/label_calibration_screen.dart`, `test/widget/label_calibration_test.dart`
- **Coding Tasks:**
  1. Provide visual millimeter nudge controls (`X`/`Y` offset, darkness, tear-off feed) for `50×25 mm`, `38×25 mm`, and A4 `3×8` sticker sheets.
- **Verification:** Widget & PDF tests assert calibrated offsets shift rendered coordinates accurately.

### Phase 182: On-Device Supplier Invoice Table OCR & Purchase Staging (~1,200+ LOC)
- **Files:** `lib/domain/inventory/invoice_ocr_parser.dart`, `lib/features/products/invoice_scan_screen.dart`, `test/unit/invoice_ocr_parser_test.dart`
- **Coding Tasks:**
  1. Parse photographed wholesaler bills into editable `PurchaseEntry` / `VendorLedgerEntry` draft rows matching catalog barcodes and fuzzy item names.
- **Verification:** Unit tests verify accurate integer-paise line math checks flagging OCR quantity/rate mismatches.

### Phase 183: Continuous Barcode Batch-Receive Mode with Cost Guard (~1,000+ LOC)
- **Files:** `lib/features/products/batch_receive_screen.dart`, `test/widget/batch_receive_test.dart`
- **Coding Tasks:**
  1. Support rapid camera or HID wedge scanning during truck unloading with running invoice total comparison and high-cost jump alerts.
- **Verification:** Widget & DB tests verify batched stock-in commits atomically inside one supplier ledger transaction.

### Phase 184: Kiosk Counter Lock Mode & < 1.5s Cashier PIN Switcher (~1,000+ LOC)
- **Files:** `lib/features/settings/counter_kiosk_guard.dart`, `lib/features/billing/widgets/quick_staff_switch_dialog.dart`, `test/widget/quick_staff_switch_test.dart`
- **Coding Tasks:**
  1. Let cashiers switch active staff profile mid-shift via quick PIN without dropping active/parked carts, logging every handover cleanly.
- **Verification:** Widget test verifies active cart state survives cashier handoff and audit event is hash-chained.

### Phase 185: Hardware Raster, SAF Picker & Printer Fault Regression Suite (~1,000+ LOC)
- **Files:** `test/hardware/v4_hardware_ux_regression_test.dart`
- **Coding Tasks:**
  1. Verify rasterized Hindi receipts, SAF pickers, and print-queue retry survival across Bluetooth disconnect/reconnect cycles.
- **Verification:** 100% pass across all simulated hardware fault & UX recovery checks.

---

## Stage 29: Compliance, DPDP Lifecycle, Signing & Recovery Tooling (Phases 186–192)

### Phase 186: GST Invoice Compliance Formats (B2C Simplified & B2B GSTIN Validation) (~1,100+ LOC)
- **Files:** `lib/domain/accounting/gstin_validator.dart`, `lib/services/printer/gst_tax_invoice_pdf.dart`, `test/unit/gstin_validator_test.dart`
- **Coding Tasks:**
  1. Validate 15-character GSTIN checksum, intra/inter-state CGST+SGST vs IGST splits strictly in integer paise, and print optional GST tax invoices.
- **Verification:** Unit tests assert exact checksum validation and 0-paise tax-line rounding parity.

### Phase 187: DPDP 2025 Customer Erasure, Pseudonymization & Consent Exporter (~1,100+ LOC)
- **Files:** `lib/services/security/dpdp_privacy_service.dart`, `lib/features/khata/dpdp_customer_controls_sheet.dart`, `test/database/dpdp_privacy_test.dart`
- **Coding Tasks:**
  1. Anonymize customer PII (name/phone) upon verified request without breaking historical `khata_entries`, `bills`, or accounting sums, and export readable data/consent summaries.
- **Verification:** DB test verifies accounting trial balance remains `0` drift after customer PII erasure.

### Phase 188: Release Keystore Signing Pipeline & APK Signature Verifier (~1,000+ LOC)
- **Files:** `tool/apk_signature_audit.dart`, `docs/RELEASE_SIGNING.md`, `.github/workflows/release_v3.yml`, `test/unit/release_signing_audit_test.dart`
- **Coding Tasks:**
  1. Verify APKs built in CI are v2/v3 release-signed (fail tag builds if falling back to Android debug key) and document keystore rotation safeguards.
- **Verification:** Unit & CLI audit tests distinguish debug vs release certificates deterministically.

### Phase 189: Differential Encrypted Incremental Backup (`.bbinc`) & PITR (~1,100+ LOC)
- **Files:** `lib/services/backup/incremental_backup_service.dart`, `test/database/incremental_backup_test.dart`
- **Coding Tasks:**
  1. Export compact Argon2id/AES-256-GCM `.bbinc` deltas anchored to full `.bbbak` base snapshots for fast daily counter backup over slow storage.
- **Verification:** DB test replays full + 7 daily `.bbinc` deltas cleanly to exact bit-for-bit ledger parity.

### Phase 190: Database Vacuum, Index Bloat Monitor & Emergency Salvage Tool (~1,100+ LOC)
- **Files:** `lib/data/database/db_salvage_service.dart`, `lib/features/settings/db_maintenance_screen.dart`, `test/database/db_salvage_test.dart`
- **Coding Tasks:**
  1. Monitor WAL size, run safe `PRAGMA wal_checkpoint(TRUNCATE)` / `VACUUM` under low-storage guards, and salvage intact financial rows from damaged SQLite copies.
- **Verification:** DB test recovers valid bills, products, and khata entries from intentionally faulted fixtures.

### Phase 191: Schema v18–v21 Forward/Rollback Migration Matrix Tests (~1,000+ LOC)
- **Files:** `test/database/migration_v4_matrix_test.dart`
- **Coding Tasks:**
  1. Extend automated upgrade/rollback testing across `v1..v21` covering batch lots, loyalty points, branches, and mid-step crash rollback.
- **Verification:** 100% row count and paise conservation across every upgrade hop.

### Phase 192: Full Security, Static Analysis, License & Privacy Compliance Gate (~1,000+ LOC)
- **Files:** `tool/security_compliance_gate.dart`, `.github/workflows/security_gate.yml`, `test/security/privacy_boundary_test.dart`
- **Coding Tasks:**
  1. Automate static checks banning plaintext secrets, unapproved permissions, floating-point money types, and cloud analytics SDKs across Dart & Kotlin.
- **Verification:** Gate passes with zero violations across the entire repository.

---

## Stage 30: Low-End Device Performance, Burn-In QA & V1.0.2 General Availability (Phases 193–200)

### Phase 193: 2 GB RAM / Android 7 (API 24) Memory Ceiling & Frame Profiler (~1,000+ LOC)
- **Files:** `tool/low_ram_benchmark.dart`, `lib/core/telemetry/frame_budget_probe.dart`, `test/integration/memory_ceiling_test.dart`
- **Coding Tasks:**
  1. Profile image thumbnail cache, isolate pools, and scrollable lists under tight heap/2 GB device limits ensuring zero OOMs and `< 16 ms` p95 frame time.
- **Verification:** Integration & benchmark checks stay strictly under peak RAM and cold-start targets.

### Phase 194: 250,000-Bill SQLite FTS5 Search & Instant Reporting Cache (~1,200+ LOC)
- **Files:** `lib/data/database/tables/fts_search_tables.dart`, `lib/data/repositories/fts_search_repository.dart`, `test/database/fts5_scale_test.dart`
- **Coding Tasks:**
  1. Index bills, products, aliases, and customer khata notes via SQLite `FTS5` triggers + summary materialized caches for instant search & yearly reports.
- **Verification:** Scale test executes prefix search & yearly P&L over 250,000 rows in `< 30 ms`.

### Phase 195: Automated UI Screenshot & Localized Overflow Matrix (`en`/`hi`, `320dp`–`1280dp`) (~1,000+ LOC)
- **Files:** `test/widget/responsive_overflow_matrix_test.dart`
- **Coding Tasks:**
  1. Render every major screen across `en`/`hi`, Standard/Icon modes, and `320×568`, `360×800`, and `800×1280` viewports asserting zero `RenderFlex` overflow errors.
- **Verification:** 100% clean layout sweep across all screen/locale combinations.

### Phase 196: End-to-End Integration Walkthroughs (Onboarding → Billing → Returns → FY Close) (~1,100+ LOC)
- **Files:** `test/integration/full_store_lifecycle_e2e_test.dart`
- **Coding Tasks:**
  1. Run a single-store multi-day simulated lifecycle exercising setup, catalog, labels, voice, split checkout, returns, expenses, backups, and FY close.
- **Verification:** End-to-end assertions verify `0` paise trial-balance discrepancy and verified audit hash chain.

### Phase 197: Offline Web Receipt Viewer v2 (Taxes, Loyalty & Integrity Hash) (~1,000+ LOC)
- **Files:** `web_bill/app.js`, `web_bill/styles.css`, `web_bill/test_web_bill.mjs`, `lib/domain/receipt/web_receipt_codec.dart`
- **Coding Tasks:**
  1. Upgrade zero-server `#`-fragment bill payload to display optional GST breakup, loyalty points earned/redeemed, and client-side receipt hash badge cleanly on mobile browsers.
- **Verification:** Node `test_web_bill.mjs` & Dart codec tests assert backwards compatibility with V1 receipt links.

### Phase 198: 72-Hour Continuous Billing Burn-In & Memory-Leak Endurance Harness (~1,000+ LOC)
- **Files:** `test/integration/endurance_burnin_test.dart`, `tool/endurance_report.dart`
- **Coding Tasks:**
  1. Run 50,000 simulated bill/print/sync/backup cycles verifying bounded SQLite WAL growth, stable Dart heap, and zero file-descriptor leaks.
- **Verification:** Endurance harness passes with flat memory curve and passing `PRAGMA integrity_check`.

### Phase 199: 25-Shop V1.0.2 Field Pilot, Shopkeeper Usability Audit & Defect Zeroing (~1,000+ LOC)
- **Files:** `docs/05_RPM_Project_Roadmap_Sprint_Plan.md`, `CHANGELOG.md`
- **Coding Tasks:**
  1. Conduct 25-shop offline pilot across diverse kirana, dairy, and general stores verifying native voice, FEFO batching, raster thermal printing, and SAF restore.
- **Verification:** All blocker/critical usability and crash issues resolved and regression-tested.

### Phase 200: Version 1.0.2 Signed Universal + Split-ABI Release & Archive Sign-Off (~1,000+ LOC)
- **Files:** `CHANGELOG.md`, `SECURITY.md`, `README.md`, `docs/RELEASE_NOTES.md`, `tool/release_1_0_2_readiness_audit.dart`
- **Coding Tasks:**
  1. Execute full release audit gate, publish signed reproducible `v1.0.2` split-ABI + universal APKs, CycloneDX SBOM, and finalized user docs.
- **Verification:** Clean tag build passes full `flutter test`, `flutter analyze`, security/license/signature audits, and GitHub Release verification.
