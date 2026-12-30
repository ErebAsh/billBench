# BillBench — 55-Phase Production Coding Plan

> **Scope:** Pure engineering tasks required to implement **BillBench** to production stage—covering the Flutter Android application, 11-table Drift SQLite database, on-device offline voice engine, static `#`-fragment Digital Bill web app, AES-256-GCM encrypted backup/restore, automated tests, CI/CD, and signed release packaging. Zero seed/demo datasets are bundled; all catalog, customer, and transaction state starts clean for real store deployment.
>
> **Authoritative Specs:** [README.md](../README.md) • [PRD](01_PRD_Product_Requirements_Document.md) • [SRS](02_SRS_Software_Requirements_Specification.md) • [ADD](03_ADD_Architecture_Design_Document.md) • [TST](04_TST_Testing_Strategy.md) • [ADRs](06_ADR_Architecture_Decision_Records.md) • [SECURITY.md](../SECURITY.md) • [Plan 2 (Phases 56–100)](IMPLEMENTATION_PLAN_2.md) • [Plan 3 (Phases 101–150)](IMPLEMENTATION_PLAN_3.md) • [Plan 4 (Phases 151–200)](IMPLEMENTATION_PLAN_4.md)

---

## Stage Overview (55 Production Coding Phases across 9 Stages)

| Stage | Phases | Production Code Scope |
| :--- | :--- | :--- |
| **1. Bootstrap, Theme, Router & Core Math** | Phases 1–8 | `pubspec.yaml`, `lib/app/`, `lib/core/`, `lib/domain/pricing/`, `lib/services/security/` |
| **2. Drift SQLite Schema, Integrity & Storage Hardening** | Phases 9–14 | `lib/data/database/`, WAL/integrity hooks, migrations, `parked_carts`, keystore hardening |
| **3. Repositories, Setup, Home, Catalog & Stock** | Phases 15–20 | `shop`, `dashboard`, `product`, `stock` repositories + `setup/`, `home/`, `products/` UI |
| **4. Barcode Engine, Camera Scanner & Printing** | Phases 21–26 | `lib/domain/barcodes/`, `label_repository`, `labels/` UI, A4 PDF, `mobile_scanner`, BT thermal |
| **5. Cart, Hold/Park & On-Device Voice Billing** | Phases 27–34 | `CartNotifier`, `ParkedCartsNotifier`, `billing/` UI, Hindi/English/`₹`/batch parsers, offline STT, TTS tally |
| **6. Checkout, UPI QR, Khata & Bill Cancellation** | Phases 35–42 | `checkout_screen`, `UpiUriBuilder`, atomic `saveBill`, `khata/` UI & itemized slips, `bill_detail`, `cancelBill` |
| **7. Serverless Digital Bill Page (`#`-Fragment)** | Phases 43–46 | `lib/domain/digital_bill/`, `web_bill/` (HTML/CSS/JS viewer, UPI, QR, PDF), `ScanBillQrSheet` (`B6`) |
| **8. Reports, Closing, Backup, Settings, l10n & Icon Mode** | Phases 47–52 | `reports/`, `day_closings`, AES-256-GCM backup/restore, `settings/`, `about/`, `lib/l10n/` ARB, Icon Mode |
| **9. Automated Tests, CI/CD & Signed Release Build** | Phases 53–55 | `test/`, `integration_test/`, `.github/workflows/`, R8/ProGuard & signed split-ABI release APK |

---

## Stage 1: Bootstrap, Theme, Router & Core Math (Phases 1–8)

### Phase 1: Flutter Project, AGPL-3.0 Headers & Android Manifest / Gradle Setup
- **Files:** `pubspec.yaml`, `android/app/build.gradle(.kts)`, `android/app/src/main/AndroidManifest.xml`, `lib/main.dart`, `.gitignore`
- **Coding Tasks:**
  1. Initialize the Flutter application structure (`lib/`, `test/`, `integration_test/`, `assets/`).
  2. Configure `pubspec.yaml` with AGPL-3.0 compatible packages: `drift`, `drift_flutter`, `flutter_riverpod`, `mobile_scanner`, `barcode_widget`, `pdf`, `printing`, `share_plus`, `flutter_tts`, `speech_to_text`, `intl`, `flutter_localizations`, `cryptography`, `archive`, `flutter_secure_storage`, and on-device STT (`sherpa_onnx` / `vosk_flutter`), plus `drift_dev`, `build_runner`, `flutter_lints`, `mocktail`.
  3. Declare strictly minimal Android manifest permissions (`CAMERA`, `RECORD_AUDIO`, conditional `BLUETOOTH_CONNECT`/`BLUETOOTH_SCAN`) and configure `.gitignore` to block `.jks`, `.keystore`, `key.properties`, and `.sqlite`.
- **Verification:** `flutter pub get` and `flutter analyze` exit `0`.

### Phase 2: Design Tokens, Bright-Shop Theme & `48 dp` Touch Primitives
- **Files:** `lib/app/tokens.dart`, `lib/app/theme.dart`, `lib/app/widgets/counter_button.dart`, `lib/app/widgets/kpi_card.dart`
- **Coding Tasks:**
  1. Implement `AppTokens` (`minTouchTarget = 48.0`, spacing scale, radii) and a clean, utilitarian high-contrast daylight theme with bundled offline Noto Sans / Devanagari fonts—explicitly prohibiting sparkle icons, neon/purple-pink gradients, glowing borders, or AI-cliché styling.
  2. Build reusable `CounterButton` and `KpiCard` widgets enforcing `ConstrainedBox(minWidth: 48, minHeight: 48)`.
- **Verification:** Widget test verifies primary interactive hit boxes measure `>= 48.0 × 48.0`.

### Phase 3: Typed App Router & PIN-Guarded Route Middleware
- **Files:** `lib/app/router.dart`, `lib/app/app_shell.dart`
- **Coding Tasks:**
  1. Implement typed routes for all 12 screens (`setup`, `home`, `products`, `product_form`, `label_maker`, `billing`, `checkout`, `bill_detail`, `khata_list`, `customer_ledger`, `reports`, `settings`).
  2. Add first-run redirect to `/setup` when `shop` row does not exist, and PIN guard middleware protecting `/khata_list`, `/customer_ledger`, `/reports`, and backup restore.
- **Verification:** Widget navigation tests confirm unauthenticated sensitive routes prompt for PIN.

### Phase 4: Pure Money, Quantity, Clock & Typed Error Utilities
- **Files:** `lib/core/money/paise_formatter.dart`, `lib/core/quantity/quantity_formatter.dart`, `lib/core/time/clock.dart`, `lib/core/errors/app_failure.dart`
- **Coding Tasks:**
  1. Implement `PaiseFormatter.format(int paise)` (`₹33.00`) and `PaiseFormatter.parseInput(String raw)` converting rupee strings into `int` paise via strict integer digit parsing (zero `double` arithmetic).
  2. Implement `QuantityFormatter` (`piece`, `g`/`kg`, `ml`/`L`), `AppClock` abstraction (`SystemClock` + `FixedClock`), and sealed `AppFailure` types.
- **Verification:** `test/unit/core_formatters_test.dart` passes boundary and malformed string cases.

### Phase 5: Integer-Paise Weight & Rupee-Budget Pricing Engine
- **Files:** `lib/domain/pricing/line_calculator.dart`, `test/unit/price_calculation_test.dart`
- **Coding Tasks:**
  1. Implement `lineTotalPaise(int pricePaise, int qty, ProductUnit unit)`:
     - `piece`: `pricePaise * qty`
     - `kg` / `litre`: `(pricePaise * qty + 500) ~/ 1000`
  2. Implement `qtyFromBudgetPaise(int budgetPaise, int pricePaise)`:
     - Validates `pricePaise > 0` and `budgetPaise > 0`, returns `(budgetPaise * 1000 + (pricePaise ~/ 2)) ~/ pricePaise`.
- **Verification:** Unit tests pass `T1` (`750 g` @ `₹44/kg` = `3300`), `T2` (`333 g` @ `₹60/kg` = `1998`), and `T15` (`₹20` @ `₹44/kg` = `455 g`).

### Phase 6: Discount Bounds & Split-Tender Domain Validator
- **Files:** `lib/domain/pricing/bill_calculator.dart`, `test/unit/bill_calculator_test.dart`
- **Coding Tasks:**
  1. Implement `computeBillTotals(List<CartLine> lines, int discountPaise)` enforcing `0 <= discountPaise <= subtotalPaise` (`T8`) and `totalPaise >= 0`.
  2. Implement `validateSplitTender({required int totalPaise, required int cashPaise, required int upiPaise, required int khataPaise, required int? customerId})` enforcing exact sum (`T7`) and mandatory `customerId` when `khataPaise > 0` (`T6`).
- **Verification:** Unit tests pass `T6`, `T7`, `T8`, and zero/full-discount edge cases.

### Phase 7: PII-Scrubbed Local Diagnostic Logger & Global Error Boundaries
- **Files:** `lib/core/logging/pii_scrubber.dart`, `lib/core/logging/app_logger.dart`, `test/unit/pii_scrubber_test.dart`
- **Coding Tasks:**
  1. Implement `PiiScrubber.scrub(String message, {Iterable<String> knownSensitiveValues})` redacting phone numbers, UPI VPAs, and supplied customer strings.
  2. Implement rotating local log writer capped on disk, wired into `FlutterError.onError`, `PlatformDispatcher.instance.onError`, and `ErrorWidget.builder`.
- **Verification:** Unit tests assert customer phone numbers, UPI IDs, and names are stripped prior to persistence.

### Phase 8: Salted Slow-Hash PIN Engine, Lockout & Session State
- **Files:** `lib/services/security/pin_hasher.dart`, `lib/app/pin_session_provider.dart`, `test/unit/pin_hasher_test.dart`
- **Coding Tasks:**
  1. Implement `PinHasher.hash(String pin)` using random 16-byte salt + PBKDF2-HMAC-SHA256 (or Argon2id), encoding `alg$iters$salt$digest`, plus constant-time `verify(String pin, String storedHash)`.
  2. Implement `PinSessionNotifier` with exponential attempt cooldown on repeated wrong PINs and background auto-lock on app pause.
- **Verification:** Unit tests confirm unique salts, constant-time mismatch rejection, and cooldown enforcement.

---

## Stage 2: Drift SQLite Schema, Integrity & Storage Hardening (Phases 9–14)

### Phase 9: Drift Core & Catalog Tables (`shop`, `products`, `product_aliases`, `labels`, `customers`)
- **Files:** `lib/data/database/tables/core_tables.dart`, `lib/data/database/app_database.dart`
- **Coding Tasks:**
  1. Define Drift table classes matching `BB-SRS-001 §5` column types, `CHECK`, `UNIQUE`, and `REFERENCES` constraints.
  2. Enable `PRAGMA foreign_keys = ON;` inside `MigrationStrategy.beforeOpen`.
  3. Generate Drift classes via `build_runner`.
- **Verification:** Code generation succeeds and DB test confirms invalid FK inserts fail cleanly.

### Phase 10: Drift Transactional Ledger Tables & Query Indexes
- **Files:** `lib/data/database/tables/ledger_tables.dart`, `lib/data/database/app_database.dart`
- **Coding Tasks:**
  1. Define Drift tables for `bills`, `bill_items`, `payments`, `khata_entries`, `stock_movements`, and `day_closings` with exact `CHECK` constraints.
  2. Add indexes `idx_bills_date`, `idx_khata_customer`, and `idx_products_active_name`.
- **Verification:** In-memory Drift test inserts/queries all 11 tables and validates constraint rejections.

### Phase 11: SQLite WAL Mode, Startup `PRAGMA integrity_check` & Shutdown Hooks
- **Files:** `lib/data/database/db_health_service.dart`, `lib/data/database/app_database.dart`, `test/database/db_health_test.dart`
- **Coding Tasks:**
  1. Enable `PRAGMA journal_mode = WAL;` and `PRAGMA synchronous = NORMAL;` (with clean checkpointing prior to backup export).
  2. Run `PRAGMA quick_check` / `integrity_check` hook on startup and surface non-destructive recovery prompt pointing to encrypted backup restore if corruption is detected.
- **Verification:** DB health test validates WAL mode active and integrity check passes on valid DB.

### Phase 12: Drift Schema Migration Framework & Upgrade Verification Harness
- **Files:** `lib/data/database/migrations.dart`, `test/database/migration_test.dart`
- **Coding Tasks:**
  1. Implement `schemaVersion` and `stepByStep` migration router supporting safe additive schema upgrades across releases.
  2. Build migration harness verifying populated SQLite snapshots migrate without losing `shop`, `products`, `bills`, or `khata_entries`.
- **Verification:** `migration_test.dart` passes upgrade checks across schema snapshots.

### Phase 13: Parked Cart Local Persistence (`parked_carts` — `U5`)
- **Files:** `lib/data/database/tables/local_state_tables.dart` (or `lib/data/repositories/parked_cart_store.dart`), `test/database/parked_cart_store_test.dart`
- **Coding Tasks:**
  1. Implement persistent storage for parked carts (`id`, `createdAt`, `customerId`, `discountPaise`, `items[]` with `labelId` and `isBudgetLocked`) surviving app termination.
  2. Implement `saveParkedCart`, `listParkedCarts`, and `removeParkedCart`.
- **Verification:** Persistence test confirms save, reload, and removal retain exact paise values and `labelId` locks.

### Phase 14: Hardware Keystore Wrapper & SQLCipher Page-Encryption Readiness
- **Files:** `lib/services/security/device_keystore_service.dart`, `test/unit/device_keystore_test.dart`
- **Coding Tasks:**
  1. Implement `DeviceKeystoreService` wrapping Android Keystore via `flutter_secure_storage` for protecting local session/encryption secrets without hardcoding keys.
  2. Abstract SQLite file opener (`QueryExecutor` factory) so database page encryption (SQLCipher, `SECURITY.md §7`) plugs in cleanly without changing Drift table or repository code.
- **Verification:** Unit tests verify secure key lifecycle and executor abstraction cleanly.

---

## Stage 3: Repositories, Setup, Home, Catalog & Stock (Phases 15–20)

### Phase 15: `ShopRepository` & First-Run Setup Screen (`F1`)
- **Files:** `lib/data/repositories/shop_repository.dart`, `lib/features/setup/setup_screen.dart`, `lib/features/setup/setup_controller.dart`
- **Coding Tasks:**
  1. Implement `ShopRepository` (`watchShop()`, `saveInitialSetup(...)`, `updateShop(...)`, `verifyPin(...)`, `changePin(...)`).
  2. Build `SetupScreen` form: language selector, shop name, optional phone/address, UPI ID validation, and 4–6 digit PIN creation + confirmation.
- **Verification:** Widget + DB test persists `shop` (`id = 1`), hashes PIN, and routes to Home.

### Phase 16: `DashboardRepository` & Home Launchpad Screen
- **Files:** `lib/data/repositories/dashboard_repository.dart`, `lib/features/home/home_screen.dart`
- **Coding Tasks:**
  1. Implement reactive Drift streams for today's finalized sales (`status = 'final'`), total net khata due, and active low-stock item count.
  2. Build `HomeScreen` with KPI strip, 4 oversized (`>= 48 dp`+) action buttons (**New Bill**, **Labels**, **Khata**, **Products**), non-intrusive weekly backup reminder banner, and **Reports** / **Settings** navigation.
- **Verification:** Widget test verifies live KPI updates on Drift stream emissions.

### Phase 17: `ProductRepository` & Multi-Field Search Queries (`F2`, `F3`)
- **Files:** `lib/data/repositories/product_repository.dart`, `test/database/product_repository_test.dart`
- **Coding Tasks:**
  1. Implement `watchActiveProducts()`, `watchAllProducts()`, `findByBarcode(String code)`, and `searchProducts(String query)` querying `name`, `local_name`, `barcode`, and `product_aliases`.
  2. Implement `upsertProduct`, `deactivateProduct(int id)`, and `addAlias` / `deleteAlias`.
- **Verification:** DB test verifies lookup by EAN barcode, `local_name`, alias, and fast 2,000-product search.

### Phase 18: Products Catalog Screen (`F2`)
- **Files:** `lib/features/products/products_screen.dart`, `lib/features/products/widgets/product_tile.dart`
- **Coding Tasks:**
  1. Build `ProductsScreen` with instant search, filter tabs (`All`, `Low Stock`, `Inactive`), local photo thumbnail, unit rate (`₹44/kg`), and live stock badge.
  2. Wire edit navigation, soft-deactivate/reactivate toggle, and empty-catalog onboarding CTA (`+ Add First Product`).
- **Verification:** Widget test verifies empty state, live search filtering, and inactive toggle.

### Phase 19: Product Form Screen, Barcode Capture, Image Compression & Alias Editor (`F2`, `F3`, `U1`)
- **Files:** `lib/features/products/product_form_screen.dart`, `lib/services/media/local_image_service.dart`, `lib/features/products/widgets/alias_editor_sheet.dart`
- **Coding Tasks:**
  1. Build `ProductFormScreen` for `name`, `local_name`, `unit` (`piece`/`kg`/`litre`), rupee rate input (`PaiseFormatter.parseInput`), unique `barcode` with inline camera scan (`F3`), `stock_qty`, and `low_stock_qty`.
  2. Implement `LocalImageService` resizing/compressing product thumbnails into app-private storage so catalog scrolling stays fast on 2–3 GB RAM phones.
  3. Catch duplicate `barcode` constraint errors cleanly and wire `AliasEditorSheet` (`U1`).
- **Verification:** Widget + DB test verifies validation, duplicate barcode error handling, image save, and alias CRUD.

### Phase 20: `StockRepository` & Low-Stock Threshold Alert Screen (`F13`, `F14`)
- **Files:** `lib/data/repositories/stock_repository.dart`, `lib/features/products/low_stock_screen.dart`, `test/database/stock_repository_test.dart`
- **Coding Tasks:**
  1. Implement `StockRepository.adjustStock(...)` updating `products.stock_qty` and inserting `stock_movements` (`opening`, `purchase`, `adjustment`) atomically in `db.transaction(...)`.
  2. Build `LowStockScreen` listing active items where `stock_qty <= low_stock_qty` with **Restock** dialog and **Share Low-Stock List** via `share_plus` (`F14`).
- **Verification:** DB test asserts `products.stock_qty == SUM(stock_movements.qty_change)`.

---

## Stage 4: Barcode Engine, Camera Scanner & Printing (Phases 21–26)

### Phase 21: Barcode Classifier (`SP`/`SL`/EAN) & `LabelRepository` (`T4`, `T11`)
- **Files:** `lib/domain/barcodes/barcode_parser.dart`, `lib/data/repositories/label_repository.dart`, `test/database/label_repository_test.dart`
- **Coding Tasks:**
  1. Implement `BarcodeParser.parse(String raw)` (`SP<id>`, `SL<id>`, or `ManufacturerBarcode`).
  2. Implement `LabelRepository.createBatchLabels(productId, qty, pricePaise, copyCount)` inserting $N$ unique `labels` rows inside a transaction, plus `getByCode(String code)`.
- **Verification:** DB test verifies $N$ unique `SL` codes generated, snapshot isolation across product price edits (`T11`), and `sold_bill_id` resolution.

### Phase 22: Label Maker Screen — Weight & `₹`-Budget Modes (`F4`)
- **Files:** `lib/features/labels/label_maker_screen.dart`, `lib/features/labels/widgets/label_preview_card.dart`
- **Coding Tasks:**
  1. Build `LabelMakerScreen`: product selector → **By Weight** (`250g`, `500g`, `750g`, `1kg`, custom) or **By ₹ Budget** (`qtyFromBudgetPaise`) → copy count (`1..24`), plus `SP<id>` static pack label mode.
  2. Render `LabelPreviewCard` with shop name, item name, quantity, rate, snapshot price, packing date, Code 128 barcode with quiet zones, and human-readable code.
- **Verification:** Widget test verifies live price calculation and unique `SL` label persistence on Print/Export.

### Phase 23: `A4LabelPdfService` (`3 × 8` Sticker Sheet at 100% Scale — `F5`, `T14`)
- **Files:** `lib/services/printing/a4_label_pdf_service.dart`, `test/unit/a4_label_pdf_test.dart`
- **Coding Tasks:**
  1. Implement `A4LabelPdfService.buildPdf(...)` rendering `3 columns × 8 rows` on A4 (`210 × 297 mm`) at exact 100% scale with configurable margins and Code 128 quiet-zone padding.
  2. Wire preview, save PDF, and print actions via `printing`.
- **Verification:** Unit test produces valid multi-page PDF bytes for 1, 24, and 30 labels without layout exceptions.

### Phase 24: Rear-Camera Barcode Scanner Service & Lifecycle Recovery (`F7`)
- **Files:** `lib/services/scanner/barcode_scanner_service.dart`, `lib/features/billing/widgets/scanner_viewport.dart`
- **Coding Tasks:**
  1. Configure `mobile_scanner` for Code 128, EAN-13, EAN-8, UPC-A, and UPC-E with ~1200 ms duplicate-frame debounce, torch toggle, and camera permission recovery UI.
  2. Hook `WidgetsBindingObserver` to cleanly pause/resume camera hardware on app background/foreground transitions without leaking handles.
- **Verification:** Controller unit tests verify debounce behavior and lifecycle pause/resume/dispose calls.

### Phase 25: `LabelPrinterService` Interface & Bluetooth Thermal Driver (`F6`)
- **Files:** `lib/services/printing/label_printer_service.dart`, `lib/services/printing/thermal_printer_service.dart`
- **Coding Tasks:**
  1. Define `LabelPrinterService` interface supporting `printLabels(...)` and `printReceipt(...)` with automatic fallback to PDF (`F5`) on Bluetooth disconnect/timeout.
  2. Implement `ThermalPrinterService` formatting `50 × 25 mm` labels (ESC/POS and TSPL protocol adapters) with Code 128 barcode and quiet zones.
- **Verification:** Unit tests verify ESC/POS & TSPL byte frame formatting and fallback path when printer is offline.

### Phase 26: Printer Settings Screen
- **Files:** `lib/features/settings/printer_settings_screen.dart`
- **Coding Tasks:**
  1. Build Bluetooth discovery/pairing screen handling Android runtime BT permissions (`BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`) gracefully.
  2. Persist printer config locally with **Print Test `50 × 25 mm` Label** and **Use A4 PDF Only** actions.
- **Verification:** Widget test verifies permission-denied state and saved printer persistence.

---

## Stage 5: Cart Engine, Hold/Park Cart & On-Device Voice Billing (Phases 27–34)

### Phase 27: `CartNotifier` & Active `SL` Duplicate-Scan Guard (`T3`, `T4`, `T8`)
- **Files:** `lib/features/billing/state/cart_state.dart`, `lib/features/billing/state/cart_notifier.dart`, `test/unit/cart_notifier_test.dart`
- **Coding Tasks:**
  1. Implement immutable `CartState` (`lines`, `discountPaise`, `selectedCustomerId`, `subtotalPaise`, `totalPaise`, `activeLabelIds`).
  2. Implement `handleScannedBarcode(String raw)`: repeat packed/`SP` scans increment qty (`T3`); unknown emits quick-add prompt (`T5`); `SL` scans block if `sold_bill_id != null`, already in cart, or locked in a parked cart (`T4`).
  3. Implement line qty edits, deletion, discount bounds (`T8`), and non-blocking negative-stock warning flag (`F13`).
- **Verification:** Unit tests pass `T3`, `T4`, `T5` event, `T8` bounds, and negative-stock flag.

### Phase 28: `ParkedCartsNotifier` & Hold / Resume Cart Flow (`U5`, `T17`)
- **Files:** `lib/features/billing/state/parked_carts_notifier.dart`, `lib/features/billing/widgets/parked_carts_sheet.dart`, `test/unit/parked_carts_test.dart`
- **Coding Tasks:**
  1. Implement `holdCurrentCart()` persisting active `CartState` via Phase 13 store and resetting active cart.
  2. Implement `resumeParkedCart(String cartId)` restoring lines, budget locks, discount, and `SL` locks while auto-parking any active cart (`T17`).
- **Verification:** Unit test passes `T17` (Hold A → block `SL1` during B → checkout B → resume A with `SL1` intact).

### Phase 29: One-Screen `BillingScreen` & `≤ 3`-Tap Counter Entry (`F8`)
- **Files:** `lib/features/billing/billing_screen.dart`, `lib/features/billing/widgets/quick_item_sheet.dart`, `lib/features/billing/widgets/product_search_sheet.dart`
- **Coding Tasks:**
  1. Build `BillingScreen`: top bar (`[Hold (N)]`, `[Mic]`, `[Search]`), collapsible `ScannerViewport`, live cart list, frequent quick-item strip, and `TOTAL ₹... [CHECKOUT]` bar.
  2. Build `QuickItemSheet`: weight presets (`100g`, `250g`, `500g`, `750g`, `1kg`) + `₹`-budget presets (`₹10`, `₹20`, `₹50`, `₹100`, custom) completing unlabelled item entry in `<= 3` taps (`F8`).
- **Verification:** Widget test confirms adding unlabelled loose goods takes `<= 3` taps and updates total immediately.

### Phase 30: Pure Hindi/English Voice Number & Fraction Lexicon Parser (`V1`, `V3`, `V4`)
- **Files:** `lib/domain/voice/voice_number_lexicon.dart`, `lib/domain/voice/voice_phrase_parser.dart`, `test/unit/voice_phrase_parser_test.dart`
- **Coding Tasks:**
  1. Map Hindi/Hinglish/English numbers (`ek`..`sau`), Devanagari digits, and fractions (`pav`, `aadha`, `pauna`, `sava`, `dedh`, `dhai`, `kilo`, `gram`, `litre`, `ml`, `packet`, `piece`).
  2. Parse single utterances into `VoiceParsedSegment` or `AmbiguousVoiceSegment` (`V4` — never guess missing quantities) and rank matches against `products.name`, `local_name`, and `product_aliases` (`V3`).
- **Verification:** Unit tests pass 25+ Hindi/English phrases and ambiguity re-prompts.

### Phase 31: Rupee-Budget (`V6`) & Multi-Item Conjunction Splitter (`V7`) Parser
- **Files:** `lib/domain/voice/voice_batch_splitter.dart`, `lib/domain/voice/voice_phrase_parser.dart`, `test/unit/voice_batch_budget_test.dart`
- **Coding Tasks:**
  1. Parse rupee-budget tokens (`"₹20"`, `"20 rupaye ki"`, `"50 ka"`) for `kg`/`litre` items, computing `qtyFromBudgetPaise` and setting `isBudgetLocked = true` (`V6`, `T15`).
  2. Implement `VoiceBatchSplitter.split(String transcript)` segmenting utterances on `"aur"`, `"and"`, `"phir"`, and commas into ordered `List<VoiceDraftItem>` (`V7`, `T16`).
- **Verification:** Unit tests pass `T15` (`"20 rupaye ki cheeni"` → `455 g` @ `₹20.00`) and `T16` (2-item batch).

### Phase 32: On-Device Offline Speech Recognition Engine (`T12`, `ADR-008`)
- **Files:** `lib/services/voice/speech_recognizer_service.dart`, `lib/services/voice/on_device_stt_engine.dart`, `lib/services/voice/os_stt_fallback_engine.dart`
- **Coding Tasks:**
  1. Implement `OnDeviceSttEngine` wrapping Sherpa-ONNX / Vosk Hindi+English offline model with in-memory push-to-talk audio buffering (`0` disk audio files) and lifecycle cleanup on app pause.
  2. Implement `OsSttFallbackEngine` wrapping `speech_to_text` when on-device model is unavailable, surfacing `isOnlineFallback` for mandatory UI privacy notice (`SECURITY.md §3.2`).
- **Verification:** Unit tests verify push-to-talk state transitions, online-fallback disclosure trigger, and zero audio files written.

### Phase 33: Voice Draft Confirmation Sheet, `U1` Alias Learning & `U2` Quick Setup
- **Files:** `lib/features/billing/widgets/voice_draft_sheet.dart`, `lib/features/billing/widgets/voice_choice_picker.dart`
- **Coding Tasks:**
  1. Build `VoiceDraftSheet` staging single or multi-item (`V7`) draft cards with **Confirm / Confirm All**, **Change Item**, **Edit Qty**, and **Cancel** (`V2`).
  2. Wire `VoiceChoicePicker` for multi-match results (`V3`, e.g., `"chawal"`) and 1-tap **Create Product** pre-filled with spoken term for unknown items (`U2`).
  3. On manual correction of a product match, offer `"Save '<spokenTerm>' as nickname?"` writing to `product_aliases` only on explicit confirmation (`U1`).
- **Verification:** Widget tests confirm cart stays untouched until Confirm, test `T16`, and verify `U1` alias creation.

### Phase 34: Spoken Counter Tally Service (`flutter_tts` — `U7`) & Mic-Off Parity (`V5`)
- **Files:** `lib/services/voice/counter_tts_service.dart`, `test/widget/mic_off_billing_test.dart`
- **Coding Tasks:**
  1. Implement `CounterTtsService` wrapping `flutter_tts` for optional concise spoken confirmation of lines and bill totals (`U7`), toggled via Settings.
  2. Write `mic_off_billing_test.dart` verifying full scan/search/quick-button/checkout parity when microphone is disabled/denied (`V5`).
- **Verification:** Widget test completes full billing with mic disabled (`V5`) and verifies TTS tally invocation (`U7`).

---

## Stage 6: Atomic Checkout, UPI QR, Digital Khata & Cancellation (Phases 35–42)

### Phase 35: `CheckoutScreen` & Split-Tender Validation UI (`F10`, `T6`, `T7`)
- **Files:** `lib/features/billing/checkout_screen.dart`, `lib/features/billing/widgets/split_tender_panel.dart`
- **Coding Tasks:**
  1. Build `CheckoutScreen` with discount entry (`<= subtotal`), 1-tap tender presets (**Cash**, **UPI**, **Khata**, **Split**), and live remaining-amount validation.
  2. Enforce `cash + upi + khata == total` (`T7`), require customer selection whenever `khata > 0` (`T6`), and show credit-limit warning if exceeded.
- **Verification:** Widget test blocks mismatched splits (`T7`) and khata bills lacking a customer.

### Phase 36: `UpiUriBuilder` & Dynamic NPCI UPI QR Dialog (`F11`)
- **Files:** `lib/domain/payments/upi_uri_builder.dart`, `lib/features/billing/widgets/upi_qr_dialog.dart`, `test/unit/upi_uri_builder_test.dart`
- **Coding Tasks:**
  1. Build `UpiUriBuilder` outputting `upi://pay?pa=...&pn=...&am=...&cu=INR&tn=...` (plus optional `tr` for merchant IDs) with strict URL encoding and 2-decimal `am`.
  2. Build `UpiQrDialog` displaying QR (`barcode_widget`), pending-verification notice, and manual **Payment Received** gate (`ADR-009`).
- **Verification:** Unit tests verify encoding of special characters and exact 2-decimal `am` formatting.

### Phase 37: Atomic `BillRepository.saveBill` Transaction Engine (`T9`, `T11`)
- **Files:** `lib/data/repositories/bill_repository.dart`, `test/database/save_bill_transaction_test.dart`
- **Coding Tasks:**
  1. Implement sequential `bill_no` generator and `BillRepository.saveBill(CheckoutRequest)` inside one `db.transaction(...)`:
     - Validate bounds → insert `bills` → insert `bill_items` (`name_snapshot`, `unit_price_paise`, `line_total_paise`) → insert `payments` & positive `khata_entries` → insert `stock_movements` (`sale`) & update `products.stock_qty` → mark `labels.sold_bill_id`.
  2. Add mid-transaction failure injection test asserting complete rollback across all 6 tables (`T9`).
- **Verification:** DB tests pass `T6`, `T9` rollback, `T11` snapshot immutability, and `SL` lock.

### Phase 38: `KhataRepository` (Derived Balance & Post-Settlement Erasure — `F12`)
- **Files:** `lib/data/repositories/khata_repository.dart`, `test/database/khata_repository_test.dart`
- **Coding Tasks:**
  1. Implement `watchCustomersWithBalances()` deriving balance strictly via `COALESCE(SUM(khata_entries.amount_paise), 0)`.
  2. Implement `addCustomer`, `updateCustomer`, `recordRepayment(...)` (atomic `payments` + negative `khata_entries`), and `eraseCustomerPii(int customerId)` guarded strictly by `balance == 0`.
- **Verification:** DB tests verify derived balance accuracy, repayment transaction, and erasure guard when `balance != 0`.

### Phase 39: PIN-Locked Khata List & Customer Form Screens (`F12`)
- **Files:** `lib/features/khata/khata_list_screen.dart`, `lib/features/khata/widgets/customer_form_dialog.dart`
- **Coding Tasks:**
  1. Enforce `PinSessionProvider` route protection on entry.
  2. Build `KhataListScreen` displaying customer search, due sorting, total shop receivables header, and `+ Add Customer` modal (`name`, optional `phone`, optional `credit_limit_paise`).
- **Verification:** Widget test verifies PIN protection and live due sorting/search.

### Phase 40: Customer Ledger Screen & Itemized Khata Slip / Reminder (`U4`, `U6`, `T18`)
- **Files:** `lib/features/khata/customer_ledger_screen.dart`, `lib/services/khata/khata_statement_service.dart`, `test/unit/khata_statement_test.dart`
- **Coding Tasks:**
  1. Build `CustomerLedgerScreen` with chronological `+` charges, `-` repayments, bill references, net due, **Receive Payment** (`Cash` / `UPI` + QR), and **Erase Customer Details** (at `₹0.00`).
  2. Implement `KhataStatementService` joining `khata_entries` → `bills` → `bill_items` to generate an **itemized khata slip** (shareable WhatsApp text + PDF + optional UPI QR via `share_plus` — `U4`, `U6`, `T18`).
- **Verification:** `khata_statement_test.dart` confirms itemized bill lines per credit entry and exact balance sum (`T18`).

### Phase 41: Bill Detail Screen, Receipt PDF & OS Share Sheet (`F15`)
- **Files:** `lib/features/billing/bill_detail_screen.dart`, `lib/services/printing/bill_receipt_pdf_service.dart`
- **Coding Tasks:**
  1. Build `BillDetailScreen` displaying bill header, status (`final` / `cancelled`), `bill_items` snapshots, discount, tender split, and **Scan Bill QR**, **Share (PDF / Text)**, **Print**, and **Cancel** actions.
  2. Implement `BillReceiptPdfService` generating compact printable PDFs and formatted WhatsApp text via `share_plus` (`F15`).
- **Verification:** Widget + unit tests confirm PDF generation and historical snapshot immutability (`T11`).

### Phase 42: PIN-Gated Atomic `BillRepository.cancelBill` (`REQ-CANCEL`, `T10`)
- **Files:** `lib/data/repositories/bill_repository.dart`, `lib/features/billing/widgets/cancel_bill_dialog.dart`, `test/database/cancel_bill_test.dart`
- **Coding Tasks:**
  1. Require PIN verification in `CancelBillDialog`.
  2. Inside `db.transaction(...)`: assert `bill.status == 'final'`, set `status = 'cancelled'`, insert reversing `stock_movements` (`cancel`) & restore `products.stock_qty`, insert offsetting negative `khata_entries` if khata > 0, and clear `labels.sold_bill_id = NULL`.
  3. Display exact cash/UPI refund summary.
- **Verification:** `cancel_bill_test.dart` passes `T10`, blocks double cancellation, and restores stock/dues cleanly.

---

## Stage 7: Serverless Digital Bill Page (`#`-Fragment Web App) (Phases 43–46)

### Phase 43: Dart `#`-Fragment Bill Serializer & Deflate Codec (`B1`)
- **Files:** `lib/domain/digital_bill/digital_bill_payload.dart`, `lib/domain/digital_bill/fragment_codec.dart`, `test/unit/fragment_codec_test.dart`
- **Coding Tasks:**
  1. Implement `DigitalBillPayload.fromBillDetail(...)` strictly **excluding** customer phone number and total outstanding khata due (`SECURITY.md §3.3`).
  2. Compress JSON via raw zlib/deflate + `base64UrlEncode` into `https://<static-host>/bill#<encoded>` and expose encoded byte-length helper.
- **Verification:** Unit tests verify round-trip decode, PII exclusion, and payload byte size check.

### Phase 44: Static AGPL-3.0 Digital Bill HTML/CSS/JS Viewer (`B1`, `B2`)
- **Files:** `web_bill/index.html`, `web_bill/styles.css`, `web_bill/app.js`, `web_bill/LICENSE`
- **Coding Tasks:**
  1. Build standalone static web viewer decoding `window.location.hash.slice(1)` completely client-side (zero backend calls).
  2. Render shop name prominently, clean **BillBench** header/footer (`B2`, without license tags on receipts), itemized table, discount/total/payment summary, malformed-hash fallback, and visible payee verification warning (`SECURITY.md §3.3`).
- **Verification:** Browser test loads sample `#`-fragment payload offline with zero network errors.

### Phase 45: Customer Web UPI Button, Floating Payment QR & Share PDF QR (`B3`, `B4`, `B5`)
- **Files:** `web_bill/app.js`, `web_bill/vendor/`
- **Coding Tasks:**
  1. Render **Pay ₹X by UPI** (`upi://pay?...`) button strictly when `upiDue > 0` (`B4`).
  2. Render **Show Payment QR** (`B5`) opening a floating sheet with the exact `upi://pay` QR using a bundled AGPL-3.0 compatible JS QR library.
  3. Implement **Share PDF** (`B3`) opening a floating QR sheet encoding the hosted `#`-fragment bill URL (so scanning with internet opens the bill in the scanner's phone browser with a **Download PDF** option) alongside a **Download PDF on This Phone** button.
- **Verification:** Browser tests confirm `Pay` button visibility, both floating QR sheets (`15A`, `15B`), and client-side PDF export (`B3–B5`).

### Phase 46: In-App `ScanBillQrSheet` & 30+ Item File-Share Fallback (`B6`)
- **Files:** `lib/features/billing/widgets/scan_bill_qr_sheet.dart`, `test/widget/scan_bill_qr_test.dart`
- **Coding Tasks:**
  1. Render Digital Bill QR in `ScanBillQrSheet` via `FragmentCodec`.
  2. Automatically switch to **Share Bill PDF / Text** buttons (`B6`) whenever encoded payload exceeds safe QR density (30+ items).
- **Verification:** Widget test renders QR for 5-item bills and triggers file-share fallback for 30-item bills (`B6`).

---

## Stage 8: Reports, Closing, Backup, Settings, l10n & Icon Mode (Phases 47–52)

### Phase 47: `ReportsRepository` & PIN-Locked Sales Reports Screen (`F16`)
- **Files:** `lib/data/repositories/reports_repository.dart`, `lib/features/reports/reports_screen.dart`, `test/database/reports_repository_test.dart`
- **Coding Tasks:**
  1. Gate `ReportsScreen` behind `PinSessionProvider`.
  2. Implement Today / Yesterday / Last 7 Days / Custom Range queries computing finalized sales (`status = 'final'`), cancelled bill summary, tender split (`Cash`, `UPI`, `Khata`), and Top 10 items.
- **Verification:** DB test asserts cancelled bills never inflate net sales totals and tender totals reconcile.

### Phase 48: `ClosingRepository` & Daily Cash Drawer Reconciliation (`U3`)
- **Files:** `lib/data/repositories/closing_repository.dart`, `lib/features/reports/widgets/daily_closing_sheet.dart`, `test/database/daily_closing_test.dart`
- **Coding Tasks:**
  1. Compute `expected_cash_paise = opening_cash_paise + cash_received_paise - cash_paid_out_paise` (including both cash bill payments and cash khata repayments).
  2. Build `DailyClosingSheet` saving `day_closings` rows per `business_date` with over/short cash variance display.
- **Verification:** DB test verifies cash khata repayments and cash paid-out update `expected_cash_paise` accurately.

### Phase 49: AES-256-GCM Encrypted Backup Export & PIN-Locked Restore (`F17`, `T13`)
- **Files:** `lib/services/backup/encrypted_backup_service.dart`, `lib/features/settings/backup_settings_screen.dart`, `test/database/backup_restore_test.dart`
- **Coding Tasks:**
  1. Checkpoint WAL SQLite (`VACUUM INTO` snapshot), bundle manifest metadata, derive 256-bit key from user password via PBKDF2/Argon2id + random salt, encrypt via AES-256-GCM, and export (`last_backup_at` saved for weekly reminder).
  2. Implement PIN-gated restore: verify password/GCM tag cleanly (rejecting wrong passwords without mutating live DB), replace SQLite file atomically, re-open `AppDatabase`, and refresh Riverpod providers (`T13`).
- **Verification:** `backup_restore_test.dart` passes wrong-password rejection and clean-DB restore with identical totals, stock, and balances (`T13`).

### Phase 50: Production `SettingsScreen`, Privacy Notice & `AboutScreen` (`ADR-012`)
- **Files:** `lib/features/settings/settings_screen.dart`, `lib/features/settings/about_screen.dart`
- **Coding Tasks:**
  1. Implement `SettingsScreen` unifying shop profile edit, PIN change, language selector (`en`/`hi`), printer settings, voice/TTS tally toggles, and encrypted backup/restore.
  2. Implement `AboutScreen` displaying app version, plain-language DPDP Rules 2025 / offline privacy notice (`SECURITY.md §5.1`), online OS STT fallback disclosure (`SECURITY.md §3.2`), AGPL-3.0 licence notice, and source repository link (`ADR-012`).
- **Verification:** Widget test verifies all settings controls, privacy notice rendering, and AGPL-3.0 link presence.

### Phase 51: Full ARB Localization (`en` + `hi`/Local Language — `F18`)
- **Files:** `l10n.yaml`, `lib/l10n/app_en.arb`, `lib/l10n/app_hi.arb`
- **Coding Tasks:**
  1. Configure `flutter_localizations` + `intl` codegen and migrate every string literal across all 12 screens, dialogs, errors, and PDF headings to `AppLocalizations`.
  2. Complete English and Hindi translations (`F18`) and wire runtime `Locale` switching persisted to `shop.language`.
- **Verification:** Widget tests render all primary screens in both `en` and `hi` with zero missing keys or text overflow.

### Phase 52: Picture-Driven Icon Mode & `flutter_tts` Guided Prompts (`F19`)
- **Files:** `assets/icons/categories/`, `lib/features/billing/icon_mode_billing_view.dart`
- **Coding Tasks:**
  1. Bundle AGPL-3.0 compatible offline category/staple icons in `assets/icons/categories/`.
  2. Implement `IconModeBillingView`: oversized picture tiles, visual weight/rupee selectors, simplified 3-step visual checkout, and `flutter_tts` audio prompts (`F19`).
- **Verification:** Widget test completes a multi-item bill and checkout purely through Icon Mode tiles (`F19`).

---

## Stage 9: Automated Tests, CI/CD & Signed Release Build (Phases 53–55)

### Phase 53: Automated Unit, Drift Transaction & Parser Regression Suite (`T1–T11`, `T13`, `T15–T18`)
- **Files:** `test/unit/`, `test/database/`, `test/voice_corpus/50_phrases_corpus_test.dart`
- **Coding Tasks:**
  1. Implement and verify automated unit/DB/widget coverage mapped 1-to-1 to `T1–T11`, `T13`, `T15–T18` plus a 50+ phrase deterministic parser regression test suite (`pav`, `aadha`, `pauna`, `dedh`, `₹`-budget, `"aur"` multi-item batches, `"chawal"` ambiguity).
  2. Enforce zero skipped/flaky tests via `flutter test --coverage`.
- **Verification:** `flutter test` passes 100% of unit, Drift transaction, migration, backup, and parser tests.

### Phase 54: End-to-End Integration Test Suite & 2k-Product Benchmark (`integration_test/`)
- **Files:** `test/widget/`, `integration_test/counter_e2e_test.dart`, `test/database/scale_benchmark_test.dart`
- **Coding Tasks:**
  1. Implement `counter_e2e_test.dart`: Setup → Create Products → Create `SL` Label → Camera/Voice Draft (`T16`) & Budget (`T15`) → Hold & Resume Cart (`T17`) → Split Checkout (`T6`) → PIN Cancel (`T10`) → Daily Closing (`U3`) → Encrypted Backup Restore (`T13`).
  2. Implement `scale_benchmark_test.dart` asserting sub-frame query responsiveness across 2,000 products and 10,000 bills.
- **Verification:** Integration suite and scale benchmark tests pass cleanly.

### Phase 55: GitHub Actions CI/CD, Static Web Deploy, R8 & Signed Split-ABI Release APK
- **Files:** `.github/workflows/ci.yml`, `.github/workflows/deploy_web_bill.yml`, `android/app/proguard-rules.pro`, `CHANGELOG.md`
- **Coding Tasks:**
  1. Implement `.github/workflows/ci.yml` running `flutter pub get`, `build_runner`, `flutter analyze --fatal-infos`, `flutter test`, and release APK build, plus `deploy_web_bill.yml` publishing `web_bill/`.
  2. Configure Android release signing hooks (`key.properties` gitignored), R8/ProGuard keep rules for Drift/SQLite/`mobile_scanner`/on-device STT native bindings, and `--split-per-abi` + universal release APK build commands.
  3. Generate `CHANGELOG.md` and verify final `flutter analyze`, `flutter test`, and signed release APK artifacts.
- **Verification:** `flutter build apk --release --split-per-abi` succeeds cleanly with CI green.

---

## Production Coding Traceability Matrix

| Spec Requirement / Verification ID | Coding Phase(s) |
| :--- | :--- |
| **Core Math (`T1`, `T2`, `T7`, `T8`, `T15`)** | Phases 4, 5, 6, 53 |
| **11-Table Schema, Integrity, Migrations & Keystore** | Phases 9, 10, 11, 12, 13, 14 |
| **Setup, Home, Catalog, Barcode & Stock (`F1–F3`, `F13`, `F14`)** | Phases 15, 16, 17, 18, 19, 20 |
| **Weighed `SL`/`SP` Labels, Camera, A4 & BT Thermal (`F4–F7`, `T11`, `T14`)** | Phases 21, 22, 23, 24, 25, 26 |
| **Cart, Hold Cart & `≤ 3`-Tap Entry (`F8`, `F9`, `U5`, `T3`, `T4`, `T17`)** | Phases 13, 27, 28, 29 |
| **Offline Voice, `₹`-Budget, Batch, Aliases & TTS Tally (`V1–V7`, `U1`, `U2`, `U7`, `T16`)** | Phases 30, 31, 32, 33, 34 |
| **Split Checkout, UPI QR, Atomic `saveBill`, Khata, Share & Cancel (`F10–F12`, `F15`, `U4`, `U6`, `T6`, `T9`, `T10`, `T18`)** | Phases 35, 36, 37, 38, 39, 40, 41, 42 |
| **Serverless `#`-Fragment Digital Bill Page (`B1–B6`)** | Phases 43, 44, 45, 46 |
| **Reports, Daily Closing, Encrypted Backup, Settings, l10n & Icon Mode (`F16–F19`, `U3`, `T13`)** | Phases 47, 48, 49, 50, 51, 52 |
| **PIN Security, PII Logging, Automated Tests, CI/CD & Release APK** | Phases 1, 7, 8, 53, 54, 55 |
