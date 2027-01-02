<div align="center">

<p>
  <img src="docs/assets/github_banner.jpg" alt="BillBench — Smart Billing &amp; Inventory for Kirana Stores" width="100%" />
</p>

<h1>BillBench</h1>

<p><b>Offline Voice, Barcode &amp; Khata Counter for Small Shops</b></p>

[![Download](https://img.shields.io/badge/Download-billbench.vercel.app-253E2F?style=flat-square&logo=vercel&logoColor=white)](https://billbench.vercel.app)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?style=flat-square&logo=dart&logoColor=white)](https://dart.dev)
[![Database](https://img.shields.io/badge/SQLite-Drift%20(50%20Tables%20•%20v21)-0F766E?style=flat-square)](docs/03_ADD_Architecture_Design_Document.md)
[![Offline](https://img.shields.io/badge/Offline--First-100%25-059669?style=flat-square)]()
[![Security](https://img.shields.io/badge/Privacy-DPDP%20Rules%202025-10B981?style=flat-square&logo=shield)](SECURITY.md)
[![License](https://img.shields.io/badge/License-AGPL--3.0-6B7280?style=flat-square)](LICENSE)

<p>
  <a href="#download">Download</a> &nbsp;•&nbsp;
  <a href="#features">Features</a> &nbsp;•&nbsp;
  <a href="#architecture">Architecture</a> &nbsp;•&nbsp;
  <a href="#formulas--core-logic">Formulas & Core Logic</a> &nbsp;•&nbsp;
  <a href="#testing">Testing</a> &nbsp;•&nbsp;
  <a href="#documentation">Documentation</a> &nbsp;•&nbsp;
  <a href="#security--privacy">Security & Privacy</a> &nbsp;•&nbsp;
  <a href="#getting-started">Getting Started</a>
</p>

</div>

**BillBench** is an offline-first Android billing, labelling, and digital khata application built with Flutter for small grocery and general stores in India. Instead of requiring desktop POS hardware or manual notebook addition, BillBench turns an ordinary smartphone into a barcode label maker, camera scanner, voice-assisted billing counter, UPI QR generator, and traceable credit ledger.

---

## What Makes This Different

| Traditional Small-Shop Workflow / Generic Billing Apps                      | BillBench                                                                                                                       |
| :-------------------------------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------ |
| Manual price addition in rush hours; error-prone totals                     | **Automatic integer-paise calculation** with zero rounding drift                                                                |
| Loose goods (rice, sugar, pulses) have no barcode                           | **Weight-first Code 128 labelling** (`SL` weighed packs & `SP` shop packs) + A4 PDF / thermal roll printing                     |
| Typing items one-by-one when goods lack labels                              | **Multi-item & rupee-budget voice billing** (*"aadha kilo cheeni aur ₹20 ki dal"*) with confirmation gate + correction learning |
| Paper credit notebooks (*khata*) that are hard to total and easy to dispute | **Immutable, itemized `khata_entries` ledger** linked to bill items, where balances equal the sum of entries                    |
| Single-mode checkout or separate credit apps                                | **Split checkout + Hold/Park cart** (Cash + UPI QR + Khata) inside one atomic SQLite transaction                                |
| Complex GST accounting suites built for larger businesses                   | **Narrow focus for very small shops** — large touch targets (≥ 48 dp), Icon Mode, spoken tally, 100% offline                    |

---

## Download

Get the latest Android APK builds from the official website: **[https://billbench.vercel.app](https://billbench.vercel.app)**

- **Demo Build** — Preloaded with sample store data so you can explore billing, labels, khata, and reports immediately.
- **Standard Build** — Clean empty store setup ready for real daily counter use.

---

## Features

### Weight-First Labelling & Barcode Printing
- **Manufacturer & Custom Barcodes:** Reuse existing manufacturer barcodes on packed products, generate `SP` + product number Code 128 codes for shop-packed items, or print unique `SL` + label number Code 128 codes for weighed loose goods.
- **Snapshot Pricing & Anti-Double-Billing:** Every weighed label locks in the price printed on the pack even if the master product price changes later, and marks itself sold on checkout so it cannot be billed twice unless the bill is cancelled.
- **Flexible Print Output:** Export 3 columns × 8 rows A4 sticker sheet PDFs at 100% scale (Must-Have) or print 50 × 25 mm rolls over Bluetooth thermal printers (Should-Have).

### Voice Billing & Counter Speed (Headline V1 Feature)
- **On-Device Spoken Item, Weight & Budget Recognition:** Tap the microphone and speak a single item or continuous list in Hindi or English—supporting fractional weights (`"pav kilo"`, `"aadha kilo cheeni"`, `"pauna kilo"`, `"dedh kilo"`), piece counts (`"do packet"`), and rupee-budget loose orders (`"₹20 ki cheeni"` → `455 g` at ₹44/kg). Prefers on-device offline speech recognition so billing runs in airplane mode.
- **Mandatory Confirmation Gate:** Single or multi-item utterances stage an editable draft review card showing product, quantity, and price—nothing enters the cart until the shopkeeper taps **Confirm**, **Correct**, or **Cancel**.
- **Correction Learning (`product_aliases`) & Tally Readout:** Corrected words can be saved as shopkeeper nicknames so the next utterance resolves cleanly, paired with optional `flutter_tts` spoken counter tally readouts, manual entry, and quick-item buttons.

### Camera Scanning, Hold Cart & Split-Payment Checkout
- **Sub-Second Camera Scanning & Hold/Park Cart:** Scan packed goods (repeat scans increment quantity) and unique weighed packs (`SL` labels) directly into the cart, add unlabelled items in ≤ 3 taps, or **Hold/Park** an active cart to serve another waiting customer in parallel without re-scanning.
- **Atomic Checkout & Split Tender:** Combine **Cash**, **UPI**, and **Khata** (requires selecting a customer) on a single bill. All inserts, stock deductions, and label markings execute in one database transaction.
- **NPCI UPI QR Generation:** Displays a dynamic `upi://pay` QR code with URL-encoded payee (`pa`), shop name (`pn`), exact amount (`am`), `INR` currency (`cu`), and bill number (`tn`/`tr`). The shopkeeper confirms receipt manually before marking paid.

### Digital Khata, Stock & Daily Closing
- **Traceable, Itemized Credit Ledger:** Customer balances are never edited directly—every credit sale (`+`) and repayment (`-`) is recorded as a dated `khata_entries` row linked to itemized bills and payments, enabling dispute-proof itemized khata slips.
- **PIN-Protected Sensitive Actions:** Khata management, sales reports, bill cancellation (which reverses stock and credit with new entries rather than deleting history), and backup restoration are gated behind a salted, slow-hashed PIN.
- **Stock & Daily Closing:** Automatic stock deduction on sale, low-stock threshold alerts (`stock_qty <= low_stock_qty`), and `day_closings` reconciliation (`expected_cash = opening_cash + cash_received - cash_paid_out`).

### Serverless Digital Bill Page (QR)
- **Zero-App Customer Receipt:** After checkout, customers can scan a QR on the shopkeeper's screen to open a static, branded bill page in any mobile browser.
- **Client-Side `#` Fragment Architecture:** Bill payload is compressed into the URL fragment (`#...`), which browsers never transmit to the server. Supports UPI deep-link payment, floating **Show Payment QR**, and **Share PDF** (opens a scannable QR requiring internet that loads the bill in the scanner's phone browser with a **Download PDF** option, plus file-share fallback for 30+ item bills).

### Accessibility & Offline Resilience
- **100% Offline Core:** Products, labels, billing, khata, stock, reports, and encrypted backups run without internet connectivity.
- **Icon Mode & Local Language:** Supports English plus one local language (Should-Have) and picture-driven Icon Mode with `flutter_tts` voice prompts (Could-Have) for helpers or family members.

---

## Architecture

BillBench is a single offline-first Flutter application backed by a local SQLite database via Drift (**50 tables, schema v21** — expanding from the 11 core V1 billing tables to cover batches/FEFO, loyalty, container deposits, UPI settlement, staff/RBAC, expenses, audit logs, and multi-branch sync), with zero required backend servers:

```
┌─────────────────────────────────────────────────────────────────────┐
│  Screens (Flutter Widgets)                                          │
│  Setup • Home • Products • Labels • Billing • Checkout • Khata      │
│  Bill Detail • Reports • Settings (48 dp+ targets, Icon Mode)       │
├─────────────────────────────────┬───────────────────────────────────┤
│  State & Business Rules (Domain)│  Device Services                  │
│  Riverpod Providers             │  • mobile_scanner (Camera)        │
│  • Integer-paise line totals    │  • speech_to_text / flutter_tts   │
│  • Split payment validation     │  • pdf / printing / thermal BT    │
│  • Barcode prefix & label rules │  • share_plus & encrypted backup  │
├─────────────────────────────────┴───────────────────────────────────┤
│  Repositories (Transactional Data Access)                           │
│  Atomic SQLite transactions across bills, payments, khata & stock   │
├─────────────────────────────────────────────────────────────────────┤
│  SQLite Database via Drift (50 Tables, Schema v21, On-Device Only)  │
│  Core: shop • products • product_aliases • labels • customers       │
│  bills • bill_items • payments • khata_entries • stock_movements    │
│  day_closings • + batches, loyalty, deposits, RBAC, sync & branches │
└─────────────────────────────────────────────────────────────────────┘
```

### Core Design Rules
- **All Money in Integer Paise:** Monetary amounts are stored and computed strictly as `int` paise (`price_paise`, `amount_paise`)—never floating-point—to eliminate rounding errors.
- **Database Is the Source of Truth:** Barcodes encode only compact identifiers (`SP`/`SL` IDs or manufacturer EANs); prices and totals always resolve from SQLite at scan/label time.
- **Atomic Transactions & Auditability:** Saving or cancelling a bill executes inside a single SQLite transaction. Bills are marked `cancelled`, never deleted, and stock/khata adjustments append reversing entries.
- **Offline-First & No Custodial Money Movement:** BillBench records payments and generates UPI intent QRs without holding, settling, or lending money.

See [Architecture Decision Records (ADRs)](docs/06_ADR_Architecture_Decision_Records.md) for full rationale and trade-offs.

---

## Directory Structure

```
BillBench/
├── README.md                          # Project overview & quickstart
├── SECURITY.md                        # Security, privacy, DPDP Rules 2025 & backup policy
├── LICENSE                            # GNU Affero General Public License v3.0 (AGPL-3.0)
├── docs/                              # Technical specifications & implementation plans
│   ├── 01_PRD_Product_Requirements_Document.md
│   ├── 02_SRS_Software_Requirements_Specification.md
│   ├── 03_ADD_Architecture_Design_Document.md
│   ├── 04_TST_Testing_Strategy.md
│   ├── 05_RPM_Project_Roadmap_Sprint_Plan.md
│   ├── 06_ADR_Architecture_Decision_Records.md
│   ├── IMPLEMENTATION_PLAN.md         # Phases 1–55: V1.0 production coding plan
│   ├── IMPLEMENTATION_PLAN_2.md       # Phases 56–100: V1.5–V2.0 security & feature upgrades
│   ├── IMPLEMENTATION_PLAN_3.md       # Phases 101–150: V3.0 offline POS & multi-store plan
│   └── IMPLEMENTATION_PLAN_4.md       # Phases 151–200: V1.0.2 native voice & multi-branch plan
├── lib/
│   ├── main.dart                      # Application entry point
│   ├── app/                           # Routes, theme, minimum 48 dp touch tokens
│   ├── core/                          # Money (paise), quantity, dates, errors
│   ├── l10n/                          # English & local language translations
│   ├── data/
│   │   ├── database/                  # Drift tables (50 tables, schema v21) & migrations
│   │   └── repositories/              # Transactional products, bills, khata, stock
│   ├── domain/                        # Bill, payment split, label, budget & multi-item voice rules
│   ├── services/                      # Scanner, printer, PDF, encrypted backup, offline STT/TTS
│   └── features/                      # Feature-first modules
│       ├── setup/                     # First-run shop & PIN setup
│       ├── home/                      # 4-button launchpad + daily KPIs
│       ├── products/                  # Catalog, product form, aliases
│       ├── labels/                    # Weight-first label maker & PDF/thermal print
│       ├── billing/                   # Camera scanner, voice batch draft, hold cart & checkout
│       ├── khata/                     # Customer list, ledger entries & itemized reminders
│       ├── reports/                   # Sales reports & daily cash closing
│       └── settings/                  # Language, printer, encrypted backup, PIN
├── test/                              # Unit, database & widget tests
├── integration_test/                  # End-to-end device flows
└── assets/                            # Icons, fonts (bundled for offline)
```

---

## Formulas & Core Logic

### Weighted & Piece Line Total (Integer Paise)
Quantities are stored as whole numbers (`pieces`, `grams`, or `millilitres`), and `price_paise` is per piece, per kg, or per litre. Weighted calculations round to the nearest paisa using integer arithmetic:

```math
\text{line\_total\_paise} =
\begin{cases}
\text{price\_paise} \times \text{qty}, & \text{if unit} = \text{piece} \\
\left\lfloor \dfrac{\text{price\_paise} \times \text{qty} + 500}{1000} \right\rfloor, & \text{if unit} \in \{\text{kg}, \text{litre}\}
\end{cases}
```

*Example:* Sugar at ₹44/kg (`4400` paise) for `750` g yields `(4400 × 750 + 500) ~/ 1000 = 3300` paise (₹33.00).

### Rupee-Budget Loose Goods (Amount-First Calculation)
When a customer asks for a fixed rupee budget (e.g., *"₹20 ki cheeni"* at ₹44/kg, `price_paise > 0`), quantity in grams/ml rounds to the nearest whole unit while locking `line_total_paise = budget_paise`:

```math
\text{qty} = \left\lfloor \dfrac{\text{budget\_paise} \times 1000 + \lfloor \text{price\_paise} / 2 \rfloor}{\text{price\_paise}} \right\rfloor
```

*Example:* `₹20.00` (`2000` paise) of Sugar at `₹44/kg` (`4400` paise) yields `(2000 × 1000 + 2200) ~/ 4400 = 455` g, locked at `₹20.00`.

### Bill Total & Split Tender Invariant
```math
\text{bill\_total\_paise} = \left(\sum_{i} \text{line\_total\_paise}_i\right) - \text{discount\_paise}
```
```math
\text{cash\_paise} + \text{upi\_paise} + \text{khata\_paise} = \text{bill\_total\_paise}, \quad 0 \le \text{discount\_paise} \le \text{subtotal\_paise}
```

### Customer Khata Balance
```math
\text{customer\_balance\_paise} = \sum_{e \in \text{khata\_entries}(c)} e.\text{amount\_paise}
```
*Positive entries represent credit issued on a bill; negative entries represent cash/UPI repayments or bill cancellations.*

### Daily Cash Closing
```math
\text{expected\_cash\_paise} = \text{opening\_cash\_paise} + \text{cash\_received\_paise} - \text{cash\_paid\_out\_paise}
```
*`cash_received_paise` includes both cash bill payments and cash khata repayments.*

### NPCI UPI Intent URI
```text
upi://pay?pa=<UPI ID>&pn=<shop name>&am=300.00&cu=INR&tn=<bill number>
```
*Every parameter is URL-encoded; `tr` (transaction reference) is included when required for merchant UPI IDs per NPCI Linking Specification 1.6.*

---

## Testing

BillBench includes **690+ automated tests** (unit, database migration/parity, voice benchmarks, hardware fault-injection, and widget/E2E suites) verifying the core `T1–T18` matrix below and extended multi-branch/accounting invariants:

| ID      | Scenario / Action                                   | Expected Result                                                    |
| :------ | :-------------------------------------------------- | :----------------------------------------------------------------- |
| **T1**  | Bill `750 g` at ₹44/kg                              | Line total equals `₹33.00` (`3300` paise)                          |
| **T2**  | Bill `333 g` at ₹60/kg                              | Rounds cleanly to `₹19.98` (`1998` paise)                          |
| **T3**  | Scan one packed item twice                          | Quantity increments to `2`                                         |
| **T4**  | Scan one weighed `SL` label twice                   | Second scan refused (already sold)                                 |
| **T5**  | Scan an unknown barcode                             | Prompts shopkeeper to add a new product                            |
| **T6**  | ₹500 bill with ₹300 paid (cash/UPI)                 | Remainder ₹200 posted to khata; due rises by ₹200                  |
| **T7**  | Split payment sum ≠ bill total                      | Save rejected; transaction aborted                                 |
| **T8**  | Discount > subtotal                                 | Rejected before checkout confirmation                              |
| **T9**  | Force-close app mid-save                            | Atomic SQLite transaction: whole bill saved or none                |
| **T10** | Cancel a credit bill (with PIN)                     | Bill marked `cancelled`; stock & khata due reversed                |
| **T11** | Edit product price after billing/labelling          | Historical bills and existing weighed labels stay unchanged        |
| **T12** | Create bill in airplane mode                        | Completes fully offline                                            |
| **T13** | Restore encrypted backup on clean phone             | Produces identical totals, stock, and balances                     |
| **T14** | Scan printed A4 and thermal labels                  | Both decode reliably via `mobile_scanner`                          |
| **T15** | Speak/enter `"₹20 ki cheeni"` at ₹44/kg             | Calculates `455 g` and locks line total at `₹20.00` (`2000` paise) |
| **T16** | Speak `"aadha kilo cheeni aur do packet soap"`      | Stages 2 draft lines cleanly; cart stays empty until confirmed     |
| **T17** | Hold cart A, complete cash bill B, resume cart A    | Cart A restores all lines and active `SL` label locks intact       |
| **T18** | Export itemized khata statement for credit customer | Statement lists bill items per credit entry and sums to exact due  |

---

## Documentation

Full project specifications, technical records, and policies:

| Document                                                                                        | Document ID       | Description                                                                                            |
| :---------------------------------------------------------------------------------------------- | :---------------- | :----------------------------------------------------------------------------------------------------- |
| [Product Requirements Document (PRD)](docs/01_PRD_Product_Requirements_Document.md)             | `BB-PRD-001`      | Target shopkeeper personas, field research plan, user flows, and MoSCoW scope                          |
| [Software Requirements Specification (SRS)](docs/02_SRS_Software_Requirements_Specification.md) | `BB-SRS-001`      | Functional requirements (`F1–F19`, `V1–V7`, `U1–U7`, `B1–B6`), 11-table SQLite schema, and NFR targets |
| [Architecture Design Document (ADD)](docs/03_ADD_Architecture_Design_Document.md)               | `BB-ADD-001`      | Offline-first Flutter architecture, Drift transactions, voice pipeline, and `#`-fragment bill page     |
| [Testing Strategy](docs/04_TST_Testing_Strategy.md)                                             | `BB-TST-001`      | 6-level test pyramid, `T1–T18` verification matrix, 50-phrase voice benchmark, and pilot evidence      |
| [Roadmap & Sprint Plan](docs/05_RPM_Project_Roadmap_Sprint_Plan.md)                             | `BB-RPM-001`      | 27-phase solo developer execution plan across 5 stages, cost estimates, and release gates              |
| [Architecture Decision Records (ADRs)](docs/06_ADR_Architecture_Decision_Records.md)            | `BB-ADR-001..012` | Formal decision records covering Flutter, Drift, integer paise, barcode IDs, UPI QR, and AGPL-3.0      |
| [UI Wireframes & Screen Flows](docs/07_UI_Wireframes_And_Screen_Flows.md)                       | `BB-UI-001`       | Complete mobile wireframes (all 12 screens, counter sheets, Icon Mode) & Digital Bill web view         |
| [Security & Privacy Policy](SECURITY.md)                                                        | `BB-SEC-001`      | PIN protection, zero-recording voice policy, encrypted backups, and DPDP Rules 2025 alignment          |

---

## Security & Privacy

BillBench stores sensitive shop data (customer names, optional phone numbers, and credit balances) locally on the owner's phone and minimizes data exposure by design:

- **PIN-Gated Sensitive Operations:** Khata ledgers, sales reports, bill cancellations, and backup restoration require a PIN stored solely as a salted, slow hash (`pin_hash`).
- **Minimal Customer Data & Erasure:** Phone numbers are optional; customer personal details can be deleted once dues are settled.
- **Zero Financial Credentials & No Audio Storage:** BillBench never requests or stores UPI PINs, card numbers, or bank passwords, and never saves voice recordings (while disclosing clearly if device speech recognition routes audio online).
- **Password-Encrypted Backups:** Local backup exports are password-encrypted with weekly outside-phone backup reminders.
- **DPDP Rules 2025 Awareness:** Designed with data minimization and local storage ahead of India's DPDP Rules 2025 compliance milestones (May 2027), with legal review planned before public launch.

> 🛡️ **Security Policy & Responsible Disclosure:**
> For complete threat boundaries, permissions, backup encryption rules, and the pre-release checklist, review [SECURITY.md](SECURITY.md).

---

## Getting Started

### Prerequisites
- Flutter SDK (stable channel) and Dart SDK
- Android Studio + physical Android device with rear camera (recommended for barcode scanning, speech recognition, and printing tests)

### Setup & Dependencies
```bash
# 1. Initialize Flutter project
flutter create BillBench

# 2. Add runtime dependencies
flutter pub add drift drift_flutter flutter_riverpod mobile_scanner barcode_widget \
  pdf printing share_plus flutter_tts speech_to_text intl
flutter pub add flutter_localizations --sdk=flutter

# 3. Add code generation dev dependencies
flutter pub add dev:drift_dev dev:build_runner

# 4. Generate Drift database code & run tests
dart run build_runner build --delete-conflicting-outputs
flutter test
```

*(Check current versions, maintenance status, and AGPL-3.0 license compatibility on pub.dev for every package, icon, and font before locking `pubspec.lock`.)*

---

## Tech Stack

- **Framework:** Flutter (Dart)
- **Database:** SQLite via `drift` & `drift_flutter` (11 relational tables, atomic transactions)
- **State Management:** `flutter_riverpod`
- **Barcode Scanning & Rendering:** `mobile_scanner`, `barcode_widget` (Code 128 & QR)
- **PDF, Printing & Sharing:** `pdf`, `printing`, `share_plus`, plus a thermal printer plugin matched to tested hardware
- **Voice & Localization:** On-device offline STT (Sherpa-ONNX / Vosk) + `speech_to_text` fallback, `flutter_tts`, `flutter_localizations`, `intl`
- **License:** [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE)

---

## Contributors

<p align="center">
  <a href="https://github.com/ErebAsh/billBench/graphs/contributors">
    <img src="https://contrib.rocks/image?repo=ErebAsh/billBench&columns=8" alt="BillBench Contributors" />
  </a>
</p>

<p align="center">
  <small>Thanks to everyone contributing to BillBench.</small>
</p>

---

<p align="center">
  Designed for small shops by <b>Himanshu Raj</b><br />
  <small>BillBench • <a href="https://billbench.vercel.app">Download</a> • <a href="LICENSE">AGPL-3.0 License</a> • <a href="SECURITY.md">Security Policy</a></small>
</p>
