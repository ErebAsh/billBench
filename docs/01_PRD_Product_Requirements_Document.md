# Product Requirements Document (PRD)

## BillBench — Offline Voice, Barcode & Khata Counter for Small Shops

| Field | Value |
| :--- | :--- |
| **Document ID** | BB-PRD-001 |
| **Version** | 1.0 |
| **Status** | Draft — Working Assumptions (Pending Shopkeeper Interviews) |
| **Author** | Himanshu Raj ([@ErebAsh](https://github.com/ErebAsh)) |
| **Created** | December 2026 |
| **Last Updated** | December 2026 |
| **Stakeholders** | Solo Developer, Pilot Shopkeepers (3–5 Stores), AGPL-3.0 Open-Source Community |
| **Platform** | Android (Flutter, Single Low-Cost Phone with Rear Camera) |

---

## Table of Contents

1. [Executive Summary](#1-executive-summary)
2. [Problem Statement & Field Validation Plan](#2-problem-statement--field-validation-plan)
3. [Existing Solutions & Competitive Landscape](#3-existing-solutions--competitive-landscape)
4. [Target Users & Personas](#4-target-users--personas)
5. [Product Vision & Objectives](#5-product-vision--objectives)
6. [Success Metrics & Evidence Targets](#6-success-metrics--evidence-targets)
7. [User Stories & Core Flows](#7-user-stories--core-flows)
8. [Feature Specifications (MoSCoW & V1 Upgrades)](#8-feature-specifications-moscow--v1-upgrades)
9. [User Experience & Design Direction](#9-user-experience--design-direction)
10. [Release Phasing](#10-release-phasing)
11. [Out of Scope (Non-Goals)](#11-out-of-scope-non-goals)
12. [Dependencies & Assumptions](#12-dependencies--assumptions)
13. [Open Questions](#13-open-questions)

---

## 1. Executive Summary

**BillBench** is an offline-first Android billing, barcode labelling, and digital *khata* (credit book) application built for small grocery and general stores in India. While large malls and supermarkets bill rapidly using dedicated barcode scanners and desktop POS systems, small neighbourhood shops still add prices manually and maintain customer credit in paper notebooks.

> **Product Statement:** *"Loose goods often have no barcode. BillBench lets a shopkeeper say what was weighed, check it and bill it."*

BillBench turns an ordinary low-cost Android smartphone into a complete billing counter: it generates Code 128 price labels for loose weighed items, scans manufacturer and shop labels via the rear camera, accepts single or multi-item spoken Hindi/English weight and rupee-budget phrases with a confirmation gate, supports hold/park carts for rush hours, generates NPCI-compatible UPI payment QRs, tracks itemized customer khata balances accurately, and issues zero-app digital bills via QR.

---

## 2. Problem Statement & Field Validation Plan

### 2.1 Core Problem Assumptions

The product thesis is built around four daily friction points in small Indian grocery/general stores (*kirana* shops):

1. **Unlabelled Loose Goods:** Everyday staples such as rice, sugar, and pulses are sold loose by weight and carry no manufacturer barcode.
2. **Slow, Error-Prone Manual Addition:** Adding prices by hand or mental math during peak customer rush slows checkout and introduces billing errors.
3. **Disputed Paper Credit (*Khata*):** Credit recorded in physical notebooks is tedious to sum, easy to misread, and prone to disputes with customers.
4. **Blind Stock Shortages:** Inventory depletion goes unnoticed until a customer asks for an out-of-stock item.

> **Validation Gate:** All four points above are **working assumptions** until confirmed or refuted through structured interviews with **5–10 local shopkeepers** in Phase 1 before coding begins.

### 2.2 Pre-Coding Shopkeeper Interview Protocol (5–10 Shops)

Before writing application code, the developer will interview 5–10 shopkeepers (with permission to record answers) using six baseline questions:

1. *How do you make a bill today?*
2. *Which goods are sold loose?*
3. *How do you record credit, and what goes wrong?*
4. *Which phone do you use, and in which language?*
5. *Would you stick labels on packs? When?*
6. *What would you pay for a printer and labels?*

**Pivot Rule:** If interviewed shopkeepers report that pre-labelling weighed packs is impractical in their workflow, weight entry at billing time (via voice or quick picker) becomes the primary billing flow rather than pre-printed labels.

---

## 3. Existing Solutions & Competitive Landscape

Small-business billing apps already exist in India (for example, **Vyapar** advertises barcode generation and scanning alongside billing). BillBench does **not** claim to be the first small-shop billing app. Instead, it differentiates through extreme focus on very small, single-phone stores.

| Dimension | Existing SMB Billing Suites (e.g., Vyapar) | BillBench Intended Difference |
| :--- | :--- | :--- |
| **Target Store** | Growing SMBs needing GST compliance and accounting | **Very small shops** billing alone on one phone, with **no accounting screens to learn** |
| **Loose Goods** | Catalog-first item selection | **Weight-first labelling** + **Rupee-budget billing** (*"₹20 ki cheeni"*) + **Multi-item offline voice** |
| **Checkout Tenders** | Invoice-oriented settlement | **Instant split checkout** (Cash + UPI + Khata combined on one bill) |
| **Accessibility** | Standard dense business menus | **Icon Mode** with large pictures and `flutter_tts` voice prompts for helpers/family members |

> **Open Competitive Audit (Phase 2):** Before claiming novelty publicly, install 2–3 existing small-shop billing apps and document a concrete feature comparison matrix.

---

## 4. Target Users & Personas

The primary operating context is a small grocery or general store where the owner (or a family helper) bills alone on a single Android phone using Indian Rupees (`₹`).

| User Role | Core Needs | Design Response |
| :--- | :--- | :--- |
| **Shop Owner** *(Primary)* | Fast checkout during rush, accurate credit dues, daily cash/sales totals | One-screen billing, PIN-protected digital khata, daily closing & sales reports |
| **Helper or Family Member** *(Secondary)* | Bill accurately without learning complex menus | Large picture tiles (≥ 48 dp touch targets), minimal buttons, optional Icon Mode with voice prompts |
| **Shop Customer** *(Indirect)* | Clear itemized bill and undisputed credit balance | Itemized WhatsApp/shareable bill or zero-app QR Digital Bill Page; shareable khata statements |

### Anti-Persona (Who Version 1 Is NOT For)
- Multi-branch supermarkets or chains needing multi-device cloud inventory sync.
- GST-registered businesses requiring formal GST tax invoices and GSTR return filing.
- Lenders or fintech platforms charging interest on credit or processing regulated payments.

---

## 5. Product Vision & Objectives

### Vision Statement

> Empower any neighbourhood shopkeeper with an ordinary Android phone to label loose goods, bill by voice or camera scan, accept split UPI/cash/credit payments, and close their register with zero accounting jargon.

### Measurable Product Objectives

| Objective | Target to Test *(Unmeasured Pre-Build Targets)* |
| :--- | :--- |
| **Fast Billing** | Complete a 5-item mixed bill in **under 60 seconds** |
| **Correct Totals** | **Zero calculation errors** across all test bills (integer paise arithmetic) |
| **Easy to Learn** | A new user creates a valid bill within **10 minutes of training** |
| **Works Offline** | Labels, billing, khata, and stock operate with **zero internet connection** |
| **Reliable Credit Record** | Every customer balance can be **traced entry-by-entry** to dated bills and repayments |

---

## 6. Success Metrics & Evidence Targets

Every public claim made for BillBench must rest on recorded tests or shop observations (see [BB-TST-001](04_TST_Testing_Strategy.md)). **No results have been collected yet.**

| Evidence Area | What Must Be Recorded |
| :--- | :--- |
| **Voice Accuracy** | ≥ 50 test phrases across multiple speakers (quiet & shop noise), device model, correct drafts, and failure cases |
| **Billing Speed** | Side-by-side timing of identical baskets using the shop's usual method vs. BillBench |
| **Offline Behaviour** | One uncut video recording in airplane mode demonstrating all offline Must features |
| **Shop Pilot** | 3–5 shops billing alongside their usual method; shops still billing weekly at pilot end |
| **Installable Build** | Signed release APK with version number and release notes |
| **Open Repository** | Public AGPL-3.0 repository with setup steps, passing CI tests, and clean commit history |
| **Known Limitations** | Transparent documentation of manual UPI confirmation and device-dependent speech behavior |

---

## 7. User Stories & Core Flows

### Key Operational Flows

1. **Billing Flow (Mixed Cart & Parallel Queue):**
   - Shopkeeper opens **New Bill** → scans packed item or weighed `SL` label with rear camera, taps quick-item buttons, searches manually, or taps **Mic** to speak one or multiple items (e.g., *"aadha kilo cheeni aur ₹20 ki dal"*).
   - Spoken phrases show an editable draft review card (`product`, `quantity`, `price`) that joins the cart **only after explicit confirmation**.
   - If another customer needs quick service mid-bill, shopkeeper taps **Hold** to park the current cart, serves the next customer, and resumes the parked cart without re-scanning.
   - Unknown scanned barcodes prompt the shopkeeper to register a new product immediately.
   - At **Checkout**, owner applies optional discount (≤ subtotal), splits tender across **Cash**, **UPI** (displaying dynamic UPI QR), and **Khata** (requires selecting a customer), and confirms.
   - Bill, items, payments, khata entry, stock movements, and sold label flags commit inside **one atomic SQLite transaction**.
   - Post-checkout options: **Scan bill** (customer opens QR digital bill page in browser), **Share** (PDF/text via share sheet), or **Print**.

2. **Label a Loose Item Flow:**
   - Select product (e.g., Sugar at ₹44/kg) → enter weight (`750 g`) → verify computed price (`₹33.00`) → print A4 sticker sheet PDF (`3 × 8`) or thermal roll (`50 × 25 mm`) with unique `SL` + label number Code 128 barcode → stick label onto pack.

3. **Receive a Khata Payment Flow:**
   - Enter PIN → open customer ledger → tap **Receive payment** → enter amount and select **Cash** or **UPI** → confirm. Balance reduces via a dated negative `khata_entries` row paired with a `payments` row.

4. **Cancel a Bill Flow:**
   - Open bill detail → tap **Cancel** → enter shopkeeper **PIN**.
   - Bill is marked `cancelled` (**never deleted**). New reversing `stock_movements` (`reason = 'cancel'`) and reversing `khata_entries` rows are appended; any refundable cash/UPI amount is displayed clearly.

---

## 8. Feature Specifications (MoSCoW & V1 Upgrades)

### 8.1 Core Functional Requirements (`F1–F19`)

Version 1 is complete only when every **Must** requirement passes its acceptance check.

| ID | Requirement | Priority | Acceptance Check |
| :--- | :--- | :--- | :--- |
| **F1** | Save shop name, phone, address, UPI ID | **Must** | Details appear on bills and UPI QR |
| **F2** | Add, edit, deactivate products (`piece`, `kg`, `litre`) | **Must** | Old bills stay unchanged after product edits |
| **F3** | Reuse a manufacturer's barcode | **Must** | Scanning it finds the saved product |
| **F4** | Create a label for a weighed or measured pack | **Must** | Label shows name, quantity, price, barcode |
| **F5** | Print labels as A4 PDF (`3 × 8` layout) | **Must** | Printed codes scan cleanly with the app |
| **F6** | Print to a Bluetooth thermal printer (`50 × 25 mm`) | **Should** | At least one tested printer model works |
| **F7** | Scan items into a cart | **Must** | Repeat scan of a packed item raises quantity |
| **F8** | Add items without barcode by search or button | **Must** | Item added in at most 3 taps |
| **F9** | Change quantity, remove item, give discount | **Must** | Total updates immediately; never below zero |
| **F10** | Split payment: Cash, UPI, Khata | **Must** | Parts add up strictly to the bill total |
| **F11** | Show UPI QR with the amount filled in | **Must** | A UPI app reads payee and exact amount |
| **F12** | Manage customers, dues, and repayments | **Must** | Balance equals exact sum of ledger entries |
| **F13** | Reduce stock on sale, restore on cancellation | **Must** | Stock matches `stock_movements` history |
| **F14** | Low-stock list, shareable | **Should** | Lists active items where `stock_qty <= low_stock_qty` |
| **F15** | Share bill as PDF or text | **Should** | Opens the phone's OS share sheet |
| **F16** | Daily and date-range sales report | **Should** | Totals match finalized bills |
| **F17** | Export and restore a password-encrypted backup | **Must** | Restore on a clean phone yields identical data |
| **F18** | English plus one local language | **Should** | All main screens translated |
| **F19** | Icon mode with voice prompts (`flutter_tts`) | **Could** | A bill can be made using pictures |

### 8.2 Voice Billing Requirements (`V1–V7`, Headline V1 Feature)

| ID | Requirement | Acceptance Check |
| :--- | :--- | :--- |
| **V1** | Recognise one item and quantity per phrase in Hindi or English (preferring on-device offline STT) | Test phrases produce the right draft line in airplane mode |
| **V2** | Never add a line without shopkeeper confirmation | Cart remains unchanged until confirmed |
| **V3** | Offer choices when several products match | `"chawal"` lists every matching rice variant |
| **V4** | Ask again if quantity or item is unclear | No quantity is ever guessed silently |
| **V5** | Keep manual entry available | Billing works normally with the microphone off |
| **V6** | **Rupee-budget loose billing:** Parse amount-first orders (`"₹20 ki cheeni"`) into rounded weight and locked total | `"₹20 ki cheeni"` at ₹44/kg stages `455 g` at `₹20.00` (`T15`) |
| **V7** | **Multi-item continuous voice batching:** Split pause/conjunction-separated phrases (`"aur"`, `"and"`) into a multi-line draft review card | `"aadha kilo cheeni aur do packet soap"` stages 2 lines before confirm (`T16`) |

### 8.3 Product Quality Upgrades (`U1–U7`, Counter & Operational Polish)

| ID | Upgrade | Acceptance Check | Target Phase |
| :--- | :--- | :--- | :--- |
| **U1** | **Correction learning:** Save corrected spoken word as a product nickname (`product_aliases`) after shopkeeper agrees | Same spoken word suggests corrected product next time | Phase 12 |
| **U2** | **Quick product setup** by scanning an unknown barcode or speaking | New product is saved only after user review | Phase 12 |
| **U3** | **Daily closing:** Reconcile expected vs. counted cash, UPI total, and new credit (`day_closings`) | Difference matches the day's recorded bills & repayments | Phase 20 |
| **U4** | **Khata reminder** with balance and UPI QR, shared by owner | Nothing is sent without explicit owner share action | Phase 18 |
| **U5** | **Hold / Park cart:** Park an active cart locally while serving another customer, then resume | Resumed cart restores items and active `SL` label locks (`T17`) | Phase 10 |
| **U6** | **Itemized khata slip:** Include dated bill line-items inside shareable khata reminders and PDF statements | Customer statement shows exact items per credit bill and matches balance (`T18`) | Phase 18 |
| **U7** | **Spoken counter tally mode:** Optional concise `flutter_tts` readout of confirmed lines and bill total | Shopkeeper and customer hear confirmed total without reading screen | Phase 12 |

### 8.4 Digital Bill Page Requirements (`B1–B6`)

| ID | Requirement | Acceptance Check |
| :--- | :--- | :--- |
| **B1** | Bill QR opens the bill in a browser, with no app to install | Tested on both Android and iPhone |
| **B2** | Shop name leads; BillBench branding appears in header and footer | Readable on a small screen and in exported PDF |
| **B3** | **Share PDF** opens a QR; scanning it (with internet) opens the bill in the scanner's browser with a **Download PDF** option | Generated PDF matches the web page; QR opens cleanly on Android & iPhone |
| **B4** | Pay button opens a UPI app with payee and amount | Shown only when a UPI amount is due |
| **B5** | Payment QR can be shown for paying from another phone | Displays same payee and amount as the button |
| **B6** | Long bills fall back to file sharing | Tested with 30-item bills |

---

## 9. User Experience & Design Direction

### 9.1 Design Principles
1. **One-Handed Counter Ergonomics:** Touch targets **≥ 48 dp**; high-contrast typography readable in bright daylight or dim shop lighting.
2. **Home Launchpad Simplicity:** Opens directly to today's sales, total dues, low-stock count, and four large buttons (**New bill**, **Labels**, **Khata**, **Products**).
3. **Zero Silent Edits:** Voice drafts always pause for confirmation; bills never vanish on cancellation; price edits never mutate historical receipts.
4. **Hardware Fallbacks Everywhere:** Camera torch toggle + quick buttons/search for slow scans; A4 PDF fallback if Bluetooth printers fail; QR payment fallback on Digital Bill Page.

### 9.2 Twelve Application Screens

| Screen | Contents | Primary Actions |
| :--- | :--- | :--- |
| **Setup** | Language, shop details, UPI ID, PIN | Save |
| **Home** | Today's sales, total dues, low-stock count | Open New bill, Labels, Khata, Products, Reports, Settings |
| **Products** | Search, picture list, stock counts | Add, edit, deactivate |
| **Product Form** | Name, local name, unit, price, barcode, stock, low-stock limit, photo | Scan barcode, save |
| **Label Maker** | Product, weight/quantity (or ₹-budget), computed price, preview, copy count | Print or save A4 PDF |
| **Billing** | Camera scanning window, cart lines, running total, quick item buttons, `[Mic]`, `[Hold]`, `[Search]` | Scan, speak, hold/resume, edit, checkout |
| **Checkout** | Total, discount, cash / UPI / khata amounts, customer selector | Show QR, confirm |
| **Bill Detail** | Items, payments, status (`final` / `cancelled`) | Scan bill QR, Share, Print, Cancel (with PIN) |
| **Khata List** | Customers and live balances | Add customer |
| **Customer** | Dated entry history, net balance | Receive payment, share itemized statement/reminder (`U4`, `U6`) |
| **Reports** | Sales by day and tender method, top items, daily closing | Choose date range, record closing |
| **Settings** | Language, printer selection, encrypted backup, PIN | Export, restore, change PIN |

---

## 10. Release Phasing

Work is structured into **27 phases across 5 stages** for one developer with milestone-driven progression ("Done when" checks rather than fixed calendar estimates):

1. **Discover (Phases 1–3):** Shopkeeper interviews (5–10 shops), existing app feature comparison, agreed Must requirements and screen sketches.
2. **Core Billing (Phases 4–10):** Flutter/Git/AGPL-3.0 setup, 11-table Drift database, shop & product CRUD, integer-paise math tests (weight & ₹-budget), Code 128 labels + A4 PDF, camera scanner, and transactional cart/billing + hold/park cart (`U5`).
3. **Voice & Money (Phases 11–15):** Typed-phrase parser (`"aadha kilo cheeni"`, `"₹20 ki cheeni"`, multi-item `"aur"` lists), on-device offline speech-to-text confirmation UI + `U1`/`U2`/`U7`, split checkout, NPCI UPI QR, and khata + repayments.
4. **Harden (Phases 16–23):** Automated CI builds & error handling, stock & low-stock alerts, bill sharing/thermal printing/`U4`/`U6` itemized khata slips, PIN lock & cancellation, sales reports & `U3` daily closing, encrypted backup & restore, local language & Icon Mode, full `T1–T18` verification.
5. **Release (Phases 24–27):** AGPL-3.0 public repo preparation, 3–5 shop pilot, Version 1.0 release, optional community/paid setup services only if requested by shops.

See [BB-RPM-001](05_RPM_Project_Roadmap_Sprint_Plan.md) for the complete 27-phase table, cost estimates, and risk fallback matrix.

---

## 11. Out of Scope (Non-Goals)

| Explicitly Excluded from Version 1 | Rationale / Future Scope |
| :--- | :--- |
| **GST tax invoices & return filing** | Target shops are very small stores without complex accounting needs (Future scope) |
| **Automatic UPI payment confirmation** | No payment gateway / bank webhook in V1; shopkeeper verifies receipt manually (Future scope) |
| **Lending or interest on credit** | App only records credit balances; interest/lending triggers financial regulation |
| **Multi-device or multi-branch sync** | Single-phone offline SQLite only in V1 (Future cloud sync) |
| **Direct weighing-scale hardware link** | Manual/voice weight entry only in V1 (Future scope) |
| **iOS release** | Android-first for target low-cost hardware; iOS App Store terms conflict with AGPL-3.0 without special review |
| **Supplier orders & sales forecasting** | Deferred beyond Version 1.0 |

---

## 12. Dependencies & Assumptions

### Dependencies
- **Flutter & Dart SDK** + `drift` / `drift_flutter`, `flutter_riverpod`, `mobile_scanner`, `barcode_widget`, `pdf`, `printing`, `share_plus`, `flutter_tts`, `speech_to_text` (plus bundled on-device offline STT engine such as Sherpa-ONNX / Vosk where supported), `intl`, `flutter_localizations`.
- **Target Phone Hardware:** Low-cost Android phone with a working rear camera and reliable local/OS speech recognition.
- **Physical Print Media:** A4 sticker sheets (`₹200–₹600`) for Must-Have labelling; optional Bluetooth thermal printer (`₹1,500–₹6,000`) + label rolls (`₹200–₹600`).

### Working Assumptions
1. Target environment is India, currency is Indian Rupees (`₹` stored as whole paise), and platform is Android.
2. Shopkeepers either already own an Android smartphone or can use an existing device.
3. Pre-packed labelled goods must comply with any applicable local legal metrology/labelling requirements checked before real retail deployment.
4. India's DPDP Rules, 2025 (obligations phasing in through May 2027) require legal advice before any wide public commercial launch.

---

## 13. Open Questions

| # | Open Question | Next Action | Status |
| :--- | :--- | :--- | :--- |
| **OQ-1** | Which features among weight-first labelling, split khata, icon mode, and voice billing do Vyapar and 2–3 competing apps already offer? | Install 2–3 apps and document a feature comparison matrix | Open (Phase 2) |
| **OQ-2** | Will shopkeepers stick barcode labels onto loose packs in advance, or prefer entering weight at billing time? | Validate across 5–10 shopkeeper interviews | Open (Phase 1) |
| **OQ-3** | Which low-cost Android minimum SDK / OS version balances `mobile_scanner` and `speech_to_text` reliability? | Test on target shopkeeper phones and record minimum version | Open (Phase 1 / 4) |
| **OQ-4** | Do personal vs. merchant UPI IDs behave consistently with `tr` parameter across Indian UPI apps? | Test `upi://pay` QRs across multiple UPI apps with both ID types | Open (Phase 14) |
| **OQ-5** | Should AGPL license headers specify `"3.0 only"` or `"3.0 or later"` and use DCO sign-offs? | Decide during license setup prior to public release | Open (Phase 4 / 24) |

---

> **Document Control:** This PRD is a living pre-implementation specification synced with `BB-SRS-001` and `BB-RPM-001`.
