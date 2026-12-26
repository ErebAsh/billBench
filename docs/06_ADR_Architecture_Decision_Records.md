# Architecture Decision Records (ADRs)

## BillBench — Key Technical & Product Architecture Decisions

---

| Field | Value |
| :--- | :--- |
| **Document ID** | BB-ADR-001 to BB-ADR-012 |
| **Version** | 1.0 |
| **Status** | Accepted (Working Design Decisions) |
| **Author** | Himanshu Raj ([@ErebAsh](https://github.com/ErebAsh)) |
| **Created** | December 2026 |

---

## Table of Contents

- [ADR-001: Single Offline-First Flutter App (No Backend Server in V1)](#adr-001-single-offline-first-flutter-app-no-backend-server-in-v1)
- [ADR-002: SQLite via Drift with 11 Relational Tables & Atomic Transactions](#adr-002-sqlite-via-drift-with-11-relational-tables--atomic-transactions)
- [ADR-003: Riverpod (`flutter_riverpod`) for State Management](#adr-003-riverpod-flutter_riverpod-for-state-management)
- [ADR-004: Whole Paise Integer Money & Whole-Number Quantities](#adr-004-whole-paise-integer-money--whole-number-quantities)
- [ADR-005: Compact ID Barcodes (`SP`/`SL` Code 128) Instead of Embedded Prices](#adr-005-compact-id-barcodes-spsl-code-128-instead-of-embedded-prices)
- [ADR-006: Immutable Bills & Append-Only Khata / Stock Ledgers](#adr-006-immutable-bills--append-only-khata--stock-ledgers)
- [ADR-007: A4 Sticker Sheet PDF as Primary Label Print Output](#adr-007-a4-sticker-sheet-pdf-as-primary-label-print-output)
- [ADR-008: On-Device Voice Billing, Confirmation Gate & `product_aliases` Learning](#adr-008-on-device-voice-billing-confirmation-gate--product_aliases-learning)
- [ADR-009: NPCI UPI QR with Manual Shopkeeper Confirmation](#adr-009-npci-upi-qr-with-manual-shopkeeper-confirmation)
- [ADR-010: Salted Slow-Hash PIN Lock & Password-Encrypted Local Backups](#adr-010-salted-slow-hash-pin-lock--password-encrypted-local-backups)
- [ADR-011: Serverless Digital Bill Page via URL `#`-Fragment Compression](#adr-011-serverless-digital-bill-page-via-url--fragment-compression)
- [ADR-012: GNU Affero General Public License v3.0 (AGPL-3.0)](#adr-012-gnu-affero-general-public-license-v30-agpl-30)

---

## ADR-001: Single Offline-First Flutter App (No Backend Server in V1)

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
Small neighbourhood grocery shops frequently operate in areas with unreliable mobile data and cannot pause counter billing when the network drops. Maintaining a cloud backend also introduces hosting costs, account onboarding friction, and continuous data-protection obligations for a solo developer.

### Decision
Build BillBench as a **single offline-first Flutter Android application** with **no server in Version 1**. All Must features (products, labels, billing, khata, stock, reports, backup export/restore) execute completely locally on one smartphone.

### Consequences

#### Positive
- Billing works identically in airplane mode (`T12`).
- Zero server infrastructure cost (`₹0` cloud bill) and faster solo delivery across 27 phases.
- Minimal external privacy exposure because customer khata records stay on the owner's phone.

#### Negative
- No multi-device or multi-branch live sync in Version 1.
- Device theft or hardware damage can lose data unless the shopkeeper exports encrypted backups regularly.

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Cloud-first POS API** | Billing stops when mobile network drops; adds hosting cost and server security burden |
| **Native Kotlin-only app** | Flutter enables rapid UI development and keeps cross-platform code reuse open if ever needed later |

---

## ADR-002: SQLite via Drift with 11 Relational Tables & Atomic Transactions

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
Checkout touches up to six tables simultaneously (`bills`, `bill_items`, `payments`, `khata_entries`, `stock_movements`, `products`, `labels`). If the app crashes or the battery dies mid-save, partial writes would corrupt stock counts or customer dues.

### Decision
Use **SQLite through `drift` and `drift_flutter`** with `PRAGMA foreign_keys = ON;`, relational constraints (`CHECK`, `UNIQUE`, `REFERENCES`), indexes on date and customer queries, and `db.transaction(...)` wrapping all multi-table writes.

### Consequences

#### Positive
- Guarantees all-or-nothing bill commits (`T9`).
- Typed Dart queries, compile-time schema verification, and structured migrations preserve existing shop data across app upgrades.
- Easily handles the target 2,000 products and 10,000 bills on budget phones.

#### Negative
- Requires `drift_dev` / `build_runner` code generation during development.

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **NoSQL / Hive / SharedPreferences** | Lacks relational foreign keys, SQL constraints, and multi-entity ACID transactions |
| **Raw `sqflite` SQL strings** | Higher risk of runtime typo bugs and manual migration boilerplate |

---

## ADR-003: Riverpod (`flutter_riverpod`) for State Management

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
BillBench needs clean separation between Flutter screens (many with large ≥ 48 dp touch buttons or Icon Mode) and core billing, split-tender, and voice parsing rules so business logic can be unit-tested independently.

### Decision
Use **`flutter_riverpod`** to connect Drift repositories and pure `domain/` calculators to UI screens, keeping calculation logic strictly outside widget trees.

### Consequences

#### Positive
- Business rules and totals are testable cleanly without fragile widget state coupling.
- Reactive Drift streams propagate stock, cart, and khata updates across Home, Billing, and Customer views automatically.

#### Negative
- Slight learning curve compared to `setState` for contributors new to Riverpod.

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **`setState` inside screens** | Mixes money and transaction logic into widgets; hard to test and maintain |
| **GetX** | Tight framework coupling and weaker compile-time safety |

---

## ADR-004: Whole Paise Integer Money & Whole-Number Quantities

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
Weighted items like `333 g` at `₹60/kg` or `750 g` at `₹44/kg` must calculate down to the exact paisa without IEEE-754 floating-point drift (e.g., `0.1 + 0.2 != 0.3`), which causes ledger mismatches across thousands of bills and khata entries.

### Decision
Store all currency values as **whole integer paise** (`price_paise`, `amount_paise`, `total_paise`) and all quantities as **whole integers** (`pieces`, `grams`, or `millilitres`). Compute weighted line totals with integer round-half-up:
```dart
(pricePaise * qty + 500) ~/ 1000
```

### Consequences

#### Positive
- Eliminates floating-point rounding errors across bills, split payments, khata sums, and daily cash closing.
- Makes unit verification (`T1`, `T2`) deterministic and exact.

#### Negative
- Display layers must format paise into `₹` strings (`core/` helper) consistently everywhere.

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **SQLite `REAL` / Dart `double` rupees** | Introduces binary floating-point representation drift in cumulative ledgers |

---

## ADR-005: Compact ID Barcodes (`SP`/`SL` Code 128) Instead of Embedded Prices

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
Loose weighed goods and shop-packed items need scannable Code 128 barcodes on small labels (`50 × 25 mm` or `3 × 8` A4 stickers). Embedding names and prices inside the barcode string makes barcodes wide and dense, reducing scan reliability on low-cost phone cameras.

### Decision
Barcodes encode **only compact identifiers**—`SP<product_id>` for shop-packed items, `SL<label_id>` for weighed packs, or the manufacturer's existing barcode—while **SQLite remains the source of truth** for item names, weights, prices, and sold status. Printing multiple copies of a weighed label generates separate `SL` codes.

### Consequences

#### Positive
- Barcodes remain short, clean, and easy to scan on budget cameras with proper quiet-zone margins.
- Each `SL` label tracks `sold_bill_id`, preventing accidental double-billing of a weighed pack (`T4`).
- Changing a product's price updates `SP` scans automatically while preserving the printed snapshot price on existing `SL` labels (`T11`).

#### Negative
- Labels created on one phone are meaningful only in that phone's database (addressed via backup/restore).

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Encode product + price + weight directly in barcode** | Produces dense, harder-to-scan barcodes and cannot prevent double-scanning the same weighed pack |

---

## ADR-006: Immutable Bills & Append-Only Khata / Stock Ledgers

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
In small shops, product prices fluctuate, bills occasionally need cancellation, and customer credit disputes arise over missing or altered entries. Allowing edits to old bills or direct typing of a customer's total balance destroys auditability.

### Decision
- Store `name_snapshot`, `unit_price_paise`, and `line_total_paise` inside `bill_items` so catalog updates never alter past bills (`F2`, `T11`).
- Never delete finalized bills: cancellation updates `bills.status = 'cancelled'` (behind PIN) and appends reversing `stock_movements` (`reason = 'cancel'`) and negative `khata_entries` (`T10`).
- Derive customer khata balances strictly as `SUM(khata_entries.amount_paise)` (`F12`).

### Consequences

#### Positive
- Every rupee of customer balance and every unit of stock movement is fully traceable to dated entries.
- Eliminates accidental silent mutation of historical sales reports.

#### Negative
- Slightly higher storage growth over years (negligible at 10,000-bill scale in SQLite).

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Editable balance field on `customers` / hard `DELETE` on bills** | Impossible to trace credit disputes or audit stock discrepancies |

---

## ADR-007: A4 Sticker Sheet PDF as Primary Label Print Output

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
Bluetooth thermal label printers cost `₹1,500–₹6,000` and vary widely in command languages (ESC/POS, TSPL, CPCL) and Flutter plugin compatibility. Requiring a thermal printer for Version 1 would block shopkeepers and add hardware risk.

### Decision
Make **A4 PDF sticker sheets (`3 columns × 8 rows`, `F5`)** the `Must` printing path using `pdf` and `printing`, and treat **Bluetooth thermal printing (`50 × 25 mm`, `F6`)** as a `Should` capability wired to a plugin only after testing specific target hardware.

### Consequences

#### Positive
- Any shopkeeper can print labels at a local print shop or office printer for `₹200–₹600` in sticker sheets.
- De-risks Version 1 delivery if a specific Bluetooth thermal plugin behaves poorly.

#### Negative
- A4 sheets require pre-printing batches rather than single on-demand labels unless a thermal printer is paired.

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Thermal printer mandatory in V1** | High hardware cost barrier and plugin compatibility risk |

---

## ADR-008: On-Device Voice Billing, Confirmation Gate & `product_aliases` Learning

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
Shopkeepers want to bill loose goods quickly by speaking single or multi-item phrases (*"aadha kilo cheeni aur ₹20 ki dal"*, `"pav kilo"`, `"do packet"`), which is BillBench's headline V1 feature. However, noisy shop environments and regional accents cause speech recognition errors, and OS `speech_to_text` offline availability varies across phones.

### Decision
Prefer an **on-device offline speech recognizer** (e.g., bundled Sherpa-ONNX / Vosk Hindi+English small model, with OS `speech_to_text` as fallback) gated by strict safety rules (`V1–V7`, `U1`, `U7`):
1. Spoken phrases support weight/piece orders (`V1`), rupee-budget loose orders (`V6`, locked at `budget_paise`), and conjunction-split multi-item batches (`V7`).
2. Parsed items stage an editable **draft review card** showing matched product, quantity, and price—never added to cart without explicit tap confirmation (`V2`).
3. Multiple matches (e.g., `"chawal"`) present a selection list (`V3`); unclear quantities re-prompt without guessing (`V4`).
4. Confirming a corrected match offers to save the spoken word in `product_aliases` (`U1`, owner-deletable), with optional `flutter_tts` counter tally readout (`U7`).
5. Manual search and quick buttons always work with the mic off (`V5`).

### Consequences

#### Positive
- Prevents silent wrong weights or wrong products from slipping into customer bills.
- Adapts naturally to each shopkeeper's local vocabulary over time.

#### Negative
- Requires an extra confirmation tap per spoken item and upfront testing across 50+ phrases on target low-cost phones.

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Auto-commit recognized speech straight to cart** | Unacceptable billing error risk in noisy shop conditions |

---

## ADR-009: NPCI UPI QR with Manual Shopkeeper Confirmation

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
Automated UPI payment verification requires integrating payment gateways, merchant KYC onboarding, webhooks, and internet connectivity—which contradicts offline-first operation and triggers payment intermediary complexity.

### Decision
Generate standard NPCI UPI Intent QRs (`upi://pay?pa=...&pn=...&am=...&cu=INR&tn=...` plus `tr` where needed for merchant IDs per NPCI Linking Spec 1.6). Keep payment status pending until the shopkeeper checks receipt in their bank/UPI app and taps **Payment received**.

### Consequences

#### Positive
- Works offline on the shopkeeper's phone with zero payment gateway fees, zero KYC friction, and no custodial money handling.
- Compatible with standard personal and merchant UPI IDs (subject to multi-app verification in Phase 14).

#### Negative
- Shopkeeper must visually verify the UPI notification/credit before tapping confirm.

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Payment gateway API callbacks** | Requires internet, merchant onboarding, transaction fees, and server infrastructure |

---

## ADR-010: Salted Slow-Hash PIN Lock & Password-Encrypted Local Backups

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
BillBench runs on a shared counter phone (used by both the shop owner and family helpers) and stores customer names, optional phone numbers, and credit balances without a cloud database.

### Decision
- Store a **salted, slow hash** of the shopkeeper's PIN (`shop.pin_hash`) to gate Khata, Reports, Bill Cancellation, and Backup Restore.
- Make customer phone numbers optional, allow personal detail deletion once dues settle, and provide **password-encrypted backup export** with a weekly reminder and clear warning that lost passwords cannot be recovered.

### Consequences

#### Positive
- Helpers can bill quickly on the counter without viewing sensitive khata ledgers, cancelling bills, or wiping data via restore.
- Protects against phone loss/damage (`T13`) without needing cloud servers.

#### Negative
- If a shopkeeper forgets both their backup password and loses the phone, backups cannot be decrypted.

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Plaintext PIN or unencrypted JSON/SQLite export** | Exposes customer credit ledgers and allows trivial tampering |

---

## ADR-011: Serverless Digital Bill Page via URL `#`-Fragment Compression

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
Customers want a clean digital receipt they can view, pay via UPI, or download as a PDF without installing an app—while BillBench Version 1 has no backend database to store or serve customer bills.

### Decision
Compress the bill summary into the URL fragment after `#` pointing to a static AGPL-3.0 web page that decodes and renders the receipt entirely in the customer's browser. Exclude customer phone numbers and total khata dues from the payload, provide floating **Show Payment QR** (`B5`) and **Share PDF** (`B3`, opening the hosted `#`-fragment bill in the scanning phone's browser online with a **Download PDF** option) sheets alongside the UPI button, and fall back to file sharing for long bills (30+ items, `B6`).

### Consequences

#### Positive
- Zero backend storage or server-side PII exposure (browsers do not send `#` fragments to web servers).
- Works across Android and iPhone browsers (`B1–B5`) with zero app install.

#### Negative
- Customer phone needs internet to load the static page, and anyone with the link can decode its bill lines or alter the URL fragment (requiring a visible payee check warning).

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Hosted receipt API storing bills in cloud DB** | Violates V1 no-server constraint and creates cloud data retention liability under DPDP Rules |

---

## ADR-012: GNU Affero General Public License v3.0 (AGPL-3.0)

- **Status:** Accepted
- **Date:** December 2026
- **Decider:** Himanshu Raj

### Context
BillBench is intended as a production open-source project for small shops, including both the mobile client and the static Digital Bill Page. The author wants downstream modifiers—even those hosting modified network versions—to share improvements under the same copyleft terms, while keeping paid setup, support, or hosting viable.

### Decision
Release BillBench (and the static Digital Bill Page) under **GNU AGPL-3.0** (choosing `"3.0 only"` or `"3.0 or later"` prior to Phase 4/24), audit all `pub.dev` packages, fonts, and icons for license compatibility, and surface source/licence links on the app's **About** screen.

### Consequences

#### Positive
- Protects community reciprocity across both distributed binaries and Section 13 network-hosted derivatives.
- Allows commercial support, custom setup, and hosting services if shops request them (Phase 27).

#### Negative
- Requires strict license compatibility checks on every third-party dependency and careful review against app store terms (especially if iOS is ever considered).

### Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **MIT / Apache-2.0** | Allows proprietary closed-source forks or hosted SaaS derivatives without contributing code back |

---

> **Cross-References:** [BB-PRD-001](01_PRD_Product_Requirements_Document.md) • [BB-SRS-001](02_SRS_Software_Requirements_Specification.md) • [BB-ADD-001](03_ADD_Architecture_Design_Document.md) • [BB-TST-001](04_TST_Testing_Strategy.md) • [BB-RPM-001](05_RPM_Project_Roadmap_Sprint_Plan.md) • [BB-SEC-001](../SECURITY.md)
