# Security Policy

## BillBench — Security Architecture, Data Privacy & Vulnerability Disclosure

[![Status: Planned](https://img.shields.io/badge/Status-Planned-2563EB?style=flat-square)]()
[![DPDP Rules 2025](https://img.shields.io/badge/DPDP_Rules_2025-Aligned-10B981?style=flat-square)]()
[![Architecture: Offline-First](https://img.shields.io/badge/Architecture-Offline--First-059669?style=flat-square)]()
[![Payment Credentials: Zero](https://img.shields.io/badge/Payment_Credentials-Zero-6B7280?style=flat-square)]()
[![License: AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-6B7280?style=flat-square)](LICENSE)

| Field | Value |
| :--- | :--- |
| **Document ID** | BB-SEC-001 |
| **Version** | 1.0 |
| **Status** | Planned (Pre-Implementation Specification) |
| **Maintainer** | Himanshu Raj ([@ErebAsh](https://github.com/ErebAsh)) |
| **Security Contact** | [hr7207096@gmail.com](mailto:hr7207096@gmail.com) |
| **Last Updated** | December 2026 |

---

### Quick Navigation

- [Supported Versions](#supported-versions)
- [Reporting a Vulnerability](#reporting-a-vulnerability)
- [1. Security Architecture & Offline Privacy Model](#1-security-architecture--offline-privacy-model)
- [2. Data Classification](#2-data-classification)
- [3. Device Permissions, Speech & Digital Bill Privacy](#3-device-permissions-speech--digital-bill-privacy)
- [4. On-Device Security Controls](#4-on-device-security-controls)
- [5. Regulatory & Legal Alignment](#5-regulatory--legal-alignment)
- [6. Pre-Release Security Checklist](#6-pre-release-security-checklist)
- [7. Future Security Roadmap](#7-future-security-roadmap)
- [Document Cross-References](#document-cross-references)

---

## Supported Versions

Security maintenance targets the active release branch once Version 1.0 ships (Phase 26):

| Version | Supported | Status / Notes |
| :------ | :-------- | :------------- |
| **2.x** | ✅ Supported | Active V2.0 production release line (SQLCipher + Argon2id, AGPL-3.0) |
| **1.x** | ✅ Supported | V1.0 production release line (AGPL-3.0) |
| **< 1.0** | ❌ No | Pre-release development phases (Phases 1–25) |

---

## Reporting a Vulnerability

We welcome responsible security reports from contributors, auditors, and shopkeepers. Because BillBench handles customer credit ledgers and business billing records, please report potential vulnerabilities privately before public disclosure.

### Preferred Reporting Channels

1. **Email (Primary):**
   Send a confidential report to **[hr7207096@gmail.com](mailto:hr7207096@gmail.com)** with the subject line:
   ```text
   [SECURITY] BillBench — <Brief Vulnerability Summary>
   ```

2. **Private Repository Security Advisory:**
   Once the public AGPL-3.0 repository is published (Phase 24), submit a private advisory via GitHub Security Advisories rather than opening a public issue.

### Information to Include

- Affected component (SQLite schema, PIN hashing, backup encryption/restore, UPI QR generator, digital bill `#`-fragment decoder, or speech parser).
- Reproduction steps or minimal proof of concept.
- Android version, device model, and BillBench version.
- Potential impact on data integrity, customer privacy, or financial ledger accuracy.

### Response & Remediation Target SLA

| Phase | Target Timeline | Details |
| :--- | :--- | :--- |
| **Acknowledgement** | ≤ 48 hours | Confirmation of receipt by maintainer. |
| **Initial Assessment** | ≤ 5 business days | Validation, severity triage, and reproduction check. |
| **Patch Development** | ≤ 14 business days | Fix implementation, regression tests, and release prep. |
| **Coordinated Disclosure** | Post-Release | Public advisory after patched build is available. |

### Safe Harbor

Good-faith security research conducted against your own test devices and sample data—without accessing real shopkeeper or customer records, and reported privately—will not be met with legal action.

---

## 1. Security Architecture & Offline Privacy Model

BillBench stores customer names, optional phone numbers, and credit balances (*khata*) locally on a single smartphone. The security model focuses on **collecting as little personal data as possible**, **keeping all operational data on-device**, and **protecting sensitive business actions behind a shopkeeper PIN**.

```
┌─────────────────────────────────────────────────────────────────────────┐
│                       BillBench Security Boundaries                       │
│                                                                         │
│   📱 100% Offline Core         •  No BillBench Backend Server in V1       │
│   🔐 Salted Slow-Hash PIN      •  Locks Khata, Reports, Cancel, Restore │
│   🚫 Zero Payment Secrets      •  No UPI PINs, Card PANs, or Bank Pass  │
│   🎙️ Zero Audio Persistence    •  Voice Recordings Never Saved to Disk  │
│   💾 Encrypted Backup Archives •  Password-Protected Export + Weekly Cue│
└─────────────────────────────────────────────────────────────────────────┘
```

### Core Security Principles

| Principle | Technical Implementation |
| :--- | :--- |
| **Data Minimization** | Customer phone numbers are optional; only fields needed for billing, khata, and stock reside in SQLite. |
| **Salted Slow-Hash PIN** | The `shop.pin_hash` column stores only a salted, slow-hashed PIN (never plaintext). |
| **Immutable Audit Trail** | Bills are never deleted—cancellations set `status = 'cancelled'` and insert reversing `stock_movements` and `khata_entries`. |
| **No Custodial Money Movement** | BillBench generates `upi://pay` QRs and records payments confirmed by the shopkeeper; it never holds, routes, or lends money. |
| **Zero Secret / Customer Leakage in Repo** | Repository release gate explicitly forbids committing signing keys, keystores, or real shopkeeper/customer data. |
| **Opt-In Telemetry Only** | Any crash reporting introduced before launch must be strictly opt-in and scrub customer details from local error logs. |

---

## 2. Data Classification

### What BillBench Stores (Local SQLite via Drift — 11 Tables)

| Data Category | Specific Fields / Tables | Storage Location | Protection & Access Control |
| :--- | :--- | :--- | :--- |
| **Shop Identity & PIN** | `shop` (`name`, `phone`, `address`, `upi_id`, `language`, `pin_hash`) | Local SQLite (`drift`) | **High** — `pin_hash` salted & slow-hashed; controls sensitive actions |
| **Customer Khata PII** | `customers` (`name`, optional `phone`, `credit_limit_paise`), `khata_entries` (`amount_paise`, `created_at`, `note`) | Local SQLite (`drift`) | **High** — PIN-locked view; phone optional; customer details erasable once balance = 0 |
| **Bills & Payments** | `bills`, `bill_items`, `payments`, `day_closings` | Local SQLite (`drift`) | **High** — Atomic transactions; cancellation requires PIN; append-only reversals |
| **Inventory & Labels** | `products`, `product_aliases`, `labels`, `stock_movements` | Local SQLite (`drift`) | **Medium** — Local operational catalog & stock audit trail |
| **Backup Exports** | Password-encrypted archive exported by shopkeeper | User-selected external location / share target | **Critical** — Encrypted with user-chosen password; lost passwords cannot be recovered |

### What BillBench NEVER Stores or Requests

- ❌ **No** UPI PINs, ATM PINs, or mobile banking passwords
- ❌ **No** Debit/credit card numbers, CVVs, or expiry dates
- ❌ **No** Recorded voice audio files (audio buffers are never written to disk)
- ❌ **No** Background location (GPS), contacts scraping, or advertising IDs
- ❌ **No** Automatic sharing of customer statements (statements/reminders share only via explicit owner action)

---

## 3. Device Permissions, Speech & Digital Bill Privacy

### 3.1 Minimal OS Permissions

BillBench requests only permissions strictly required for hardware capabilities:

| Permission | Purpose | Scope & Boundary |
| :--- | :--- | :--- |
| **Camera** | Barcode scanning (`mobile_scanner`) | Active only on Billing and Product Form scan surfaces |
| **Microphone** | Voice billing (on-device offline STT primary + `speech_to_text` fallback) | Push-to-talk billing phrase(s) only; no continuous listening; no audio saved |
| **Bluetooth** *(conditional)* | Thermal label/receipt printing (Should-Have) | Requested only if thermal printer support is enabled/used |

### 3.2 Speech Recognition Offline Priority & Online Processing Disclosure

BillBench prioritizes an **on-device offline speech model** (such as Sherpa-ONNX / Vosk) so voice audio never leaves the shopkeeper's phone. Where an Android device falls back to the OS `speech_to_text` service, offline language pack availability varies across low-cost phones and some devices route audio to Google/vendor speech servers. BillBench must:
1. Verify on-device offline STT behavior on target low-cost devices in airplane mode before promising offline voice billing.
2. Inform shopkeepers clearly in the UI/privacy notice whenever OS fallback speech audio may be processed online by the device provider.
3. Keep manual entry and quick-item buttons fully functional with the microphone disabled (`V5`).

### 3.3 Serverless Digital Bill Page (`#` Fragment) Security & Limits

When a customer scans the Digital Bill QR:
- **Client-Side Fragment Privacy:** The bill payload is compressed into the URL fragment after `#` (e.g., `https://<host>/bill#<compressed-payload>`). Standard browsers do not send URL fragments to the web server over HTTP.
- **Zero Sensitive PII in Link:** Because anyone holding the link can decode the bill, the payload **never** includes customer phone numbers or total outstanding khata balance.
- **Link Tampering & Payee Verification:** A static URL fragment can be modified by a third party (including the embedded `upi://` `pa` address). The static page displays a prominent warning (*"Check the payee name before paying"*) because payment verification cannot occur automatically.

---

## 4. On-Device Security Controls

### 4.1 PIN Lock (`shop.pin_hash`)

- Protects four high-impact operations:
  1. Opening **Khata** customer balances and ledger entries
  2. Viewing **Reports** and daily closing cash reconciliation
  3. **Cancelling a finalized bill**
  4. **Restoring a backup** onto a device
- Stored exclusively as a salted, slow-hashed digest (e.g., PBKDF2/Argon2id via Dart/native FFI). Plaintext PINs are never persisted or logged.

### 4.2 Atomic Database Transactions

- Bill checkout, split payments, khata entry creation, stock movement insertion, and weighed label marking (`sold_bill_id`) run inside a single Drift SQLite transaction (`NFR-Reliability`: a bill is saved completely or not at all).
- Prevents partial saves (such as deducting stock without saving the bill or creating a khata debt without recording the bill) if the phone loses power or the app closes mid-save (`T9`).

### 4.3 Encrypted Backup & Customer Erasure

- **Backup Encryption:** Exported backup archives are encrypted with a user-supplied password. The UI explicitly warns that a forgotten backup password cannot be recovered.
- **Weekly Reminder:** The app reminds the owner weekly to export and store a backup off the phone (to protect against theft or hardware failure).
- **Post-Settlement Erasure:** Once a customer's khata balance reaches `0`, the shop owner can delete the customer's personal details (`name`, `phone`) cleanly.

### 4.4 Error Logging Hygiene

- Unhandled exceptions are caught and logged locally on the phone for debugging without attaching customer names, phone numbers, or khata notes (`BB-PRD` / Release Gate).

---

## 5. Regulatory & Legal Alignment

### 5.1 India's Digital Personal Data Protection (DPDP) Rules, 2025

India's DPDP Rules, 2025 phase in over time, with most business obligations taking effect from **May 2027**. BillBench aligns early with core data protection principles and requires legal review prior to any public commercial launch:

| DPDP Principle | BillBench Design Alignment |
| :--- | :--- |
| **Data Minimization** | Optional customer phone numbers; no Aadhaar/PAN/bank credentials collected |
| **Purpose Limitation** | Customer records used solely for shop billing, khata tracking, and owner-initiated statements |
| **Notice & Transparency** | Plain-language privacy notice covering local storage, optional crash reporting, and OS speech routing |
| **Erasure & Correction** | Owner can update details or erase customer personal data once khata dues are settled |
| **Data Residency** | 100% of operational data remains on the shopkeeper's physical phone |

### 5.2 Payment & Lending Regulation Boundaries

- BillBench records cash, UPI, and khata entries and renders NPCI UPI Intent links (`upi://pay?...` per NPCI Linking Spec 1.6), but **never** holds, settles, or transfers funds and **never** offers lending or interest calculation.
- Adding payment aggregation, automated verification via a payment gateway, or credit lending in future versions would introduce RBI/regulatory obligations and is explicitly out of scope for Version 1.

### 5.3 Pre-Packed Goods Labelling Disclaimer

- Weight-first barcode labels carry shop name, item, quantity, rate, price, packing date, and Code 128 barcode. Pre-packed goods sold in India may carry statutory Legal Metrology / FSSAI packaging rules; shopkeepers must verify applicable local labelling laws before retail deployment.

---

## 6. Pre-Release Security Checklist

Every release candidate must satisfy the following checks before Version 1.0 publication (Phase 24–26):

```text
[ ] Salted, slow-hashed PIN enforced on Khata, Reports, Bill Cancellation, and Restore
[ ] Encrypted backup export & clean-phone restore verified with wrong-password rejection (T13)
[ ] Zero signing keys, keystores, API secrets, or real customer data in Git history
[ ] Zero audio recordings written to storage; online speech disclosure visible where applicable
[ ] Digital bill `#` payload verified to omit customer phone numbers and total khata dues
[ ] Local error logs verified to strip customer names, phone numbers, and notes
[ ] Plain-language privacy notice reviewed and any crash reporting confirmed opt-in
[ ] Customer erasure flow verified once khata balance == 0
[ ] Every pub.dev package, font, and icon verified compatible with AGPL-3.0
[ ] Legal review completed for DPDP Rules 2025 obligations ahead of May 2027
```

---

## 7. Future Security Roadmap

| Enhancement | Target Stage | Description |
| :--- | :--- | :--- |
| **SQLCipher Page Encryption** | Post-V1 Hardening | Optional hardware-keystore-backed SQLCipher encryption for the on-device SQLite file |
| **Tamper-Evident Bill Signatures** | Post-V1 Digital Bill | Optional HMAC/signature verification on digital bill fragments if shop keypairs are introduced |
| **DPDP Compliance Audit** | Pre-Public Launch | Formal legal & compliance verification ahead of May 2027 DPDP Rules enforcement |

---

## Document Cross-References

- **PRD:** [BB-PRD-001 (Product Requirements Document)](docs/01_PRD_Product_Requirements_Document.md) — Scope boundaries, user roles, and open-source goals
- **SRS:** [BB-SRS-001 (Software Requirements Specification)](docs/02_SRS_Software_Requirements_Specification.md) — Functional requirements `F1–F19`, `V1–V7`, `U1–U7`, `B1–B6`, and security NFRs
- **ADD:** [BB-ADD-001 (Architecture Design Document)](docs/03_ADD_Architecture_Design_Document.md) — 11-table SQLite schema, atomic transactions, and `#`-fragment design
- **TST:** [BB-TST-001 (Testing Strategy)](docs/04_TST_Testing_Strategy.md) — Planned tests `T1–T18`, backup restore verification, and release gate
- **RPM:** [BB-RPM-001 (Roadmap & Execution Plan)](docs/05_RPM_Project_Roadmap_Sprint_Plan.md) — 27-phase schedule, Phase 19 PIN lock, Phase 21 backups, Phase 24 AGPL-3.0 release
- **ADR:** [BB-ADR-001..012 (Architecture Decision Records)](docs/06_ADR_Architecture_Decision_Records.md) — Rationale for offline SQLite, integer paise, manual UPI confirmation, and AGPL-3.0
- **License:** [GNU AGPL-3.0 License](LICENSE)
