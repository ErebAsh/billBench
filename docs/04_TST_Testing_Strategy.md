# Testing Strategy Document

## BillBench — Quality Assurance, Verification & Evidence Plan

---

| Field | Value |
| :--- | :--- |
| **Document ID** | BB-TST-001 |
| **Version** | 1.0 |
| **Status** | Draft (Planned Test Cases — None Executed Yet) |
| **Author** | Himanshu Raj ([@ErebAsh](https://github.com/ErebAsh)) |
| **Created** | December 2026 |

---

## Table of Contents

1. [Testing Philosophy](#1-testing-philosophy)
2. [Six-Level Test Pyramid](#2-six-level-test-pyramid)
3. [Planned Verification Cases (`T1–T18`)](#3-planned-verification-cases-t1t18)
4. [Domain Unit Tests & Ledger Invariants](#4-domain-unit-tests--ledger-invariants)
5. [Voice Billing Benchmark Plan (50+ Phrases)](#5-voice-billing-benchmark-plan-50-phrases)
6. [Database Transaction, Migration & Backup Tests](#6-database-transaction-migration--backup-tests)
7. [Device, Hardware & Shopkeeper Pilot Testing](#7-device-hardware--shopkeeper-pilot-testing)
8. [CI/CD Automation Pipeline](#8-cicd-automation-pipeline)
9. [Public Evidence of Quality Protocol](#9-public-evidence-of-quality-protocol)
10. [Split-ABI APK Size & Low-RAM Cold-Start Profiling (Phase 97)](#10-split-abi-apk-size--low-ram-cold-start-profiling-phase-97)

---

## 1. Testing Philosophy

Testing must prove two things before Version 1.0 ships: first, that **money, stock, and customer dues remain mathematically exact** under normal and failure conditions; and second, that **a real shopkeeper can operate the app reliably at counter speed**.

### Core Principles

1. **Write Tests in Every Phase:** Unit, database, and widget tests are written continuously during Phases 4–22—never deferred until Phase 23.
2. **Evidence Over Claims:** Every public claim rests on a recorded test run or documented shop observation. Weak results and device limitations are reported transparently alongside passes.
3. **Zero Real Customer PII in Test Assets:** Sample bills, pilot benchmarks, and screenshots use clearly labelled sample data and mask real customer names and phone numbers.
4. **Atomic Rollback Confidence:** Checkout and cancellation paths are verified under simulated interruption (`T9`) so partial bills never corrupt stock or khata balances.

---

## 2. Six-Level Test Pyramid

```
                ┌───────────────────────────┐
                │   6. User (Shopkeepers)   │  ← Timed 5-item bills (< 60s), 10-min training
                └─────────────┬─────────────┘
              ┌───────────────▼───────────────┐
              │   5. Device & Hardware QA     │  ← Low-light camera, A4/BT printers, languages
              └───────────────┬───────────────┘
            ┌─────────────────▼─────────────────┐
            │   4. Integration Tests            │  ← Label → Scan → Pay → Stock → Cancel flows
            └─────────────────┬─────────────────┘
          ┌───────────────────▼───────────────────┐
          │   3. Widget Tests                     │  ← Forms, cart editing, voice confirm sheet
          └───────────────────┬───────────────────┘
        ┌─────────────────────▼─────────────────────┐
        │   2. Database Tests (Drift SQLite)        │  ← Transactions, rollback, schema migrations
        └─────────────────────┬─────────────────────┘
      ┌───────────────────────▼───────────────────────┐
      │   1. Unit Tests (domain/ & core/)             │  ← Paise rounding, totals, split, khata sums
      └───────────────────────────────────────────────┘
```

| Level | Covers | Primary Verification Target |
| :--- | :--- | :--- |
| **Unit** | Price rounding, bill totals, payment split validation, khata balances, phrase parsing | `flutter test test/unit/` |
| **Database** | Atomic transactions, rollback on error, schema upgrades/migrations keeping user data | `flutter test test/database/` |
| **Widget** | Product/customer forms, cart editing, discount & split-tender validation, voice confirmation UI | `flutter test test/widget/` |
| **Integration** | Full counter cycle: Label → Scan → Pay → Stock update → Cancel & restore | `flutter test integration_test/` |
| **Device** | Rear camera in dim shop light, A4 & thermal label readability, local languages, low-cost phones | Physical Android test matrix |
| **User** | Timed tasks with shopkeepers (5-item bill < 60 s; 10-min onboarding; 3–5 shop pilot) | Field pilot observation logs |

---

## 3. Planned Verification Cases (`T1–T18`)

*(All cases below are planned acceptance tests; none has been executed yet against an implementation.)*

| ID | Action | Expected Result | Requirement Link |
| :--- | :--- | :--- | :--- |
| **T1** | Bill `750 g` at `₹44` per kg | Line total equals `₹33.00` (`3300` paise) | `F4`, `F9` |
| **T2** | Bill `333 g` at `₹60` per kg | Rounds to nearest paisa: `₹19.98` (`1998` paise) | `F4`, `F9` |
| **T3** | Scan one packed item twice | Cart line quantity rises to `2` | `F3`, `F7` |
| **T4** | Scan one weighed `SL` label twice | Second scan refused (label already in cart or sold) | `F4`, `F7` |
| **T5** | Scan an unknown barcode | Prompts shopkeeper to add a new product (`U2`) | `F7`, `U2` |
| **T6** | `₹500` bill with `₹300` paid | `₹300` payment stored; customer khata due rises by `₹200` | `F10`, `F12` |
| **T7** | Split payment parts do not equal bill total | Bill save rejected cleanly | `F10` |
| **T8** | Discount entered exceeds subtotal | Rejected before checkout | `F9` |
| **T9** | Force-close app mid-save | Whole bill saved or none of it (zero partial state) | NFR-Reliability |
| **T10** | Cancel a credit bill (after PIN check) | Bill marked `cancelled`; stock restored & khata due reversed | `F12`, `F13` |
| **T11** | Change a product's master price | Historical bills and already-printed weighed labels stay unchanged | `F2`, `F4` |
| **T12** | Complete full billing flow in airplane mode | Works completely offline | NFR-Offline |
| **T13** | Restore encrypted backup on another clean phone | Produces identical totals, stock counts, and customer balances | `F17` |
| **T14** | Scan a printed A4 sticker label and thermal label | Both decode reliably with camera scanner | `F5`, `F6` |
| **T15** | Speak or enter `"₹20 ki cheeni"` at `₹44` per kg | Calculates `455 g` and locks line total at `₹20.00` (`2000` paise) | `V6` |
| **T16** | Speak `"aadha kilo cheeni aur do packet soap"` | Stages 2 draft lines inside batch review card; cart unchanged until confirmed | `V2`, `V7` |
| **T17** | Hold cart A, complete cash bill B, then resume cart A | Cart A restores all lines, discount, and active `SL` label duplicate locks | `U5` |
| **T18** | Export itemized khata statement for a credit customer | Statement shows exact bill items per credit charge and sums to customer due | `F12`, `U6` |

---

## 4. Domain Unit Tests & Ledger Invariants

```dart
// test/unit/price_calculation_test.dart
test('T1 & T2: lineTotalPaise rounds kg/litre to nearest paisa', () {
  expect(lineTotalPaise(4400, 750, 'kg'), equals(3300)); // ₹33.00
  expect(lineTotalPaise(6000, 333, 'kg'), equals(1998)); // ₹19.98
  expect(lineTotalPaise(3000, 2, 'piece'), equals(6000)); // ₹60.00
  expect(qtyFromBudgetPaise(2000, 4400), equals(455)); // ₹20.00 at ₹44/kg -> 455 g
});
```

Core invariants verified across all unit and database suites:
- **Integer Paise Exactness:** No `double` rounding drift across arbitrary gram/ml weights.
- **Zero-Discount & Over-Discount Bounds:** `0 <= discount_paise <= subtotal_paise`, `total_paise >= 0`.
- **Tender Conservation:** `cash_paise + upi_paise + khata_paise == total_paise`.
- **Khata Conservation:** Customer balance strictly equals `SUM(khata_entries.amount_paise)`; never stored as a mutable standalone balance column.
- **Stock Conservation:** `products.stock_qty` reconciles against `SUM(stock_movements.qty_change)`.
- **Voice Safety Gate (`V2`, `V4`):** Ambiguous phrases never mutate cart state; matched phrases stage a draft line until confirmed.

---

## 5. Voice Billing Benchmark Plan (50+ Phrases)

Before claiming reliable Hindi/English voice billing:
1. **Test Corpus:** Evaluate **≥ 50 spoken phrases** across multiple speakers covering weights (`pav kilo`, `aadha kilo`, `pauna kilo`, `ek kilo`, `dedh kilo`, `do packet`), rupee-budget orders (`"20 rupaye ki cheeni"`, `"₹50 oil"`), multi-item batches (`"aadha kilo cheeni aur do packet soap"`), ambiguous item stems (`"chawal"`), and noise conditions (**quiet room** vs. **real shop ambient noise**), in **airplane mode**.
2. **Metrics Recorded:** Device model, Android version, on-device offline STT vs. OS fallback behavior, share of accurate draft lines, failure modes, and elapsed time compared against manual entry.
3. **Rule Verification (`V1–V7`, `U1`, `U7`):** Confirm ambiguous phrases list options (`V3`), unclear quantities re-prompt (`V4`), rupee-budget & multi-item batches stage safely (`V6`, `V7`), user-confirmed corrections store aliases in `product_aliases` (`U1`), and optional TTS tally readout works (`U7`).

---

## 6. Database Transaction, Migration & Backup Tests

- **Transaction Atomicity (`T9`):** Simulate exception/abort halfway through `saveBill` (after `bills` insert, before `stock_movements`); assert zero rows persist in `bills`, `bill_items`, `payments`, `khata_entries`, or `stock_movements`, and `labels.sold_bill_id` remains `NULL`.
- **Schema Migrations:** Test upgrading populated SQLite files from initial schema versions through `product_aliases` and `day_closings` without data loss.
- **Encrypted Backup Restore (`T13`):** Export encrypted backup, verify wrong password fails cleanly, restore onto an empty Drift instance, and assert identical bill totals, stock quantities, and customer khata balances.

---

## 7. Device, Hardware & Shopkeeper Pilot Testing

### 7.1 Hardware & Interoperability Matrix
- **Low-Cost Android Phone:** Verify cold start, 2,000-product / 10,000-bill scrolling performance, rear-camera focus in dim shop lighting (including torch toggle fallback), and `speech_to_text` offline behavior.
- **Printing:** Verify `3 × 8` A4 PDF at 100% scale scans cleanly (`T14`), and verify `50 × 25 mm` thermal printing on at least one tested Bluetooth printer model (`F6`).
- **UPI & Digital Bill Page:** Test `upi://pay` QR across multiple Indian UPI apps using both personal and merchant UPI IDs; test Digital Bill Page (`B1–B6`) on both Android and iPhone browsers, including 30-item file-share fallback (`B6`).

### 7.2 Shopkeeper Pilot (Phase 25)
- **Scope:** **3–5 real shops** billing alongside their usual paper/existing method.
- **Protocol:** Obtain explicit permission before recording or quoting shopkeepers; benchmark identical sample baskets against their existing method; track days used, bills created, and issues reported.
- **Key Retention Measure:** Number of pilot shops still actively billing with BillBench every week at the end of Phase 25.

---

## 8. CI/CD Automation Pipeline

Automated checks run on every push and pull request (Phase 16+):

```yaml
# .github/workflows/ci.yml (Planned)
name: BillBench CI

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]

jobs:
  analyze-and-test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
      - run: flutter pub get
      - run: dart run build_runner build --delete-conflicting-outputs
      - run: flutter analyze
      - run: flutter test
      - run: flutter build apk --release
```

---

## 9. Public Evidence of Quality Protocol

| Evidence Artifact | Required Content Before Public Release |
| :--- | :--- |
| **Voice Accuracy Log** | Phrases tried, speakers, noise level, phone model, correct drafts, failures |
| **Billing Speed Log** | Timed comparison of identical baskets with shop's usual method vs. BillBench |
| **Offline Recording** | One uncut airplane-mode screen recording demonstrating all offline Must features |
| **Shop Pilot Report** | Anonymized shops, days used, bills made, problems reported & fixed |
| **Installable Build** | Signed release APK with semantic version number and release notes |
| **Open Repository** | AGPL-3.0 `LICENSE`, setup steps, passing CI tests, clean commit history |
| **Known Limitations** | Clear disclosure of manual UPI verification and phone-to-phone voice differences |

---

> **Traceability:** Test IDs `T1–T18` verify requirements `F1–F19`, `V1–V7`, `U1–U7`, and `B1–B6` defined in [BB-SRS-001](02_SRS_Software_Requirements_Specification.md).

---

## 10. Split-ABI APK Size & Low-RAM Cold-Start Profiling (Phase 97)

Target hardware includes **2–3 GB RAM Android devices** (e.g., Redmi A-series, Moto E-series, Android Go counters) running fully offline with R8 shrinking, Argon2id key derivation, and SQLCipher / `sqlite3mc` encrypted storage.

### 10.1 Split-ABI Release Build & Size Budgets

Release builds MUST enable Gradle shrinking (`isMinifyEnabled = true` and `isShrinkResources = true` in `android/app/build.gradle.kts`) and produce per-ABI APKs via:

```bash
flutter build apk --release --split-per-abi
dart run tool/apk_size_audit.dart --dir build/app/outputs/flutter-apk
```

| ABI Artifact | Maximum Budget | Target Use |
| :--- | :--- | :--- |
| `app-armeabi-v7a-release.apk` | `<= 55.00 MiB` | Legacy 32-bit low-RAM counter phones (`48.29 MiB` measured) |
| `app-arm64-v8a-release.apk` | `<= 65.00 MiB` | Standard 64-bit shop Android devices (`59.12 MiB` measured) |
| `app-x86_64-release.apk` | `<= 72.00 MiB` | Emulator / Intel kiosk builds (`65.07 MiB` measured) |

Universal fat APKs bundling all ABIs are omitted from shopkeeper distribution to preserve internal flash space and install speed on low-storage phones. The `.github/workflows/release_check.yml` workflow builds split-ABI APKs, logs byte/MiB sizes for every ABI, and fails the check if any APK breaches its budget.

### 10.2 Low-RAM Cold-Start Profiling Budget

Cold-start latency is measured across three deterministic initialization stages:

| Initialization Stage | Production Parameters | Low-RAM Budget (2–3 GB Device) |
| :--- | :--- | :--- |
| **1. Argon2id + HKDF Key Derivation** | `memoryKiB = 65536` (`64 MiB`), `iterations = 3`, `parallelism = 1` (`KdfService`) | `<= 1,500 ms` off main UI isolate |
| **2. SQLCipher Open & PRAGMA Key** | `cipherCompatibility = 4`, `kdfIterations = 256000`, `busyTimeoutMs = 5000` | `<= 600 ms` (`EncryptedDriftExecutorFactory`) |
| **3. First Screen & Catalog Ready** | Initial schema health check + first `HomeScreen` frame | `<= 2,500 ms` warm unlock / `<= 4,000 ms` cold start |

Regression budgets for CI environments run continuously via:

```bash
flutter test --no-pub test/integration/cold_start_profile_test.dart
```
