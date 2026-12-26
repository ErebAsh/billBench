# BillBench — Enterprise-Grade Offline POS & Multi-Store Plan (Phases 101–150)

> **Scope:** Continuation of [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) (Phases 1–55) and [IMPLEMENTATION_PLAN_2.md](IMPLEMENTATION_PLAN_2.md) (Phases 56–100).
> **Mandatory Rule:** Every phase in **Phases 101–150** is a **1,000+ LOC** full-stack vertical slice (Drift schema/migrations, integer-paise domain engine, device/network services, UI screens, and comprehensive unit/widget/integration tests).
>
> **Authoritative Specs:** [README.md](README.md) • [PRD](docs/01_PRD_Product_Requirements_Document.md) • [SRS](docs/02_SRS_Software_Requirements_Specification.md) • [ADD](docs/03_ADD_Architecture_Design_Document.md) • [TST](docs/04_TST_Testing_Strategy.md) • [ADRs](docs/06_ADR_Architecture_Decision_Records.md) • [SECURITY.md](SECURITY.md)

---

## Stage Overview (Phases 101–150 across 7 Stages — 1,000+ LOC / Phase)

| Stage | Phases | Production Scope (Mandatory 1,000+ LOC / Phase) |
| :--- | :--- | :--- |
| **17. Multi-Counter Mesh, CRDTs & Conflict Resolution** | Phases 101–107 | Hybrid Logical Clocks, CRDT inventory/khata merge, peer discovery, encrypted LAN TLS, offline conflict UI |
| **18. Weighing Scale BLE/USB, Label Designer & Cash Drawer** | Phases 108–114 | BLE/Serial weighing scale protocol, visual drag-drop label designer, ESC/POS cash drawer & pole display |
| **19. Advanced Pricing, Combos, Schemes & Returns** | Phases 115–121 | Tiered wholesale/retail pricing, BOGO/combo rules, partial/full sales returns, credit notes, round-off ledger |
| **20. Staff Roles, Shift Handover & Cash Audit** | Phases 122–128 | Multi-cashier RBAC, shift open/close blind cash count, void/discount approval PINs, tamper-evident audit log |
| **21. Offline Accounting, Expenses & P&L Engine** | Phases 129–135 | Double-entry cash/bank book, shop expense categories, vendor payable aging, daily/monthly P&L & cashflow |
| **22. Voice V3 (NLU, Multi-Lingual & Continuous Cart)** | Phases 136–142 | Streaming VAD continuous billing, Hinglish/Marathi/Tamil/Telugu NLU, fuzzy phonetics, voice-driven khata lookup |
| **23. Extreme Scale, Accessibility & V3.0 Release** | Phases 143–150 | 100k-bill pagination, isolate worker pool, WCAG AAA screen-reader mode, chaos/fault injection, V3.0 release |

---

## Stage 17: Multi-Counter Mesh, CRDTs & Conflict Resolution (Phases 101–107)

### Phase 101: Hybrid Logical Clock (HLC) & `UUIDv7` Event Log (~1,000+ LOC)
- **Files:** `lib/core/sync/hlc.dart`, `lib/core/sync/uuid_v7.dart`, `lib/data/database/tables/event_log_table.dart`, `lib/data/repositories/event_log_repository.dart`, `test/unit/hlc_test.dart`
- **Coding Tasks:**
  1. Implement monotonic `UUIDv7` generator and Hybrid Logical Clock (`physicalMs`, `logicalCounter`, `nodeId`) with `send()`/`receive()` causal ordering.
  2. Add append-only `event_log` Drift table with composite index on `(hlc_physical_ms, hlc_logical, node_id)`.
  3. Wire `EventLogRepository` to record immutable domain events inside existing billing, stock, and khata transactions.
- **Verification:** Unit & DB tests verify strict causal ordering under simulated clock skew.

### Phase 102: State-Based CRDTs for Inventory & Khata Balances (~1,100+ LOC)
- **Files:** `lib/domain/sync/crdt_counter.dart`, `lib/domain/sync/crdt_lww_map.dart`, `lib/domain/sync/crdt_merge_engine.dart`, `test/unit/crdt_merge_test.dart`
- **Coding Tasks:**
  1. Implement PN-Counter CRDT for concurrent stock deductions/restocks across counters without lost updates.
  2. Implement LWW-Element-Set / LWW-Map for catalog, price, and customer metadata edits.
  3. Build `CrdtMergeEngine` guaranteeing associativity, commutativity, and idempotency.
- **Verification:** Property-based tests verify 100% convergence across randomized merge orders.

### Phase 103: Encrypted LAN Mesh Transport (mDNS + Self-Signed TLS) (~1,200+ LOC)
- **Files:** `lib/services/sync/mesh_tls_transport.dart`, `lib/services/sync/peer_registry.dart`, `lib/services/sync/pairing_handshake.dart`, `test/integration/mesh_transport_test.dart`
- **Coding Tasks:**
  1. Implement mutual-authenticated local TLS sockets paired via a 6-digit QR/PIN handshake.
  2. Build `PeerRegistry` using `nsd` (mDNS) for zero-config Wi-Fi counter discovery and heartbeat liveness.
  3. Implement chunked, length-prefixed delta streaming with automatic reconnect.
- **Verification:** Integration test pairs two local transport instances and streams encrypted deltas.

### Phase 104: Multi-Counter Sync State Machine & Backpressure (~1,100+ LOC)
- **Files:** `lib/services/sync/sync_engine.dart`, `lib/features/settings/sync_status_screen.dart`, `test/unit/sync_engine_test.dart`
- **Coding Tasks:**
  1. Implement incremental cursor exchange, exponential backoff with jitter, and batch-size throttling.
  2. Build `SyncStatusScreen` showing connected counters, last-sync timestamps, and pending outbox count.
- **Verification:** Unit & widget tests verify backpressure and retry recovery on dropped sockets.

### Phase 105: Conflict Detection & Owner Resolution UI (~1,000+ LOC)
- **Files:** `lib/domain/sync/conflict_detector.dart`, `lib/features/settings/conflict_resolution_screen.dart`, `test/widget/conflict_resolution_test.dart`
- **Coding Tasks:**
  1. Detect concurrent price or credit-limit edits across counters and stage side-by-side diff cards.
  2. Commit owner-selected resolution as a new HLC-stamped event.
- **Verification:** Widget test verifies side-by-side diff selection resolves conflict cleanly.

### Phase 106: Offline Snapshot Catch-Up for Newly Joined Counters (~1,000+ LOC)
- **Files:** `lib/services/sync/snapshot_bootstrap.dart`, `lib/features/settings/pair_counter_wizard.dart`, `test/integration/snapshot_bootstrap_test.dart`
- **Coding Tasks:**
  1. Stream a compressed, SQLCipher-verified initial snapshot to a newly paired counter phone over LAN Wi-Fi.
  2. Build `PairCounterWizard` with QR scan and progress indicator.
- **Verification:** Integration test bootstraps an empty counter DB to 100% parity.

### Phase 107: Partition & Split-Brain Chaos Test Suite (~1,000+ LOC)
- **Files:** `test/integration/mesh_partition_chaos_test.dart`
- **Coding Tasks:**
  1. Simulate 3-counter network partitions with concurrent offline sales, stock edits, and khata repayments.
  2. Heal partitions and assert identical final balances and stock counts across all 3 nodes.
- **Verification:** Chaos suite passes 100% with zero paise or stock drift.

---

## Stage 18: Weighing Scale BLE/USB, Label Designer & Cash Drawer (Phases 108–114)

### Phase 108: BLE & USB-Serial Digital Weighing Scale Driver (~1,100+ LOC)
- **Files:** `lib/services/hardware/scale_protocol.dart`, `lib/services/hardware/ble_scale_client.dart`, `lib/services/hardware/usb_scale_client.dart`, `test/unit/scale_protocol_test.dart`
- **Coding Tasks:**
  1. Parse standard RS-232/BLE weight frames (`kg`/`g`, tare, stability flag) across common Indian tabletop scales.
  2. Debounce jittery readings and expose a reactive `Stream<ScaleReading>`.
- **Verification:** Unit tests verify frame parsing, tare handling, and stability gating.

### Phase 109: Live Scale-to-Cart & Auto-Label Workflow (~1,000+ LOC)
- **Files:** `lib/features/billing/widgets/live_scale_bar.dart`, `lib/features/labels/scale_label_screen.dart`, `test/widget/live_scale_test.dart`
- **Coding Tasks:**
  1. Build `LiveScaleBar` in Billing for one-tap capture of stabilized weight into integer-paise cart lines.
  2. Build `ScaleLabelScreen` for instant `SL` thermal label printing directly from scale weight.
- **Verification:** Widget test verifies stabilized weight populates cart and label totals accurately.

### Phase 110: Visual Drag-and-Drop Barcode Label Designer (~1,200+ LOC)
- **Files:** `lib/domain/labels/label_template.dart`, `lib/features/labels/label_designer_screen.dart`, `lib/services/printer/label_template_renderer.dart`, `test/widget/label_designer_test.dart`
- **Coding Tasks:**
  1. Support customizable sticker templates (`38×25 mm`, `50×25 mm`, `A4 3×8`) with draggable shop name, MRP, weight, Code 128/QR, and packed date.
  2. Persist custom templates locally and render to both A4 PDF and ESC/POS/TSPL.
- **Verification:** Widget & PDF tests verify custom element positions render cleanly.

### Phase 111: ESC/POS Cash Drawer Kick & Customer Pole Display (~1,000+ LOC)
- **Files:** `lib/services/hardware/cash_drawer_service.dart`, `lib/services/hardware/pole_display_service.dart`, `test/unit/hardware_peripherals_test.dart`
- **Coding Tasks:**
  1. Send RJ11 cash-drawer kick pulse (`ESC p`) on cash checkout and PIN-gated manual drawer open.
  2. Implement 2×20 VFD/serial customer pole display driver formatting `₹` totals.
- **Verification:** Unit tests verify exact ESC/POS byte sequences and 20-char line wrapping.

### Phase 112: Hardware Peripheral Diagnostics & Simulator Mode (~1,000+ LOC)
- **Files:** `lib/features/settings/hardware_diagnostics_screen.dart`, `lib/services/hardware/virtual_peripherals.dart`, `test/widget/hardware_diagnostics_test.dart`
- **Coding Tasks:**
  1. Build a built-in diagnostics screen with test-print, scale-stream monitor, and drawer-kick test.
  2. Add virtual peripheral simulators for headless QA and demos.
- **Verification:** Widget test exercises all virtual peripherals cleanly.

### Phase 113: Secondary Customer-Facing Tablet/Phone Display (~1,100+ LOC)
- **Files:** `lib/services/display/customer_display_server.dart`, `lib/features/display/customer_mirror_screen.dart`, `test/integration/customer_display_test.dart`
- **Coding Tasks:**
  1. Serve a lightweight local WebSocket/HTTP mirror showing running cart items, total `₹`, and dynamic UPI QR on a second phone/tablet.
- **Verification:** Integration test verifies cart mutations stream to mirror in `< 100 ms`.

### Phase 114: Hardware Abstraction & Regression Suite (~1,000+ LOC)
- **Files:** `test/hardware/peripherals_regression_test.dart`
- **Coding Tasks:**
  1. Test scale disconnect mid-weigh, drawer jam, and printer paper-out recovery without blocking checkout.
- **Verification:** 100% pass across all simulated hardware fault scenarios.

---

## Stage 19: Advanced Pricing, Combos, Schemes & Returns (Phases 115–121)

### Phase 115: Tiered Wholesale / Retail Price Lists (~1,000+ LOC)
- **Files:** `lib/data/database/tables/pricing_tables.dart`, `lib/domain/pricing/tier_resolver.dart`, `test/unit/tier_resolver_test.dart`
- **Coding Tasks:**
  1. Support `retail`, `wholesale`, and quantity-break slabs (e.g., `>= 5 kg` discounted rate) resolved strictly in integer paise.
- **Verification:** Unit tests verify exact slab boundary transitions.

### Phase 116: Combo Packs, BOGO & Festival Scheme Engine (~1,100+ LOC)
- **Files:** `lib/domain/pricing/scheme_engine.dart`, `lib/features/products/schemes_screen.dart`, `test/unit/scheme_engine_test.dart`
- **Coding Tasks:**
  1. Implement deterministic integer-paise bundle/BOGO evaluator with date-range validity and zero rounding drift.
- **Verification:** Unit tests verify overlapping scheme priority and exact discount paise.

### Phase 117: Partial & Full Sales Returns + Credit Notes (~1,200+ LOC)
- **Files:** `lib/data/repositories/returns_repository.dart`, `lib/features/billing/sales_return_screen.dart`, `test/database/sales_return_test.dart`
- **Coding Tasks:**
  1. Implement atomic item-level returns linked to original `bill_id`, reversing stock, refunding cash/khata, and issuing numbered credit notes.
- **Verification:** DB test asserts return cannot exceed original billed quantity.

### Phase 118: Round-Off Ledger & Carry-Bag / Misc Charges (~1,000+ LOC)
- **Files:** `lib/domain/pricing/round_off_calculator.dart`, `lib/features/billing/checkout_screen.dart`, `test/unit/round_off_test.dart`
- **Coding Tasks:**
  1. Add optional nearest-rupee round-off tracked in `round_off_paise` for exact cash-drawer reconciliation.
- **Verification:** Unit tests verify `subtotal - discount + round_off == total`.

### Phase 119: Purchase Returns & Damaged/Expired Stock Write-Off (~1,000+ LOC)
- **Files:** `lib/data/repositories/writeoff_repository.dart`, `lib/features/products/writeoff_screen.dart`, `test/database/writeoff_test.dart`
- **Coding Tasks:**
  1. Track supplier returns and wastage/expiry write-offs with reason codes and P&L impact.
- **Verification:** DB test verifies `stock_qty` and `stock_movements` stay in sync.

### Phase 120: Price-Change History & Margin Protection Guard (~1,000+ LOC)
- **Files:** `lib/data/database/tables/price_history_table.dart`, `lib/features/products/price_history_sheet.dart`, `test/database/price_history_test.dart`
- **Coding Tasks:**
  1. Log every product price edit in `price_history` and warn if selling price is set below `cost_paise`.
- **Verification:** DB & widget tests verify audit trail and below-cost warning.

### Phase 121: Pricing & Returns Property-Based Test Suite (~1,000+ LOC)
- **Files:** `test/unit/pricing_property_test.dart`
- **Coding Tasks:**
  1. Run 5,000+ randomized cart/scheme/return invariants verifying zero paise leakage.
- **Verification:** 100% pass across all generated property cases.

---

## Stage 20: Staff Roles, Shift Handover & Cash Audit (Phases 122–128)

### Phase 122: Multi-Cashier Profiles & Role-Based Access (RBAC) (~1,100+ LOC)
- **Files:** `lib/data/database/tables/staff_tables.dart`, `lib/domain/auth/rbac_policy.dart`, `lib/features/settings/staff_management_screen.dart`, `test/unit/rbac_policy_test.dart`
- **Coding Tasks:**
  1. Implement `Owner`, `Manager`, and `Cashier` roles with per-action permissions (discount cap, void bill, khata view, cost visibility).
- **Verification:** Unit & widget tests enforce role boundaries on every sensitive action.

### Phase 123: Blind Cash-Drawer Shift Open / Handover / Close (~1,100+ LOC)
- **Files:** `lib/data/repositories/shift_repository.dart`, `lib/features/reports/shift_handover_screen.dart`, `test/database/shift_handover_test.dart`
- **Coding Tasks:**
  1. Build denomination-wise cash counter (`₹500` down to coins), blind count entry, and expected-vs-counted variance report.
- **Verification:** DB test verifies shift variance math in integer paise.

### Phase 124: Manager Override PIN for High Discounts & Voids (~1,000+ LOC)
- **Files:** `lib/features/billing/widgets/manager_override_dialog.dart`, `test/widget/manager_override_test.dart`
- **Coding Tasks:**
  1. Require live Owner/Manager PIN approval when a cashier exceeds discount threshold or cancels a finalized bill.
- **Verification:** Widget test verifies cashier PIN is rejected and manager PIN succeeds.

### Phase 125: Hash-Chained Tamper-Evident Security Audit Log (~1,100+ LOC)
- **Files:** `lib/data/database/tables/audit_log_table.dart`, `lib/services/security/audit_chain_service.dart`, `test/database/audit_chain_test.dart`
- **Coding Tasks:**
  1. Implement SHA-256 hash-chained `security_audit_log` recording logins, PIN failures, voids, price edits, and exports.
- **Verification:** DB test detects any single-row modification or deletion in the chain.

### Phase 126: Audit Log Viewer & Anomaly Filter UI (~1,000+ LOC)
- **Files:** `lib/features/reports/audit_log_screen.dart`, `test/widget/audit_log_screen_test.dart`
- **Coding Tasks:**
  1. Build a filterable timeline highlighting high-risk events (repeated voids, off-hours exports, failed PIN bursts).
- **Verification:** Widget test verifies anomaly filters isolate flagged events.

### Phase 127: Staff Performance & Shift Summary Reports (~1,000+ LOC)
- **Files:** `lib/domain/reports/staff_metrics.dart`, `lib/features/reports/staff_reports_screen.dart`, `test/unit/staff_metrics_test.dart`
- **Coding Tasks:**
  1. Compute bills-per-hour, average basket size, and cash variance metrics per cashier.
- **Verification:** Unit tests verify integer-paise aggregations per staff ID.

### Phase 128: RBAC & Audit Chain Penetration Test Suite (~1,000+ LOC)
- **Files:** `test/security/rbac_audit_pen_test.dart`
- **Coding Tasks:**
  1. Attempt privilege escalation, audit-row tampering, and unauthorized route access.
- **Verification:** 100% of simulated attacks are blocked and logged.

---

## Stage 21: Offline Accounting, Expenses & P&L Engine (Phases 129–135)

### Phase 129: Shop Expense Tracker & Petty Cash Book (~1,000+ LOC)
- **Files:** `lib/data/database/tables/expense_tables.dart`, `lib/features/reports/expenses_screen.dart`, `test/database/expense_repository_test.dart`
- **Coding Tasks:**
  1. Record rent, electricity, transport, and petty-cash outflows linked to `day_closings`.
- **Verification:** DB test verifies petty-cash outflows reduce expected drawer cash.

### Phase 130: Vendor Payable Aging & Supplier Payment Ledger (~1,100+ LOC)
- **Files:** `lib/data/repositories/vendor_ledger_repository.dart`, `lib/features/products/vendor_ledger_screen.dart`, `test/database/vendor_ledger_test.dart`
- **Coding Tasks:**
  1. Track credit purchases from wholesalers, partial repayments, and 7/15/30-day payable aging buckets.
- **Verification:** DB test verifies payable balance equals sum of purchase credits minus payments.

### Phase 131: Double-Entry Cash & Bank/UPI Reconciliation Book (~1,100+ LOC)
- **Files:** `lib/domain/accounting/ledger_engine.dart`, `lib/features/reports/cash_bank_book_screen.dart`, `test/unit/ledger_engine_test.dart`
- **Coding Tasks:**
  1. Maintain balanced integer-paise debit/credit postings across Cash, UPI/Bank, Receivables (Khata), and Payables.
- **Verification:** Unit tests assert every posting balances (`debits == credits`).

### Phase 132: Daily, Weekly & Monthly P&L + Cashflow Engine (~1,100+ LOC)
- **Files:** `lib/domain/reports/pnl_calculator.dart`, `lib/features/reports/pnl_screen.dart`, `test/unit/pnl_calculator_test.dart`
- **Coding Tasks:**
  1. Compute Gross Revenue, COGS, Gross Margin, Operating Expenses, and Net Profit strictly in integer paise.
- **Verification:** Unit tests verify P&L math across returns, discounts, and expenses.

### Phase 133: CA-Ready Accounting Export (Tally XML / Excel-Safe CSV) (~1,000+ LOC)
- **Files:** `lib/services/import_export/accounting_export_service.dart`, `test/unit/accounting_export_test.dart`
- **Coding Tasks:**
  1. Export monthly sales, purchases, expenses, and GST/HSN summaries in CSV/XML formats.
- **Verification:** Unit tests validate XML/CSV schema and formula-injection escaping.

### Phase 134: Financial Year Closing & Opening Balance Rollover (~1,000+ LOC)
- **Files:** `lib/domain/accounting/fy_rollover_service.dart`, `test/database/fy_rollover_test.dart`
- **Coding Tasks:**
  1. Archive closed fiscal year snapshots and carry forward verified customer/vendor opening balances.
- **Verification:** DB test verifies opening balances match prior year closing dues.

### Phase 135: Accounting Invariant & Trial-Balance Test Suite (~1,000+ LOC)
- **Files:** `test/unit/trial_balance_test.dart`
- **Coding Tasks:**
  1. Assert `sum(debits) == sum(credits)` across 1,000+ simulated mixed transactions.
- **Verification:** Trial balance nets to `0` paise variance.

---

## Stage 22: Voice V3 (NLU, Multi-Lingual & Continuous Cart) (Phases 136–142)

### Phase 136: Streaming VAD Continuous Voice Billing Session (~1,100+ LOC)
- **Files:** `lib/services/voice/vad_stream_controller.dart`, `lib/features/billing/continuous_voice_bar.dart`, `test/unit/vad_stream_test.dart`
- **Coding Tasks:**
  1. Build a hands-free push-once session with Voice Activity Detection (VAD) segmenting pauses without saving audio to disk.
- **Verification:** Unit tests verify VAD segments speech bursts cleanly.

### Phase 137: Multi-Lingual NLU (Hindi, Marathi, Tamil, Telugu, Hinglish) (~1,200+ LOC)
- **Files:** `lib/domain/voice/multilingual_nlu.dart`, `test/unit/multilingual_nlu_test.dart`
- **Coding Tasks:**
  1. Implement unified intent/slot extractor supporting regional number words, fractions, and code-switched Hinglish phrases.
- **Verification:** Unit tests cover all 5 language/dialect patterns.

### Phase 138: Phonetic & Fuzzy Catalog Matching (Soundex/Metaphone) (~1,000+ LOC)
- **Files:** `lib/domain/voice/phonetic_matcher.dart`, `test/unit/phonetic_matcher_test.dart`
- **Coding Tasks:**
  1. Match noisy STT outputs (*"cheeni"* / *"chini"*, *"toor dal"* / *"tur daal"*) against catalog + `product_aliases`.
- **Verification:** Unit tests verify top-1 match accuracy on noisy phonetic variants.

### Phase 139: Voice-Driven Khata Lookup & Spoken Balance Readout (~1,000+ LOC)
- **Files:** `lib/domain/voice/khata_voice_intent.dart`, `lib/features/khata/khata_voice_sheet.dart`, `test/widget/khata_voice_test.dart`
- **Coding Tasks:**
  1. Support PIN-gated voice queries (*"Ramesh ka hisab kitna hai"*) with `flutter_tts` spoken balance readout.
- **Verification:** Widget test verifies PIN gate and spoken readout.

### Phase 140: On-Device Custom Wake-Word & Noise Suppression DSP (~1,100+ LOC)
- **Files:** `lib/services/voice/audio_denoiser.dart`, `test/unit/audio_denoiser_test.dart`
- **Coding Tasks:**
  1. Implement lightweight PCM high-pass/spectral gate filtering street/fan noise before Sherpa-ONNX inference.
- **Verification:** Unit test verifies SNR improvement on noisy PCM fixtures.

### Phase 141: Voice Training & Store-Vocabulary Booster (~1,000+ LOC)
- **Files:** `lib/features/settings/voice_vocabulary_screen.dart`, `test/widget/voice_vocabulary_test.dart`
- **Coding Tasks:**
  1. Let shopkeepers test their top 20 local product nicknames and inspect recognition confidence.
- **Verification:** Widget test verifies alias addition and live confidence preview.

### Phase 142: 500-Phrase Multi-Lingual Voice Benchmark Suite (~1,000+ LOC)
- **Files:** `test/voice/voice_v3_benchmark_test.dart`, `test/fixtures/voice_phrases_v3.json`
- **Coding Tasks:**
  1. Run 500-phrase regression corpus across 5 languages asserting `>= 96%` intent/slot accuracy.
- **Verification:** CI benchmark passes `>= 96%` threshold.

---

## Stage 23: Extreme Scale, Accessibility & V3.0 Release (Phases 143–150)

### Phase 143: 100,000-Bill Keyset Pagination & Virtualized Lists (~1,000+ LOC)
- **Files:** `lib/data/repositories/paginated_bills_repository.dart`, `lib/features/reports/bills_archive_screen.dart`, `test/database/pagination_scale_test.dart`
- **Coding Tasks:**
  1. Implement keyset-paginated (`WHERE id < ?`) bill history & khata ledgers maintaining 60 FPS at 100k+ rows.
- **Verification:** DB benchmark asserts `< 20 ms` page fetch at 100,000 rows.

### Phase 144: Background Isolate Worker Pool for PDF/Crypto/CSV (~1,000+ LOC)
- **Files:** `lib/core/concurrency/isolate_pool.dart`, `test/unit/isolate_pool_test.dart`
- **Coding Tasks:**
  1. Offload Argon2id, AES-256-GCM, A4 PDF rendering, and CSV parsing to reusable worker isolates so UI never drops frames.
- **Verification:** Unit tests verify concurrent task execution and clean shutdown.

### Phase 145: WCAG AAA High-Contrast & TalkBack Screen-Reader Mode (~1,000+ LOC)
- **Files:** `lib/app/accessibility_semantics.dart`, `test/widget/semantics_audit_test.dart`
- **Coding Tasks:**
  1. Audit and add `Semantics` labels, focus traversal order, and `7:1` contrast tokens across all screens.
- **Verification:** Semantics widget audit passes with zero unlabeled interactive controls.

### Phase 146: Automated Fault-Injection & Disk-Full Chaos Suite (~1,000+ LOC)
- **Files:** `test/integration/fault_injection_test.dart`
- **Coding Tasks:**
  1. Inject mid-transaction I/O errors, full-disk failures, and corrupted WAL frames; assert zero ledger corruption.
- **Verification:** 100% pass with intact database integrity_check.

### Phase 147: Reproducible Builds & Deterministic Artifact Verification (~1,000+ LOC)
- **Files:** `tool/reproducible_build_check.dart`, `.github/workflows/release_v3.yml`
- **Coding Tasks:**
  1. Verify deterministic APK builds, SHA-256 manifests, and SBOM (Software Bill of Materials) generation.
- **Verification:** Release workflow outputs matching checksums and valid SBOM.

### Phase 148: Automated Migration Matrix (V1 → V2 → V3) (~1,000+ LOC)
- **Files:** `test/database/migration_matrix_test.dart`
- **Coding Tasks:**
  1. Test every schema upgrade path (`v1→v3`, `v2→v3`) with realistic production-shaped data.
- **Verification:** All migration paths preserve 100% row counts and paise sums.

### Phase 149: Multi-Store V3.0 Field Pilot & Telemetry (~1,000+ LOC)
- **Files:** `docs/05_RPM_Project_Roadmap_Sprint_Plan.md`, `CHANGELOG.md`
- **Coding Tasks:**
  1. Run 10-shop pilot validating LAN multi-counter sync, BLE scales, and continuous voice billing.
- **Verification:** Pilot feedback logged and all critical/high issues resolved.

### Phase 150: Version 3.0 Signed Release & Security Audit Sign-Off (~1,000+ LOC)
- **Files:** `CHANGELOG.md`, `SECURITY.md`, `README.md`
- **Coding Tasks:**
  1. Publish `v3.0.0` signed split-ABI APKs, SBOM, and full security/accessibility sign-off.
- **Verification:** Clean tag build passes full `flutter test`, `flutter analyze`, and release checklist.
