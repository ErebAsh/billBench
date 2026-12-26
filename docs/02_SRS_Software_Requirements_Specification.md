# Software Requirements Specification (SRS)

## BillBench — Mobile Application & Static Digital Bill Page

---

| Field | Value |
| :--- | :--- |
| **Document ID** | BB-SRS-001 |
| **Version** | 1.0 |
| **Status** | Draft (Pre-Implementation Specification) |
| **Standard** | IEEE 830 / ISO/IEC/IEEE 29148 (adapted) |
| **Author** | Himanshu Raj ([@ErebAsh](https://github.com/ErebAsh)) |
| **Created** | December 2026 |
| **Platform** | Android (Flutter, low-cost device with rear camera; exact min SDK TBD on target phones) + Static Web (`#` fragment bill viewer) |
| **Framework** | Flutter / Dart + Drift (SQLite) |

---

## Table of Contents

1. [Introduction](#1-introduction)
2. [Overall Description](#2-overall-description)
3. [System Features — Functional Requirements](#3-system-features--functional-requirements)
4. [Core Logic & Domain Rules](#4-core-logic--domain-rules)
5. [Data Requirements (11-Table SQLite Schema)](#5-data-requirements-11-table-sqlite-schema)
6. [External Interface Requirements](#6-external-interface-requirements)
7. [Non-Functional Requirements](#7-non-functional-requirements)
8. [Compliance, Legal & Licensing Considerations](#8-compliance-legal--licensing-considerations)
9. [Glossary](#9-glossary)

---

## 1. Introduction

### 1.1 Purpose

This Software Requirements Specification defines the complete functional, data, interface, and non-functional requirements for **BillBench**, translating the product goals from [BB-PRD-001](01_PRD_Product_Requirements_Document.md) into testable engineering specifications.

### 1.2 Scope

The BillBench Version 1.0 system consists of:
- A **single offline-first Flutter Android application** backed by a local 11-table SQLite database via Drift, with no backend server.
- A **static client-side Digital Bill Page** (also AGPL-3.0) that reconstructs bills on the customer's phone browser directly from a compressed URL `#` fragment.

Explicitly excluded from Version 1.0:
- Server-side databases, multi-device sync, automated UPI payment verification, GST tax invoice/return filing, lending/interest calculation, weighing-scale hardware integration, and iOS distribution.

### 1.3 Definitions, Acronyms, and Abbreviations

| Term | Definition |
| :--- | :--- |
| **Paise** | 1/100th of an Indian Rupee (`₹1.00 = 100 paise`), stored as `INTEGER` to eliminate floating-point rounding drift |
| **Khata** | Customer credit book; balance is always computed as the sum of `khata_entries` |
| **SP Code** | Shop-packed product barcode formatted as `SP` + product ID (Code 128) |
| **SL Code** | Weighed/measured pack barcode formatted as `SL` + label ID (Code 128) |
| **NPCI** | National Payments Corporation of India (`upi://pay` Linking Specification 1.6) |
| **AGPL-3.0** | GNU Affero General Public License v3 |
| **DPDP Rules 2025** | India's Digital Personal Data Protection Rules, 2025 |

### 1.4 References

- **PRD:** [BB-PRD-001](01_PRD_Product_Requirements_Document.md)
- **ADD:** [BB-ADD-001](03_ADD_Architecture_Design_Document.md)
- **TST:** [BB-TST-001](04_TST_Testing_Strategy.md)
- **SEC:** [BB-SEC-001](../SECURITY.md)
- **NPCI UPI Linking Specification 1.6** (November 2017)

---

## 2. Overall Description

### 2.1 Product Perspective

BillBench runs 100% locally on a single Android phone. All product catalogs, weighed labels, bills, payments, khata entries, stock movements, product aliases, and daily closings live in SQLite on-device. Speech recognition prefers an on-device offline model (with OS speech recognition as fallback where needed); the only optional network interactions are OS speech fallback (device-dependent), sharing via Android's share sheet (e.g., WhatsApp), and a customer opening a Digital Bill QR URL in their own mobile browser.

### 2.2 System Context Diagram

```
┌──────────────────────────────────────────────────────────┐
│                 Shopkeeper's Android Phone               │
│                                                          │
│  ┌────────────────┐     ┌─────────────────────────────┐  │
│  │ Flutter Screens │────▶│ Domain Rules & Riverpod     │  │
│  │ (12 Screens)    │◀────│ (Paise Math, Voice, Split)  │  │
│  └────────────────┘     └──────────────┬──────────────┘  │
│                                        │                 │
│  ┌────────────────┐     ┌──────────────▼──────────────┐  │
│  │ Device Services │◀───▶│ Drift Repositories (SQLite) │  │
│  │ Camera, Speech, │     │ 11 Tables + Atomic Txns     │  │
│  │ PDF, BT Printer │     └─────────────────────────────┘  │
│  └────────┬────────┘                                     │
└───────────┼──────────────────────────────────────────────┘
            │ Optional Share / QR Scan
            ▼
┌──────────────────────────────────────────────────────────┐
│  Customer Phone (Browser + UPI App)                      │
│  • Opens static Digital Bill Page (#compressed-payload)  │
│  • Scans upi://pay QR (shopkeeper verifies receipt)      │
└──────────────────────────────────────────────────────────┘
```

### 2.3 Operating Environment

| Parameter | Specification |
| :--- | :--- |
| **Target Device** | Low-cost Android smartphone with a rear camera (minimum Android version to be selected & recorded in Phase 4) |
| **Framework** | Flutter (Dart) with `drift`, `flutter_riverpod`, `mobile_scanner`, `barcode_widget`, `pdf`, `printing`, `share_plus`, `flutter_tts`, `speech_to_text`, `intl`, `flutter_localizations` |
| **Connectivity** | Zero internet required for all Must features except bill sharing and customer UPI/web page opening |
| **Hardware Accessories** | A4 printer/sticker sheets (`3 × 8` layout); optional Bluetooth thermal printer (`50 × 25 mm` rolls) |

### 2.4 Constraints

1. **No Server in Version 1:** Zero cloud backend or user accounts.
2. **Integer-Only Currency & Whole-Number Quantities:** Money is stored in `INTEGER` paise; quantities are stored in whole pieces, grams (`g`), or millilitres (`ml`).
3. **Immutable Audit History:** Finalized bills cannot be edited or deleted; cancelling sets `status = 'cancelled'` and records reversing stock and khata entries.
4. **Manual UPI Verification:** BillBench never polls banks or payment gateways; the shopkeeper verifies receipt externally before confirming **Payment received**.

---

## 3. System Features — Functional Requirements

### 3.1 Shop Setup & Catalog (`F1–F3`, `U2`)

**REQ-F1: Shop Profile & Configuration** (`Must`)
- **Input:** Shop name, phone, address, UPI ID, default language (`en` or local), shopkeeper PIN.
- **Processing:** Stores single row (`id = 1`) in `shop`; hashes PIN using salted, slow hash into `pin_hash`.
- **Acceptance:** Saved shop details appear on printed/digital bills and UPI QRs.

**REQ-F2: Product Lifecycle Management** (`Must`)
- **Input:** `name`, optional `local_name`, `unit` (`piece`, `kg`, `litre`), `price_paise >= 0`, optional unique `barcode`, initial `stock_qty`, `low_stock_qty`, optional `image_path`.
- **Processing:** Supports add, edit, and soft-deactivation (`active = 0`).
- **Acceptance:** Editing a product's name or price does **not** alter `name_snapshot`, `unit_price_paise`, or `line_total_paise` on historical `bill_items` or existing `labels` (`T11`).

**REQ-F3: Manufacturer Barcode Reuse** (`Must`)
- **Input:** Existing EAN/UPC/Code 128 barcode scanned via camera or entered in Product Form.
- **Acceptance:** Scanning that manufacturer barcode during billing resolves and adds the saved product.

**REQ-U2: Quick Product Setup via Scan or Voice** (`Upgrade`, Phase 12)
- **Input:** Unknown scanned barcode (`T5`) or spoken item with no product match.
- **Processing:** Opens pre-filled Product Form for review.
- **Acceptance:** New product is persisted **only** after explicit shopkeeper review and save.

### 3.2 Weight-First Labelling & Printing (`F4–F6`)

**REQ-F4: Weighed / Measured Pack Label Creation** (`Must`)
- **Input:** Product (`kg`, `litre`, or `piece`), weight/quantity (e.g., `750 g`), copy count.
- **Processing:** Generates a unique `SL` + label ID Code 128 code per copy (printing $N$ copies creates $N$ distinct `labels` rows and codes). Stores computed `price_paise` snapshot on each label row.
- **Acceptance:** Label displays shop name, item name, quantity, rate, computed price, packing date, Code 128 barcode (with blank quiet-zone margins), and human-readable code.

**REQ-F5: A4 Sticker Sheet PDF Export** (`Must`)
- **Processing:** Arranges labels on an A4 PDF grid (`3 columns × 8 rows`, configurable margins matched to sheet, rendered at 100% scale).
- **Acceptance:** Exported and printed codes scan accurately with the BillBench camera scanner (`T14`).

**REQ-F6: Bluetooth Thermal Label Printing** (`Should`)
- **Processing:** Formats `50 × 25 mm` labels using a printer plugin matched to the tested thermal printer hardware.
- **Acceptance:** At least one tested thermal printer model prints scannable labels (`T14`).

### 3.3 Camera Scanning, Voice Billing, Hold Cart & Management (`F7–F9`, `V1–V7`, `U1`, `U5`, `U7`)

**REQ-F7: Camera Barcode Scanning into Cart** (`Must`)
- **Processing:** Evaluates scanned code:
  - Manufacturer barcode or `SP<id>`: adds `1` unit at current `products.price_paise` (repeat scan increments quantity, `T3`).
  - `SL<id>`: checks `labels.sold_bill_id`; if `NULL`, adds that exact weighed pack once at `labels.price_paise`; if already sold, refuses scan (`T4`).
  - Unknown code: offers quick product registration (`T5`).

**REQ-F8: Non-Barcode Item Entry** (`Must`)
- **Processing:** Provides search bar and quick-tap picture/item buttons on Billing screen.
- **Acceptance:** Shopkeeper can add any unlabelled item in **≤ 3 taps**.

**REQ-F9: Cart Editing & Discounts** (`Must`)
- **Processing:** Supports quantity edits, line removal, and bill-level `discount_paise`.
- **Acceptance:** Subtotal and total recalculate immediately; `discount_paise <= subtotal_paise` (`T8`) and `total_paise >= 0`.

**REQ-V1..V7, REQ-U1 & REQ-U7: Voice Billing with Confirmation, Budget Mode, Batching & Tally Readout** (`Must` for V1 architecture / Phase 11–12)
- **REQ-V1:** Parse spoken Hindi or English item + quantity phrases (e.g., `pav kilo` → `250 g`, `aadha kilo` → `500 g`, `pauna kilo` → `750 g`, `ek kilo` → `1 kg`, `dedh kilo` → `1.5 kg`, `do packet` → `2 pieces`), preferring an on-device offline speech recognizer so voice works in airplane mode.
- **REQ-V2:** Never insert directly into cart; render an editable draft review line/card showing product, quantity, and computed price for explicit **Confirm**, **Correct**, or **Cancel**.
- **REQ-V3:** When multiple products match (e.g., `"chawal"`), present a selection list of all matching rice products.
- **REQ-V4:** If quantity or item is ambiguous, re-prompt; never guess a quantity silently.
- **REQ-V5:** All billing functions remain 100% usable with the microphone off.
- **REQ-V6 (Rupee-Budget Loose Billing):** Parse amount-first phrases (`"20 rupaye ki cheeni"`, `"₹50 oil"`) for `kg`/`litre` items where `price_paise > 0`, computing nearest whole gram/ml quantity via `qtyFromBudgetPaise` and locking `line_total_paise = budget_paise` (`T15`).
- **REQ-V7 (Multi-Item Continuous Voice Batching):** Split pause- or conjunction-separated utterances (`"aur"`, `"and"`, commas) into multiple draft lines inside one batch review sheet (`Confirm All`, edit/correct individual lines, or cancel) (`T16`).
- **REQ-U1:** When a shopkeeper corrects a matched product, offer to store the spoken term in `product_aliases` (supports multiple products per alias; owner can delete bad aliases).
- **REQ-U7 (Spoken Counter Tally Mode):** Optional `flutter_tts` concise audio readout on confirmed voice lines and final bill total so helpers and customers hear amounts without reading the screen.

**REQ-U5: Hold / Park Cart** (`Upgrade`, Phase 10)
- **Processing:** Parks the active cart (lines, customer, discount, and active `SL` label references) in local app state/storage so the shopkeeper can open a clean bill for a waiting customer and resume the parked cart later.
- **Acceptance:** Resuming a parked cart restores every line and active `SL` label duplicate-scan lock (`T17`).

### 3.4 Checkout, Split Payment, UPI QR & Cancellation (`F10–F11`)

**REQ-F10: Split Tender Checkout** (`Must`)
- **Input:** `cash_paise`, `upi_paise`, `khata_paise`, optional `customer_id`.
- **Validation:** `cash_paise + upi_paise + khata_paise == total_paise` (`T7`). If `khata_paise > 0`, a valid `customer_id` is mandatory (`T6`).
- **Processing:** Executes all inserts/updates inside one SQLite transaction (`T9`).

**REQ-F11: Dynamic UPI Payment QR** (`Must`)
- **Processing:** Generates QR payload `upi://pay?pa=<UPI ID>&pn=<shop name>&am=<amount>&cu=INR&tn=<bill number>` (plus `tr` when needed for merchant accounts), URL-encoding every field per NPCI Spec 1.6.
- **Acceptance:** Standard UPI apps read payee and exact amount. Shopkeeper manually confirms receipt before finalizing.

**REQ-CANCEL: PIN-Gated Bill Cancellation** (`Must`)
- **Processing:** Prompts for shopkeeper PIN. Updates `bills.status = 'cancelled'`, inserts reversing `stock_movements` (`reason = 'cancel'`), inserts negative reversing `khata_entries` if bill had khata debt (`T10`), and displays any cash/UPI amount to return to the customer.

### 3.5 Digital Khata, Stock, Reports, Closing & Backup (`F12–F19`, `U3–U4`, `U6`)

- **REQ-F12 (Must):** Customer CRUD + ledger view (PIN-locked). Balance = `SUM(khata_entries.amount_paise)`. Repayments insert a `payments` row and negative `khata_entries` row. Customer personal details removable once balance = `0`.
- **REQ-F13 (Must):** Stock updates via `stock_movements` (`opening`, `purchase`, `sale`, `cancel`, `adjustment`). Allows sale with warning if `stock_qty` drops below zero.
- **REQ-F14 (Should):** Low-stock list (`stock_qty <= low_stock_qty` and `active = 1`), shareable via OS share sheet.
- **REQ-F15 (Should):** Share bill as PDF or formatted text via `share_plus`.
- **REQ-F16 (Should):** Daily and date-range sales reports (PIN-locked), reconciled strictly against `bills` (`status = 'final'`) and `payments`.
- **REQ-F17 (Must):** Password-encrypted backup export and clean-device restore (`T13`), PIN-locked on restore, with weekly backup reminder.
- **REQ-F18 (Should):** English plus one local language (`l10n`, `intl`) across all main screens.
- **REQ-F19 (Could):** Picture-driven Icon Mode with `flutter_tts` voice prompts.
- **REQ-U3 (Phase 20):** Daily closing (`day_closings`) computing `expected_cash_paise = opening_cash_paise + cash_received_paise - cash_paid_out_paise` (including cash khata repayments).
- **REQ-U4 (Phase 18):** Owner-triggered khata reminder message + UPI QR image via OS share sheet.
- **REQ-U6 (Itemized Khata Slip, Phase 18):** Shareable khata statements and reminders include dated bill item summaries (`bill_items` joined via `khata_entries.bill_id`) alongside repayments so customers see exactly what each credit charge covered (`T18`).

### 3.6 Static Digital Bill Page (`B1–B6`)

- **REQ-B1..B6:** Static AGPL-3.0 HTML/JS viewer decodes compressed bill data from the URL `#` fragment client-side (zero server transmission), shows shop name prominently with BillBench header/footer branding, renders **Pay by UPI** button (when UPI due > 0), floating **Show payment QR**, and **Share PDF** (opens a scannable QR that, with internet, opens the bill in the scanning phone's browser with a **Download PDF** option). Bills with 30+ items fall back gracefully to file sharing (`B6`). Excludes customer phone numbers and total khata dues.

---

## 4. Core Logic & Domain Rules

### 4.1 Barcode Resolution Matrix

| Case | Code Prefix / Type | Scan Behaviour |
| :--- | :--- | :--- |
| Packed product with printed barcode | Manufacturer's code | Add 1 unit at current `products.price_paise` |
| Shop's own packed item | `SP` + product ID (Code 128) | Add 1 unit at current `products.price_paise` |
| Weighed / measured pack | `SL` + label ID (Code 128) | Add pack once at `labels.price_paise`; block if `sold_bill_id != NULL` |
| Unknown barcode | Any unrecognized string | Offer to add a new product |

### 4.2 Exact Line-Total & Rupee-Budget Rounding Functions

```dart
int lineTotalPaise(int pricePaise, int qty, String unit) {
  if (unit == 'piece') return pricePaise * qty;
  return (pricePaise * qty + 500) ~/ 1000;
}

/// Computes nearest grams/ml for an amount-first order (e.g., "₹20 cheeni").
/// Caller locks the line total at [budgetPaise]; requires pricePaise > 0.
int qtyFromBudgetPaise(int budgetPaise, int pricePaise) {
  assert(pricePaise > 0 && budgetPaise > 0);
  return (budgetPaise * 1000 + (pricePaise ~/ 2)) ~/ pricePaise;
}
```

### 4.3 Atomic Bill-Save Transaction Sequence

1. Verify `cart.isNotEmpty` and `0 <= discountPaise <= subtotalPaise`.
2. Verify `cashPaise + upiPaise + khataPaise == totalPaise`; if `khataPaise > 0`, require `customerId != null`.
3. Insert `bills` header and all `bill_items` rows (capturing `name_snapshot`, `unit_price_paise`, `line_total_paise`).
4. Insert `payments` rows (`cash` and/or `upi`) and positive `khata_entries` row (if `khataPaise > 0`).
5. Insert `stock_movements` (`reason = 'sale'`, negative `qty_change`) and decrement `products.stock_qty` (warn if `< 0`, do not block).
6. Set `labels.sold_bill_id = bill.id` for all weighed labels in cart.

---

## 5. Data Requirements (11-Table SQLite Schema)

All persistence uses SQLite with `PRAGMA foreign_keys = ON;`. Money is stored as integer paise (`INTEGER`), quantities as whole numbers (`pieces`, `g`, `ml`), and timestamps as ISO-8601 `TEXT`.

```sql
PRAGMA foreign_keys = ON;

CREATE TABLE shop (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  name TEXT NOT NULL, phone TEXT, address TEXT, upi_id TEXT,
  language TEXT NOT NULL DEFAULT 'en', pin_hash TEXT
);

CREATE TABLE products (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL, local_name TEXT,
  unit TEXT NOT NULL CHECK (unit IN ('piece','kg','litre')),
  price_paise INTEGER NOT NULL CHECK (price_paise >= 0),
  barcode TEXT UNIQUE,
  stock_qty INTEGER NOT NULL DEFAULT 0,
  low_stock_qty INTEGER NOT NULL DEFAULT 0,
  image_path TEXT, active INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE labels (
  id INTEGER PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  product_id INTEGER NOT NULL REFERENCES products(id),
  qty INTEGER NOT NULL CHECK (qty > 0),
  price_paise INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  sold_bill_id INTEGER REFERENCES bills(id)
);

CREATE TABLE customers (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL, phone TEXT, credit_limit_paise INTEGER
);

CREATE TABLE bills (
  id INTEGER PRIMARY KEY,
  bill_no TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL,
  customer_id INTEGER REFERENCES customers(id),
  subtotal_paise INTEGER NOT NULL,
  discount_paise INTEGER NOT NULL DEFAULT 0,
  total_paise INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'final' CHECK (status IN ('final','cancelled'))
);

CREATE TABLE bill_items (
  id INTEGER PRIMARY KEY,
  bill_id INTEGER NOT NULL REFERENCES bills(id),
  product_id INTEGER NOT NULL REFERENCES products(id),
  label_id INTEGER REFERENCES labels(id),
  name_snapshot TEXT NOT NULL,
  qty INTEGER NOT NULL,
  unit_price_paise INTEGER NOT NULL,
  line_total_paise INTEGER NOT NULL
);

CREATE TABLE payments (
  id INTEGER PRIMARY KEY,
  bill_id INTEGER REFERENCES bills(id),
  customer_id INTEGER REFERENCES customers(id),
  method TEXT NOT NULL CHECK (method IN ('cash','upi')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  paid_at TEXT NOT NULL
);

CREATE TABLE khata_entries (
  id INTEGER PRIMARY KEY,
  customer_id INTEGER NOT NULL REFERENCES customers(id),
  bill_id INTEGER REFERENCES bills(id),
  payment_id INTEGER REFERENCES payments(id),
  amount_paise INTEGER NOT NULL,
  created_at TEXT NOT NULL, note TEXT
);

CREATE TABLE stock_movements (
  id INTEGER PRIMARY KEY,
  product_id INTEGER NOT NULL REFERENCES products(id),
  qty_change INTEGER NOT NULL,
  reason TEXT NOT NULL CHECK (reason IN ('opening','purchase','sale','cancel','adjustment')),
  bill_id INTEGER REFERENCES bills(id),
  created_at TEXT NOT NULL
);

CREATE INDEX idx_bills_date ON bills(created_at);
CREATE INDEX idx_khata_customer ON khata_entries(customer_id);

CREATE TABLE product_aliases (
  id INTEGER PRIMARY KEY,
  product_id INTEGER NOT NULL REFERENCES products(id),
  alias TEXT NOT NULL,
  language TEXT NOT NULL,
  UNIQUE (product_id, alias)
);

CREATE TABLE day_closings (
  id INTEGER PRIMARY KEY,
  business_date TEXT NOT NULL UNIQUE,
  opening_cash_paise INTEGER NOT NULL,
  cash_out_paise INTEGER NOT NULL DEFAULT 0,
  expected_cash_paise INTEGER NOT NULL,
  counted_cash_paise INTEGER NOT NULL,
  note TEXT
);
```

---

## 6. External Interface Requirements

- **User Interface:** Minimum 48 dp touch targets, bright-light contrast, 12 screens (`Setup` through `Settings`), optional Icon Mode with `flutter_tts`.
- **Hardware Interfaces:** Android rear camera (`mobile_scanner`), microphone (on-device offline STT primary + `speech_to_text` fallback), optional Bluetooth thermal label/receipt printer (`50 × 25 mm`).
- **Software Interfaces:** Android OS Share Sheet (`share_plus`), installed UPI apps (`upi://pay?...` intent), mobile web browsers for Digital Bill Page.

---

## 7. Non-Functional Requirements

*(All entries below are design targets to measure during testing and pilot phases, not measured results.)*

| Area | Target Specification |
| :--- | :--- |
| **Speed** | Scanned item appears in cart within **1 second** |
| **Capacity** | Supports **2,000 products** and **10,000 bills** without visible UI lag |
| **Reliability** | A bill is saved **completely or not at all** (atomic SQLite transaction) |
| **Offline** | All **Must** features except sharing and customer UPI/web payment operate with **zero internet** |
| **Usability** | Touch targets **≥ 48 dp**; readable in bright shop light |
| **Compatibility** | Runs on a **low-cost Android phone with a rear camera** (exact min SDK chosen and recorded in Phase 4) |
| **Maintainability** | Billing, rounding, split payment, and khata balance logic covered by unit tests |

---

## 8. Compliance, Legal & Licensing Considerations

1. **AGPL-3.0 Licensing:** Released under GNU Affero General Public License v3.0 (`LICENSE`, source headers, package/font/icon compatibility audit, About screen source/licence link).
2. **DPDP Rules, 2025:** Business obligations phase in through May 2027; requires legal review prior to public launch.
3. **NPCI UPI Linking Spec 1.6:** Verify latest spec updates and test `pa`, `pn`, `am`, `cu=INR`, `tn`, and `tr` across personal and merchant UPI IDs before release.
4. **Pre-Packed Labelling Laws:** Verify local legal labelling requirements before commercial retail label usage.

---

## 9. Glossary

- **Bill Snapshot:** `name_snapshot` and `unit_price_paise` copied onto `bill_items` so historical receipts remain immutable across catalog price edits.
- **Correction Learning (`U1`):** Saving a user-corrected spoken word into `product_aliases` after explicit confirmation.
- **Digital Bill Page:** Static AGPL-3.0 web page reconstructing a customer's bill client-side from compressed `#` fragment data.
- **Khata:** Customer credit ledger where outstanding balance equals `SUM(khata_entries.amount_paise)`.

---

> **Traceability:** Every `F1–F19`, `V1–V7`, `U1–U7`, and `B1–B6` requirement maps directly to test cases in [BB-TST-001](04_TST_Testing_Strategy.md) and phases in [BB-RPM-001](05_RPM_Project_Roadmap_Sprint_Plan.md).
