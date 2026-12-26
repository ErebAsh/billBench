# Architecture Design Document (ADD)

## BillBench — System Architecture

---

| Field | Value |
| :--- | :--- |
| **Document ID** | BB-ADD-001 |
| **Version** | 1.0 |
| **Status** | Draft (Pre-Implementation Specification) |
| **Framework** | C4 Model (Context, Container, Component) |
| **Author** | Himanshu Raj ([@ErebAsh](https://github.com/ErebAsh)) |
| **Created** | December 2026 |

---

## Table of Contents

1. [Architecture Overview & Goals](#1-architecture-overview--goals)
2. [Architecture Principles](#2-architecture-principles)
3. [System Context (C4 Level 1)](#3-system-context-c4-level-1)
4. [Container Architecture (C4 Level 2)](#4-container-architecture-c4-level-2)
5. [Component Architecture (C4 Level 3)](#5-component-architecture-c4-level-3)
6. [Data Architecture (11-Table Drift Schema)](#6-data-architecture-11-table-drift-schema)
7. [Layered Separation & Transaction Engine](#7-layered-separation--transaction-engine)
8. [Voice Billing & Barcode Resolution Design](#8-voice-billing--barcode-resolution-design)
9. [State Management & Navigation Design](#9-state-management--navigation-design)
10. [Digital Bill Page (`#`-Fragment) Architecture](#10-digital-bill-page--fragment-architecture)
11. [Cross-Cutting Concerns](#11-cross-cutting-concerns)
12. [Technology Stack Summary](#12-technology-stack-summary)

---

## 1. Architecture Overview & Goals

### 1.1 Summary

BillBench is engineered as a **single offline-first Flutter Android application** paired with a **local SQLite database (via Drift)** and **zero backend servers in Version 1**. All business rules—integer-paise price rounding, barcode prefix routing (`SP`/`SL`), split-tender validation, atomic bill saving, khata balance derivation, and Hindi/English voice phrase parsing—live inside pure Dart `domain/` and `core/` modules decoupled from Flutter UI widgets and device plugins.

### 1.2 Architecture Goals

| # | Goal | How Achieved |
| :--- | :--- | :--- |
| **AG-1** | **Offline Autonomy** | 100% of core billing, labelling, khata, stock, reports, and backups run locally with zero internet dependency |
| **AG-2** | **Transactional Atomicity** | Bills, bill items, payments, khata entries, stock movements, and sold label flags commit inside a single SQLite transaction |
| **AG-3** | **Financial Exactness** | Whole-number quantities (`piece`, `g`, `ml`) and `INTEGER` paise arithmetic eliminate floating-point drift |
| **AG-4** | **Hardware Fault Tolerance** | Every peripheral path has a manual fallback (on-device/OS voice → quick chips/manual search; Bluetooth thermal → A4 PDF; camera → quick-item buttons) |
| **AG-5** | **Solo Maintainability** | Feature-first `lib/features/` modules + clean `domain/`, `data/`, and `services/` boundaries |

### 1.3 Architecture Drivers

| Driver | Priority | Description |
| :--- | :--- | :--- |
| **Correctness** | Critical | Totals, split tenders, stock counts, and khata balances must reconcile with zero errors |
| **Counter Speed** | High | Scanned item enters cart in < 1 s; 5-item bill finishes in < 60 s |
| **Low-Cost Device Fit** | High | Runs smoothly up to 2,000 products and 10,000 bills on budget Android hardware |
| **Auditability** | High | Bills are never deleted; cancellations and price edits preserve immutable history |

---

## 2. Architecture Principles

1. **Everything Runs on the Phone (No Server in V1):** Zero remote API required for daily shop operations.
2. **Database Controls Prices; Barcodes Carry IDs:** `SP<id>` and `SL<id>` barcodes stay short and compact; SQLite holds authoritative pricing and sold status.
3. **Whole Paise & Whole Quantities Only:** No `double` or `REAL` columns for money or stock.
4. **Never Mutate Settled History:** `bill_items` snapshot product names and prices at sale time; `bills` cancel via status flip + reversing entries.
5. **Confirm Before Committing Voice:** Spoken phrases produce editable draft lines and never alter the cart automatically.
6. **Repository Transaction Boundary:** UI and Riverpod providers never execute raw multi-step writes; repositories wrap multi-table operations in `db.transaction(...)`.

---

## 3. System Context (C4 Level 1)

```
                 ┌─────────────────────────────────────────┐
                 │                 BillBench                 │
                 │      (Offline-First Flutter App)        │
                 └──────┬─────────────┬─────────────┬──────┘
                        │             │             │
        ┌───────────────▼──┐    ┌─────▼──────┐    ┌─▼────────────────────┐
        │ Shopkeeper /     │    │ Printers   │    │ Customer Phone       │
        │ Helper           │    │ • A4 PDF   │    │ • UPI App (upi://)   │
        │                  │    │ • BT 50x25 │    │ • Browser (Static    │
        │ Scans, weighs,   │    │   Thermal  │    │   AGPL-3.0 Bill Page │
        │ speaks, collects │    └────────────┘    │   via # fragment)    │
        └──────────────────┘                      └──────────────────────┘
```

- **Shopkeeper / Helper:** Operates all 12 screens on a single Android phone (with optional PIN guard for sensitive modules).
- **Printers:** Local A4 PDF export/print (`3 × 8` sticker sheets) or optional Bluetooth thermal roll (`50 × 25 mm`).
- **Customer Phone:** Interacts only via QR scans (`upi://pay` payment intent or static `#`-fragment Digital Bill Page) or received WhatsApp/share-sheet files.

---

## 4. Container Architecture (C4 Level 2)

```
┌──────────────────────────────────────────────────────────────────────┐
│                     Shopkeeper's Android Device                      │
│                                                                      │
│  ┌────────────────────────────────────────────────────────────────┐  │
│  │                     Flutter App (BillBench/)                     │  │
│  │                                                                │  │
│  │  ┌──────────────────────┐      ┌────────────────────────────┐  │  │
│  │  │ Screens (Widgets)    │─────▶│ State & Business Rules     │  │  │
│  │  │ Billing, Labels,     │◀─────│ Riverpod + domain/ + core/ │  │  │
│  │  │ Khata, Products,     │      │ (Totals, Split, Labels,    │  │  │
│  │  │ Reports, Settings    │      │  Voice Phrase Parser)      │  │  │
│  │  └──────────────────────┘      └─────────────┬──────────────┘  │  │
│  │                                              │                 │  │
│  │  ┌──────────────────────┐      ┌─────────────▼──────────────┐  │  │
│  │  │ Device Services      │◀────▶│ Repositories               │  │  │
│  │  │ • mobile_scanner     │      │ (Read & Write inside       │  │  │
│  │  │ • pdf / printing     │      │  SQLite Transactions)      │  │  │
│  │  │ • share_plus         │      └─────────────┬──────────────┘  │  │
│  │  │ • speech_to_text/tts │                    │                 │  │
│  │  │ • encrypted backup   │                    ▼                 │  │
│  │  └──────────────────────┘      ┌────────────────────────────┐  │  │
│  │                                │ SQLite Database (Drift)    │  │  │
│  │                                │ 11 Tables Stored on Phone  │  │  │
│  │                                └────────────────────────────┘  │  │
│  └────────────────────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────────────┘
```

---

## 5. Component Architecture (C4 Level 3)

### 5.1 Repository & Directory Structure

Matches the exact project layout defined in the specification:

```
BillBench/
├── lib/
│   ├── main.dart                      # App bootstrap, Drift init, Riverpod ProviderScope
│   ├── app/                           # Routes, light/bright-shop theme, 48 dp touch tokens
│   ├── core/                          # Money (paise formatting, budget qty), dates, errors
│   ├── l10n/                          # English + local language ARB/intl translations
│   ├── data/
│   │   ├── database/                  # Drift @DataClass/Table definitions (11 tables) & migrations
│   │   └── repositories/              # products, bills, khata, stock, labels, closing repositories
│   ├── domain/                        # Pure Dart bill, payment split, label, budget & multi-item voice parser
│   ├── services/                      # scanner, thermal/A4 printer, pdf, encrypted backup, offline STT/tts
│   └── features/
│       ├── setup/                     # First-launch shop profile, UPI ID & PIN creation
│       ├── home/                      # 4-button dashboard + daily KPIs
│       ├── products/                  # Catalog search, picture grid, product form, alias editor
│       ├── labels/                    # Weight-first label builder, price preview, PDF/thermal print
│       ├── billing/                   # Camera scanner, multi-item voice draft sheet, hold/resume cart (U5), checkout
│       ├── khata/                     # PIN guard, customer list, entry ledger, payment & itemized reminder (U4, U6)
│       ├── reports/                   # PIN guard, date-range sales, top items, daily closing (U3)
│       └── settings/                  # Language, printer setup, encrypted backup export/restore, PIN
├── test/                              # Unit (domain/core), database transaction & widget tests
├── integration_test/                  # End-to-end flows (Label -> Scan -> Pay -> Stock -> Cancel)
├── assets/                            # Local icons, fonts (offline bundled)
└── docs/                              # BB-PRD-001, BB-SRS-001, BB-ADD-001, BB-TST-001, BB-RPM-001, BB-ADR-001..012
```

---

## 6. Data Architecture (11-Table Drift Schema)

### 6.1 Entity Relationship Overview

Products and bills sit at the centre of the schema:

```
┌─────────────────┐         ┌──────────────┐         ┌─────────────────┐
│ product_aliases │────────▶│   products   │◀────────│ stock_movements │
└─────────────────┘         └──────┬───────┘         └────────┬────────┘
                                   ▲                          │
                                   │                          │
┌─────────────────┐         ┌──────┴───────┐         ┌────────▼────────┐
│     labels      │◀────────│  bill_items  │         │  khata_entries  │
└────────┬────────┘         └──────┬───────┘         └────┬────────┬───┘
         │                         │                      │        │
         │                         ▼                      │        │
┌────────▼────────┐         ┌──────────────┐              │        │
│    payments     │────────▶│    bills     │◀─────────────┘        │
└────────┬────────┘         └──────┬───────┘                       │
         │                         │                               │
         │                         ▼                               ▼
         └──────────────────▶│  customers   │◀─────────────────────┘
                             └──────────────┘

  Standalone / Operational Tables:
  • shop (id = 1 singleton: name, phone, address, upi_id, language, pin_hash)
  • day_closings (business_date UNIQUE: opening_cash, cash_out, expected_cash, counted_cash)
```

### 6.2 Schema & Indexing Summary

| Table | Role | Key Constraints & Relationships |
| :--- | :--- | :--- |
| `shop` | Singleton shop config | `CHECK (id = 1)`, salted slow `pin_hash` |
| `products` | Catalog & live stock | `unit IN ('piece','kg','litre')`, `price_paise >= 0`, `barcode UNIQUE`, `active` soft delete |
| `product_aliases` | Voice nicknames (`U1`) | FK `product_id`, `UNIQUE (product_id, alias)` |
| `labels` | Individual weighed packs | `code UNIQUE` (`SL<id>`), `qty > 0`, `price_paise` snapshot, `sold_bill_id -> bills(id)` |
| `customers` | Khata accounts | `name`, optional `phone`, optional `credit_limit_paise` |
| `bills` | Bill headers | `bill_no UNIQUE`, `status IN ('final','cancelled')`, `idx_bills_date` on `created_at` |
| `bill_items` | Immutable line snapshots | Links `bills`, `products`, nullable `labels`; stores `name_snapshot`, `qty`, `unit_price_paise`, `line_total_paise` |
| `payments` | Cash/UPI tender records | Links `bills` and/or `customers`, `method IN ('cash','upi')`, `amount_paise > 0` |
| `khata_entries` | Append-only credit ledger | Links `customers`, `bills`, `payments`; `idx_khata_customer` on `customer_id` |
| `stock_movements` | Append-only stock audit | `reason IN ('opening','purchase','sale','cancel','adjustment')` |
| `day_closings` | End-of-day cash drawer (`U3`) | `business_date UNIQUE`, opening/out/expected/counted paise |

---

## 7. Layered Separation & Transaction Engine

### 7.1 Atomic Checkout Transaction (`BillRepository.saveBill`)

```dart
Future<int> saveBill(CheckoutDraft draft) {
  return db.transaction(() async {
    // 1. Validate cart non-empty & 0 <= discount <= subtotal
    // 2. Validate cash + upi + khata == total; if khata > 0, customerId required
    // 3. Insert bills row + bill_items snapshot rows
    // 4. Insert payments (cash / upi) + positive khata_entries row (if khata > 0)
    // 5. Insert stock_movements (reason: 'sale') & update products.stock_qty
    // 6. Mark all weighed labels.sold_bill_id = newBillId
    return newBillId;
  });
}
```

### 7.2 Atomic Cancellation Transaction (`BillRepository.cancelBill`)

1. Verify shopkeeper PIN against `shop.pin_hash`.
2. Ensure `bill.status == 'final'` (prevent double-cancellation).
3. Update `bills.status = 'cancelled'`.
4. Insert positive `stock_movements` (`reason = 'cancel'`) and restore `products.stock_qty`.
5. If the bill created a positive `khata_entries` row, insert an offsetting negative `khata_entries` row.
6. Clear `labels.sold_bill_id = NULL` so unshipped weighed packs can be re-billed if needed.
7. Return cash/UPI refund summary to display to the shopkeeper.

---

## 8. Voice Billing & Barcode Resolution Design

### 8.1 Voice Billing State Machine

```
[Tap Mic] ─▶ [On-device STT (or OS fallback)] ─▶ [Split segments ("aur"/"and"/,)] ─▶ [VoicePhraseParser (domain/)]
                                                                                                │
                                     ┌──────────────────────────────────────────────────────────┴───────────────────────────┐
                                     ▼ (unclear qty/budget/item)                                                            ▼ (parsed qty or ₹-budget + term)
                          [Prompt Shopkeeper Again (V4)]                                                        [Match products + product_aliases]
                                                                                                                            │
                                                                                                           ┌────────────────┴────────────────┐
                                                                                                           ▼ (multiple hits, e.g. "chawal")  ▼ (1 match)
                                                                                                 [Show Choice List (V3)]           [Stage Draft Review Card (V2/V7)]
                                                                                                           │                                 │
                                                                                                           └────────▶ [Confirm All / Edit / Correct / Cancel]
                                                                                                                                  │
                                                                                                                   (If corrected, offer U1 alias save)
                                                                                                                                  ▼
                                                                                                                   [Add to Cart + Optional TTS Tally (U7)]
```

### 8.2 Spoken Quantity & Budget Token Table (Hindi & English)

| Spoken Phrase | Parsed Quantity / Mode |
| :--- | :--- |
| `pav kilo` | `250 g` |
| `aadha kilo` | `500 g` |
| `pauna kilo` | `750 g` |
| `ek kilo` | `1000 g` (`1 kg`) |
| `dedh kilo` | `1500 g` (`1.5 kg`) |
| `do packet` | `2 piece` |
| `20 rupaye ki cheeni` / `₹50 oil` | **Rupee-budget mode (`V6`):** nearest grams/ml at unit rate, locked at `budget_paise` |
| `aadha kilo cheeni aur do packet soap` | **Batch mode (`V7`):** 2 staged draft lines (`500 g` Sugar + `2 piece` Soap) |

---

## 9. State Management & Navigation Design

### 9.1 Billing Screen Layout (One-Screen Counter Sketch)

```text
+--------------------------------+
| New bill  [Hold] [Mic] [Search]|
| [   camera scanning window   ] |
|--------------------------------|
| Sugar 750 g             ₹33.00 |
| Soap  x2                ₹60.00 |
|--------------------------------|
| [Rice]  [Atta]  [Oil]   [More] |
| TOTAL ₹93.00        [CHECKOUT] |
+--------------------------------+
```

### 9.2 Riverpod State Boundaries

- **Catalog & Quick-Item Providers:** Reactive Drift streams (`watchActiveProducts()`, `watchLowStockCount()`).
- **CartNotifier & ParkedCartsNotifier (`flutter_riverpod`):** Holds active line items, discount, scanned `SL` label IDs (guarding duplicate label scans), and locally parked carts (`U5`) so the shopkeeper can switch between customers without losing scanned items or `SL` locks.
- **PinSessionProvider:** Gates entry to Khata, Reports, Bill Cancellation, and Backup Restore.

---

## 10. Digital Bill Page (`#`-Fragment) Architecture

1. **Client-Side Compression:** On **Scan bill**, the app serializes compact JSON (shop name, address, phone, UPI ID, bill no, date, items, discount, total, UPI due, khata added—**omitting customer phone and total khata due**), compresses it, and embeds it after `#` in a QR URL pointing to a static AGPL-3.0 web page.
2. **Zero Server Payload:** Because browsers never transmit the URL `#` fragment in HTTP requests, no customer bill lines hit the static file server.
3. **Interactive Customer Actions:** Renders shop branding prominently with BillBench header/footer, **Pay ₹X by UPI** deep-link button (when UPI amount > 0), floating **Show payment QR**, and **Share PDF** (floating QR that opens the `#`-fragment bill in the scanner's browser online with a **Download PDF** option).
4. **Long-Bill Fallback (`B6`):** When line count exceeds QR capacity (tested at 30 items), automatically offers PDF/text file sharing instead.

---

## 11. Cross-Cutting Concerns

- **Error Handling & Local Logging:** Catch storage, camera, speech, and printer errors cleanly; log diagnostics on-device **without** customer names, phone numbers, or khata notes.
- **Internationalization (`l10n`, `intl`):** ARB translation bundles for English + 1 local language (`F18`), plus `products.local_name` and `product_aliases.language`.
- **Accessibility, Icon Mode & Tally Readout (`F19`, `U7`):** Picture-first buttons (≥ 48 dp) paired with optional `flutter_tts` spoken feedback and counter total readout.
- **Backup & Restore:** Password-encrypted snapshot of all 11 tables exported via OS share/file picker; verified on clean phone restore (`T13`).

---

## 12. Technology Stack Summary

| Layer | Choice | Rationale |
| :--- | :--- | :--- |
| **Framework** | Flutter (Dart) | Single codebase, rapid counter UI iteration |
| **Database** | SQLite via `drift` + `drift_flutter` | Offline-first, typed queries, atomic transactions |
| **State Management** | `flutter_riverpod` | Keeps domain rules and calculations out of widgets |
| **Barcode Scanning** | `mobile_scanner` | Rear-camera Code 128 & EAN scanning |
| **Barcode & QR Generation** | `barcode_widget` | Renders Code 128 (`SP`/`SL`) and UPI/bill QRs |
| **PDF & Printing** | `pdf`, `printing` (+ hardware-matched BT plugin) | A4 `3 × 8` sticker sheets, bills, and `50 × 25 mm` thermal rolls |
| **Sharing** | `share_plus` | WhatsApp & OS share sheet for bills, low-stock lists, reminders |
| **Voice & Localization** | On-device offline STT (Sherpa-ONNX / Vosk) + `speech_to_text` fallback, `flutter_tts`, `flutter_localizations`, `intl` | Airplane-mode Hindi/English weight, budget & batch billing, spoken tally, translations |
| **License** | AGPL-3.0 | Open-source copyleft including Section 13 network clause |

---

> **Cross-References:** [BB-PRD-001](01_PRD_Product_Requirements_Document.md) • [BB-SRS-001](02_SRS_Software_Requirements_Specification.md) • [BB-TST-001](04_TST_Testing_Strategy.md) • [BB-ADR-001..012](06_ADR_Architecture_Decision_Records.md)
