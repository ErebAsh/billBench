# UI Wireframes & Complete Screen Flows

## BillBench — Mobile App (12 Screens + Counter Overlays) & Customer Digital Bill Page

| Field | Value |
| :--- | :--- |
| **Document ID** | BB-UI-001 |
| **Version** | 1.0 |
| **Target Viewport** | Low-Cost Android (`360 × 800 dp` baseline, bright-light high contrast) |
| **Minimum Touch Target** | `48 × 48 dp` across all interactive controls |
| **Cross-References** | [BB-PRD-001](01_PRD_Product_Requirements_Document.md) • [BB-SRS-001](02_SRS_Software_Requirements_Specification.md) • [BB-ADD-001](03_ADD_Architecture_Design_Document.md) • [BB-SEC-001](../SECURITY.md) |

---

## Table of Contents

1. [Navigation Map & PIN Security Gates](#1-navigation-map--pin-security-gates)
2. [Layout Grid & Counter Ergonomic Rules](#2-layout-grid--counter-ergonomic-rules)
3. [Screen 1: First-Run Setup (`SetupScreen`)](#3-screen-1-first-run-setup-setupscreen)
4. [Screen 2: Home Launchpad (`HomeScreen`)](#4-screen-2-home-launchpad-homescreen)
5. [Screen 3: Products Catalog & Low-Stock Alert (`ProductsScreen` / `LowStockScreen`)](#5-screen-3-products-catalog--low-stock-alert-productsscreen--lowstockscreen)
6. [Screen 4: Product Form & Alias Editor (`ProductFormScreen`)](#6-screen-4-product-form--alias-editor-productformscreen)
7. [Screen 5: Weight-First & Budget Label Maker (`LabelMakerScreen`)](#7-screen-5-weight-first--budget-label-maker-labelmakerscreen)
8. [Screen 6: Billing Counter, Voice Drafts, Hold Cart & Icon Mode (`BillingScreen`)](#8-screen-6-billing-counter-voice-drafts-hold-cart--icon-mode-billingscreen)
9. [Screen 7: Split Checkout & Dynamic NPCI UPI QR (`CheckoutScreen`)](#9-screen-7-split-checkout--dynamic-npci-upi-qr-checkoutscreen)
10. [Screen 8: Bill Detail, Digital Bill QR & PIN Cancellation (`BillDetailScreen`)](#10-screen-8-bill-detail-digital-bill-qr--pin-cancellation-billdetailscreen)
11. [Screen 9: PIN-Locked Khata List (`KhataListScreen`)](#11-screen-9-pin-locked-khata-list-khatalistscreen)
12. [Screen 10: Customer Ledger & Itemized Khata Slip (`CustomerLedgerScreen`)](#12-screen-10-customer-ledger--itemized-khata-slip-customerledgerscreen)
13. [Screen 11: Reports & Daily Cash Closing (`ReportsScreen`)](#13-screen-11-reports--daily-cash-closing-reportsscreen)
14. [Screen 12: Settings, Printer, Encrypted Backup & About (`SettingsScreen`)](#14-screen-12-settings-printer-encrypted-backup--about-settingsscreen)
15. [Customer Web View: Serverless Digital Bill Page (`web_bill/`)](#15-customer-web-view-serverless-digital-bill-page-web_bill)
16. [Shared Security & System Dialogs (`PinPromptDialog`)](#16-shared-security--system-dialogs-pinpromptdialog)

---

## 1. Navigation Map & PIN Security Gates

```mermaid
flowchart TD
    Launch["App Launch"] --> CheckShop{"shop row exists?"}
    CheckShop -- "No (First Run)" --> Setup["1. SetupScreen"]
    Setup --> Home["2. HomeScreen"]
    CheckShop -- "Yes" --> Home

    Home --> Billing["6. BillingScreen (Counter)"]
    Home --> Labels["5. LabelMakerScreen"]
    Home --> Products["3. ProductsScreen"]
    Home --> PinKhata{"PIN Gate"}
    Home --> PinReports{"PIN Gate"}
    Home --> Settings["12. SettingsScreen"]

    Products --> ProductForm["4. ProductFormScreen"]
    Products --> LowStock["3A. LowStockScreen"]

    Billing --> QuickSheet["6A. QuickItem / Budget Sheet"]
    Billing --> HoldSheet["6B. Parked Carts Sheet"]
    Billing --> VoiceSheet["6C. Voice Draft Sheet"]
    Billing --> IconMode["6E. Icon Mode View"]
    Billing --> Checkout["7. CheckoutScreen"]

    Checkout --> UpiQR["7A. NPCI UPI QR Dialog"]
    Checkout --> BillDetail["8. BillDetailScreen"]
    BillDetail --> ScanBillQR["8A. Scan Digital Bill QR / Fallback"]
    BillDetail --> PinCancel{"PIN Gate"} --> CancelDlg["8B. Cancel Bill Dialog"]

    PinKhata --> KhataList["9. KhataListScreen"]
    KhataList --> CustomerLedger["10. CustomerLedgerScreen"]
    PinReports --> Reports["11. Reports & Daily Closing"]

    Settings --> PrinterSet["12A. Printer Settings"]
    Settings --> BackupSet["12B. Encrypted Backup & Restore (PIN)"]
    Settings --> About["12C. About & Privacy"]

    ScanBillQR -. "Customer Camera" .-> WebBill["15. Static Digital Bill Page (# fragment)"]
```

---

## 2. Layout Grid & Counter Ergonomic Rules

| Token / Rule | Specification |
| :--- | :--- |
| **Viewport Baseline** | `360 × 800 dp` single-column layout (`16 dp` outer margin, `12 dp` card gaps) |
| **Touch Target Floor** | Every button, chip, icon toggle, and list action is `>= 48 dp` high (`56–64 dp` for primary CTA bars) |
| **Daylight Contrast** | Pure light surface (`#FFFFFF` / `#F8FAFC`), high-contrast `#0F172A` text, `#047857` primary confirm, `#B45309` pending/warning, `#B91C1C` cancel/error |
| **Zero Silent Mutations** | Voice drafts require explicit **Confirm**; UPI QRs require manual **Payment Received**; bill cancellations require **PIN** |
| **Hardware Fallbacks** | Camera off/dim → Torch + Search + Quick buttons; Mic off → `<= 3`-tap manual entry; BT printer absent → A4 `3 × 8` PDF |
| **Production UI Discipline** | **Zero AI-cliché tropes:** No sparkle icons (`✨` / `auto_awesome`), neon gradients, glowing pills, or "AI" badges—strictly clean, utilitarian Material 3 retail UI |
| **License Placement** | Keep counter screens, Settings rows, and customer receipts clean; show the `AGPL-3.0` license name only inside **About BillBench (`12C`)** and `LICENSE` files |

---

## 3. Screen 1: First-Run Setup (`SetupScreen`)

**Purpose:** Configure shop identity, NPCI UPI ID, language, and salted slow-hashed shopkeeper PIN (`F1`).

```text
+------------------------------------------+
|  BillBench Setup                         |
+------------------------------------------+
|  Language:  (●) English   ( ) हिन्दी     |
|                                          |
|  Shop Name *                             |
|  [ Sharma Kirana Store                 ] |
|                                          |
|  Shop Phone (Optional)                   |
|  [ 98XXXXXXXX                          ] |
|                                          |
|  Address (Optional, shown on bills)      |
|  [ Main Market, Ward 4                 ] |
|                                          |
|  UPI ID for Payment QR                   |
|  [ sharma.kirana@upi                   ] |
|  ℹ Used for dynamic upi://pay QRs only.  |
|                                          |
|  Shopkeeper PIN * (4–6 digits)           |
|  [ • • • •                             ] |
|  Confirm PIN *                           |
|  [ • • • •                             ] |
|  ℹ Locks Khata, Reports, Cancel, Restore |
|                                          |
|  [         SAVE & OPEN SHOP ->         ] |
+------------------------------------------+
```

---

## 4. Screen 2: Home Launchpad (`HomeScreen`)

**Purpose:** One-tap counter launchpad showing today's KPIs, optional weekly backup reminder, and 4 primary tiles.

```text
+------------------------------------------+
|  Sharma Kirana Store    [Reports] [Gear] |
+------------------------------------------+
|  ! Backup overdue (9 days)  [Backup Now] |  <- shown only if > 7 days
|------------------------------------------|
|  +------------+ +------------+ +-------+ |
|  | Today Sale | | Total Due  | | Low   | |
|  |  ₹4,820.00 | |  ₹3,150.00 | | Stock | |
|  |  18 bills  | |  7 custs   | |   4   | |
|  +------------+ +------------+ +-------+ |
|                                          |
|  +------------------+ +----------------+ |
|  |                  | |                | |
|  |   [CART ICON]    | |  [TAG ICON]    | |
|  |    NEW BILL      | |    LABELS      | |
|  |   Scan / Voice   | | Weigh & Print  | |
|  +------------------+ +----------------+ |
|                                          |
|  +------------------+ +----------------+ |
|  |                  | |                | |
|  |   [BOOK ICON]    | |  [BOX ICON]    | |
|  |      KHATA       | |   PRODUCTS     | |
|  |   PIN Locked     | |  Catalog/Stock | |
|  +------------------+ +----------------+ |
|                                          |
|  Recent Bills ->                         |
|  • #BB-1042  ₹245.00  UPI+Cash   2m ago  |
|  • #BB-1041  ₹120.00  Khata     14m ago  |
+------------------------------------------+
```

---

## 5. Screen 3: Products Catalog & Low-Stock Alert (`ProductsScreen` / `LowStockScreen`)

**Purpose:** Search across English `name`, `local_name`, `barcode`, and `product_aliases`; manage active/inactive catalog (`F2`) and low-stock restocking (`F13`, `F14`).

```text
ProductsScreen:                              LowStockScreen (3A):
+------------------------------------------+ +------------------------------------------+
| <- Products            [Low Stock (4)]   | | <- Low Stock Alerts (4)    [Share List]  |
+------------------------------------------+ +------------------------------------------+
| [ Q  Search name, hindi, alias, barcode ]| | Items at or below low-stock limit:       |
| [ All ]   [ Low Stock (4) ]  [ Inactive ]| |                                          |
|------------------------------------------| | +--------------------------------------+ |
| +--------------------------------------+ | | | Toor Dal (तूर दाल)                   | |
| | [IMG] Sugar (चीनी)         ₹44.00/kg | | | | Stock: 2.0 kg (Limit: 5.0 kg)        | |
| |       Stock: 18.5 kg  • 2 aliases    | | | |                     [ + Restock ]    | |
| +--------------------------------------+ | | +--------------------------------------+ |
| +--------------------------------------+ | | +--------------------------------------+ |
| | [IMG] Parle-G Gold         ₹10.00/pc | | | | Parle-G Gold                         | |
| |       Stock: 3 pc  [! LOW] • EAN     | | | | Stock: 3 pc (Limit: 10 pc)           | |
| +--------------------------------------+ | | |                     [ + Restock ]    | |
|                                          | | +--------------------------------------+ |
| Empty Catalog State:                     | |                                          |
|   "No products added yet. Tap + Add      | | Restock Dialog:                          |
|    to register your first item."         | |  [ +5 kg ] [ +10 kg ] [ Custom qty ]     |
|                          [ + Add Item ]  | |  Records stock_movements ('purchase')    |
+------------------------------------------+ +------------------------------------------+
```

---

## 6. Screen 4: Product Form & Alias Editor (`ProductFormScreen`)

**Purpose:** Create/edit product, capture manufacturer barcode (`F3`), adjust stock (`F13`), and edit voice nicknames (`U1`).

```text
+------------------------------------------+
| <- Add / Edit Product           [Save]   |
+------------------------------------------+
|  [ + Photo ]   Item Name *               |
|  (optional)    [ Sugar                 ] |
|                Local Name (Hindi/Local)  |
|                [ चीनी                  ] |
|                                          |
|  Unit *   (●) kg   ( ) litre   ( ) piece |
|                                          |
|  Selling Price (₹ per kg) *              |
|  [ 44.00                               ] |
|                                          |
|  Barcode (Optional)                      |
|  [ 8901058001122          ] [Scan EAN]   |
|  (Duplicate barcode prompts: Open item?) |
|                                          |
|  Opening / Current Stock    Low Limit    |
|  [ 25.000 kg      ]         [ 5.000 kg ] |
|                                          |
|  Voice Aliases (U1):                     |
|  [ cheeni x ] [ shakkar x ]  [+ Add]     |
|                                          |
|  [ Deactivate Product ]   [ Save Item ]  |
+------------------------------------------+
```

---

## 7. Screen 5: Weight-First & Budget Label Maker (`LabelMakerScreen`)

**Purpose:** Generate unique `SL<id>` Code 128 weighed pack labels (locking `price_paise` snapshot) or `SP<id>` shop-pack labels, and output A4 `3 × 8` PDF (`F5`) or `50 × 25 mm` thermal sticker (`F6`).

```text
+------------------------------------------+
| <- Label Maker              [Print Jobs] |
+------------------------------------------+
|  1. Product: [ Sugar (₹44.00/kg)    v ]  |
|                                          |
|  2. Mode:  (●) By Weight  ( ) By ₹ Budget|
|     [ 250g ] [ 500g ] [ 750g ] [ 1 kg ]  |
|     Custom (g): [ 750                 ]  |
|     (In ₹ Budget mode: enter ₹20 -> 455g)|
|                                          |
|  3. Copies:   [ - ]   4   [ + ]          |
|     (Creates 4 unique SL codes)          |
|------------------------------------------|
|  LIVE LABEL PREVIEW (50 x 25 mm / A4)    |
|  +------------------------------------+  |
|  | SHARMA KIRANA STORE     05-12-2026 |  |
|  | Sugar (चीनी)      750 g    ₹33.00  |  |
|  | Rate: ₹44.00/kg                    |  |
|  |   ||| |||| | || ||| |||| | |||     |  |
|  |               SL1048               |  |
|  +------------------------------------+  |
|                                          |
|  [ Export A4 3x8 PDF ] [ Thermal Print ] |
+------------------------------------------+
```

---

## 8. Screen 6: Billing Counter, Voice Drafts, Hold Cart & Icon Mode (`BillingScreen`)

### 8.1 Primary Billing Counter Screen (`BillingScreen`)

```text
+------------------------------------------+
| <- Bill   [Hold(1)] [Icon] [Mic] [Search]|
+------------------------------------------+
| +--------------------------------------+ |
| |  [   Rear Camera Scan Viewport   ]   | |
| |  Aim at EAN / SP / SL barcode [Torch]| |
| +--------------------------------------+ |
|  ! Low stock warning: Parle-G (-1 left)  |  <- non-blocking warning
|------------------------------------------|
|  Sugar (चीनी)           750 g    ₹33.00  |
|  [ SL1048 • Snapshot ]          [Trash]  |
|  --------------------------------------  |
|  Soap Lux             [-] 2 [+]  ₹60.00  |
|  ₹30.00/pc                      [Trash]  |
|  --------------------------------------  |
|  Sugar (₹-Budget)       455 g    ₹20.00  |
|  Locked ₹20.00                  [Trash]  |
|------------------------------------------|
|  Quick: [Rice] [Atta] [Dal] [Oil] [More] |
+------------------------------------------|
|  3 items | TOTAL ₹113.00   [ CHECKOUT ]  |
+------------------------------------------+
```

### 8.2 Counter Overlays (`6A` Quick Sheet, `6B` Hold Carts, `6C` Voice Draft Sheet, `6D` Scan Alerts)

```text
6A. Quick Item / Budget Sheet (<= 3 taps):   6B. Hold / Parked Carts Sheet (U5):
+------------------------------------------+ +------------------------------------------+
| Sugar (₹44.00/kg)                    [X] | | Parked Carts (2)                     [X] |
+------------------------------------------+ +------------------------------------------+
| (●) Weight (g)      ( ) ₹ Budget         | | Cart #1 • 2m ago • 3 items • ₹113.00     |
| [ 100g ] [ 250g ] [ 500g ] [ 750g ]      | | (Includes SL1048 lock)      [ Resume ]   |
| [ 1 kg ] [ 2 kg ] [ Custom: ____ g ]     | | ---------------------------------------- |
|                                          | | Cart #2 • 6m ago • 1 item  • ₹44.00      |
| Computed Total: ₹22.00                   | |                             [ Resume ]   |
| [            ADD TO BILL               ] | | *(Current cart auto-parks on resume)*    |
+------------------------------------------+ +------------------------------------------+

6C. Voice Draft Review Sheet (V1–V7, U1, U2): 6D. Scan Error / Unknown Prompts (T4, T5):
+------------------------------------------+ +------------------------------------------+
| Heard: "aadha kilo cheeni aur 20 ki dal" | | [!] Label SL1048 Already Sold            |
| ℹ Offline STT Active (Airplane-Safe)     | | Sold in Bill #BB-1040. Cannot bill twice.|
|------------------------------------------| |                            [ Dismiss ]   |
| 1. Sugar (चीनी) • 500 g          ₹22.00  | | ---------------------------------------- |
|    [Confirm] [Correct] [Qty]      [X]    | | [?] Unknown Barcode: 8901234009911       |
| ---------------------------------------- | | Not found in catalog.                    |
| 2. Multiple matches for "dal" (V3):      | | [ Cancel ]       [ + Add New Product ]   |
|    (●) Toor Dal  333 g (₹20.00)          | +------------------------------------------+
|    ( ) Moong Dal 286 g (₹20.00)          |
|    [Confirm] [Save Alias U1?]     [X]    |
|------------------------------------------|
|  Unknown spoken item? [ + Add Product ]  |
|  [  Cancel  ]        [ CONFIRM ALL (2) ] |
+------------------------------------------+
```

### 8.3 Icon Mode Billing View (`6E` — `F19`, Picture-Driven + `flutter_tts`)

```text
+------------------------------------------+
| <- Icon Billing        [TTS: ON] [Normal]|
+------------------------------------------+
|  +----------------+  +----------------+  |
|  |   [RICE IMG]   |  |  [SUGAR IMG]   |  |
|  |     RICE       |  |     SUGAR      |  |
|  +----------------+  +----------------+  |
|  +----------------+  +----------------+  |
|  |   [ATTA IMG]   |  |   [OIL IMG]    |  |
|  |     ATTA       |  |      OIL       |  |
|  +----------------+  +----------------+  |
|  +----------------+  +----------------+  |
|  |   [MILK IMG]   |  |   [SOAP IMG]   |  |
|  |     MILK       |  |      SOAP      |  |
|  +----------------+  +----------------+  |
|------------------------------------------|
|  Tap item -> Tap [1/4][1/2][1kg] or [₹20]|
|  2 items | ₹64.00      [  NEXT: PAY -> ] |
+------------------------------------------+
```

---

## 9. Screen 7: Split Checkout & Dynamic NPCI UPI QR (`CheckoutScreen`)

**Purpose:** Apply discount (`<= subtotal`), split payment across Cash + UPI + Khata (`T6`, `T7`), and verify UPI receipt manually (`F11`).

```text
CheckoutScreen:                              7A. NPCI UPI QR Dialog (F11):
+------------------------------------------+ +------------------------------------------+
| <- Checkout                              | | Scan to Pay via UPI                [X] |
+------------------------------------------+ +------------------------------------------+
|  Subtotal:                      ₹113.00  | |      Sharma Kirana Store                 |
|  Discount (₹): [ 3.00     ]     - ₹3.00  | |      Amount:  ₹60.00                   |
|  --------------------------------------  | |                                          |
|  BILL TOTAL:                    ₹110.00  | |      +--------------------------+        |
|                                          | |      |  ██ ███  ██ ███  ██ ██  |        |
|  Quick Mode: [Cash] [UPI] [Khata] [Split]| |      |  ██  UPI QR CODE    ██  |        |
|                                          | |      |  ██ ███  ██ ███  ██ ██  |        |
|  Cash Received (₹):   [ 20.00         ]  | |      +--------------------------+        |
|  UPI Amount (₹):      [ 60.00         ]  | |      Ref: BB-1043 • sharma.kirana@upi    |
|  Khata Credit (₹):    [ 30.00         ]  | |                                          |
|  --------------------------------------  | |  ! Verify credit in your UPI app before  |
|  Split Sum: ₹110.00  (Remaining: ₹0.00)  | |    tapping Payment Received.             |
|                                          | |                                          |
|  Customer (required when Khata > 0):     | |  [ Cancel ]         [ Payment Received ] |
|  [ Ramesh Verma (Due: ₹200) v ] [+ New]  | +------------------------------------------+
|  ! Credit limit warning if exceeded      |
|                                          |
|  [  SHOW UPI QR & COMPLETE BILL ->     ] |
+------------------------------------------+
```

---

## 10. Screen 8: Bill Detail, Digital Bill QR & PIN Cancellation (`BillDetailScreen`)

**Purpose:** Inspect immutable snapshot bill, launch customer `#`-fragment QR (`B1–B6`), share PDF/text (`F15`), or cancel via PIN (`T10`).

```text
BillDetailScreen:                            8A. Scan Bill QR / Fallback (B6):
+------------------------------------------+ +------------------------------------------+
| <- Bill #BB-1043               [ FINAL ] | | Customer Digital Bill QR             [X] |
+------------------------------------------+ +------------------------------------------+
|  05 Dec 2026, 07:15 PM                   | |      +--------------------------+        |
|  Customer: Ramesh Verma                  | |      |  ██ Digital Bill QR ██  |        |
|------------------------------------------| |      |  (URL # compressed data) |        |
|  Sugar          750 g            ₹33.00  | |      +--------------------------+        |
|  Soap Lux       2 pc             ₹60.00  | |  Customer scans to view & pay offline    |
|  Sugar (₹20)    455 g            ₹20.00  | |  from server (zero PII in link).         |
|------------------------------------------| |                                          |
|  Subtotal: ₹113.00   Discount:  -₹3.00   | |  *If 30+ items (QR too dense):*          |
|  Total:    ₹110.00                       | |  "Bill too long for QR (32 items)."      |
|  Paid: Cash ₹20 | UPI ₹60 | Khata ₹30    | |  [ Share PDF ]         [ Share Text ]    |
|                                          | +------------------------------------------+
|  [ Scan Bill QR ]  [ Share ]  [ Print ]  |
|                                          | 8B. Cancel Bill Dialog (PIN Gated - T10):
|  [ Cancel Bill (PIN Required) ]          | +------------------------------------------+
+------------------------------------------+ | Bill #BB-1043 cancelled.                 |
                                             | • Stock restored (+1205 g, +2 pc)        |
                                             | • Khata reversed (-₹30.00)               |
                                             | • Refund to customer: Cash ₹20 + UPI ₹60 |
                                             |                              [ Done ]    |
                                             +------------------------------------------+
```

---

## 11. Screen 9: PIN-Locked Khata List (`KhataListScreen`)

**Purpose:** Manage customer credit accounts (`F12`), view total receivables, and add customers.

```text
+------------------------------------------+
| <- Khata (Credit Book)      [+ Customer] |
+------------------------------------------+
|  Total Shop Receivables:      ₹3,150.00  |
|  7 customers with balance > ₹0           |
|------------------------------------------|
|  [ Q  Search customer name or phone    ] |
|  Sort: (●) Highest Due   ( ) Recent      |
|------------------------------------------|
|  +------------------------------------+  |
|  | Ramesh Verma              ₹230.00  |  |
|  | 98XXXXXX12 • Last: 05 Dec          |  |
|  +------------------------------------+  |
|  +------------------------------------+  |
|  | Sunita Devi               ₹140.00  |  |
|  | No phone saved • Last: 03 Dec      |  |
|  +------------------------------------+  |
|  +------------------------------------+  |
|  | Mohit Kumar                 ₹0.00  |  |
|  | Settled • Erasable                 |  |
|  +------------------------------------+  |
+------------------------------------------+
```

---

## 12. Screen 10: Customer Ledger & Itemized Khata Slip (`CustomerLedgerScreen`)

**Purpose:** Trace every credit entry (`+`) and repayment (`-`), receive Cash/UPI repayments (`F12`), share itemized khata slips (`U4`, `U6`, `T18`), and erase PII once settled.

```text
+------------------------------------------+
| <- Ramesh Verma                 [ Edit ] |
+------------------------------------------+
|  Net Balance Due:              ₹230.00   |
|  Limit: ₹1,000.00                        |
|                                          |
|  [ Receive Payment ]  [ Share Slip/QR ]  |
|------------------------------------------|
|  LEDGER ENTRIES (Append-Only):           |
|  +------------------------------------+  |
|  | 05 Dec • Bill #BB-1043     +₹30.00 |  |
|  |   Sugar 750g, Soap x2, Sugar 455g  |  |
|  +------------------------------------+  |
|  +------------------------------------+  |
|  | 02 Dec • Cash Repayment   -₹100.00 |  |
|  +------------------------------------+  |
|  +------------------------------------+  |
|  | 01 Dec • Bill #BB-1019    +₹300.00 |  |
|  |   Atta 5kg, Toor Dal 1kg           |  |
|  +------------------------------------+  |
|                                          |
|  [ Erase Customer Details ]              |  <- enabled ONLY when balance == ₹0.00
+------------------------------------------+
```

---

## 13. Screen 11: Reports & Daily Cash Closing (`ReportsScreen`)

**Purpose:** PIN-locked sales totals (`F16`) and end-of-day cash drawer reconciliation (`U3` — `day_closings`).

```text
ReportsScreen:                               11A. Daily Closing Sheet (U3):
+------------------------------------------+ +------------------------------------------+
| <- Sales Reports          [Daily Closing]| | Daily Closing (05 Dec 2026)          [X] |
+------------------------------------------+ +------------------------------------------+
|  [ Today ] [ Yesterday ] [ 7D ] [Custom] | | Opening Cash (₹):       [ 500.00       ] |
|------------------------------------------| | + Cash Sales Received:         ₹2,140.00 |
|  Net Finalized Sales:         ₹4,820.00  | | + Cash Khata Repayments:         ₹300.00 |
|  18 Final Bills • 1 Cancelled            | | - Cash Paid Out (₹):    [ 150.00       ] |
|                                          | | ---------------------------------------- |
|  By Tender Method:                       | | Expected Cash in Drawer:       ₹2,790.00 |
|  • Cash:   ₹2,140.00                     | | Counted Cash (₹):       [ 2,790.00     ] |
|  • UPI:    ₹1,980.00                     | | Variance: ₹0.00 (Matched)                |
|  • Khata:    ₹700.00                     | | Note: [                                ] |
|                                          | |                                          |
|  Top Items Sold:                         | | [          SAVE DAY CLOSING            ] |
|  1. Sugar (चीनी)      24.5 kg  ₹1,078.00 | +------------------------------------------+
|  2. Atta 5kg          12 pc    ₹2,400.00 |
+------------------------------------------+
```

---

## 14. Screen 12: Settings, Printer, Encrypted Backup & About (`SettingsScreen`)

**Purpose:** Language switching (`F18`), voice/TTS tally (`U7`), Icon Mode (`F19`), thermal printer setup (`F6`), password-encrypted backup/restore (`F17`, `T13`), and About / privacy details.

```text
+------------------------------------------+
| <- Settings                              |
+------------------------------------------+
|  SHOP & SECURITY                         |
|  • Edit Shop Profile & UPI ID         -> |
|  • Change Shopkeeper PIN              -> |
|  • Language: [ English / हिन्दी     ]    |
|                                          |
|  COUNTER & ACCESSIBILITY                 |
|  • Icon Mode (Picture Billing)   [ OFF ] |
|  • Spoken Counter Tally (TTS)    [  ON ] |
|  • Offline Voice Engine Status   [Ready] |
|                                          |
|  HARDWARE & DATA                         |
|  • Printer Setup (A4 / BT 50x25)      -> |
|  • Encrypted Backup & Restore (PIN)   -> |
|    Last backup: 2 days ago               |
|                                          |
|  LEGAL & PRIVACY                         |
|  • About BillBench & Privacy           -> |
+------------------------------------------+

12B. Encrypted Backup & Restore (T13):       12C. About & Privacy Notice:
+------------------------------------------+ +------------------------------------------+
| <- Backup & Restore                      | | <- About BillBench                       |
+------------------------------------------+ +------------------------------------------+
|  EXPORT ENCRYPTED BACKUP                 | | BillBench v1.0.0                         |
|  Password: [ •••••••••• ]                | | Source: github.com/ErebAsh/BillBench     |
|  ! Forgotten passwords CANNOT recover    | | License: GNU AGPL-3.0                    |
|    backups. Store safely off this phone. | |                                          |
|  [ Export & Share Encrypted Backup ]     | | Privacy & DPDP Notice:                   |
|                                          | | • 100% local SQLite storage; zero server |
|  RESTORE BACKUP (PIN Locked)             | | • Zero audio recordings saved to disk    |
|  [ Select .bbbak File & Restore ]        | | • OS STT fallback disclosure shown when  |
+------------------------------------------+ |   on-device offline STT is unavailable   |
                                             +------------------------------------------+
```

---

## 15. Customer Web View: Serverless Digital Bill Page (`web_bill/`)

**Purpose:** Client-side browser receipt decoded solely from the URL `#` fragment (`B1–B5`), omitting customer phone numbers and total khata dues. Tapping **Show Payment QR (B5)** or **Share PDF** opens a dedicated floating bottom sheet (`15A` or `15B`) so the main receipt stays clean and uncluttered. With internet on the scanning device, scanning the **Share PDF** QR opens the bill directly in that person's phone browser with the **Download PDF** option.

```text
+------------------------------------------+
|  BillBench • Digital Receipt             |
+------------------------------------------+
|  SHARMA KIRANA STORE                     |
|  Main Market, Ward 4 • Ph: 98XXXXXXXX    |
|  Bill #BB-1043 • 05 Dec 2026, 07:15 PM   |
|------------------------------------------|
|  ITEM                QTY          AMOUNT |
|  Sugar               750 g        ₹33.00 |
|  Soap Lux            2 pc         ₹60.00 |
|  Sugar (Budget)      455 g        ₹20.00 |
|------------------------------------------|
|  Subtotal                        ₹113.00 |
|  Discount                         -₹3.00 |
|  TOTAL                           ₹110.00 |
|  Cash ₹20.00 | Khata +₹30.00             |
|  UPI Due: ₹60.00                         |
|------------------------------------------|
|  ! Check payee name "Sharma Kirana Store"|
|    in your UPI app before paying.        |
|                                          |
|  [     PAY ₹60.00 BY UPI (B4)       ]    |  <- hidden when upiDue == 0
|  [  Show Payment QR (B5) ] [ Share PDF ] |
|------------------------------------------|
|  Powered by BillBench                    |
+------------------------------------------+
```

**Floating QR Sheets (opened by the two bottom actions):**

```text
15A. Show Payment QR (Floating Sheet):       15B. Share PDF QR (Floating Sheet):
+------------------------------------------+ +------------------------------------------+
|  Pay via UPI QR                      [X] | |  Share Bill PDF                      [X] |
+------------------------------------------+ +------------------------------------------+
|  Sharma Kirana Store                     | |  Scan QR (with internet) to open this    |
|  Amount: ₹60.00 • sharma.kirana@upi      | |  bill in their browser with PDF download:|
|                                          | |                                          |
|       +--------------------------+       | |       +--------------------------+       |
|       |  ██ ███  ██ ███  ██ ██  |       | |       |  ██ ███  ██ ███  ██ ██  |       |
|       |  ██   UPI PAY QR     ██  |       | |       |  ██  SHARE BILL QR   ██  |       |
|       |  ██ ███  ██ ███  ██ ██  |       | |       |  ██ ███  ██ ███  ██ ██  |       |
|       +--------------------------+       | |       +--------------------------+       |
|                                          | |                                          |
|  ! Check payee name before paying.       | |  Bill #BB-1043 • ₹110.00                 |
|  Ref: BB-1043 (upi://pay)                | |  Opens hosted # fragment + Download PDF  |
|                                          | |                                          |
|  [       Open UPI App Directly        ]  | |  [     Download PDF on This Phone     ]  |
+------------------------------------------+ +------------------------------------------+
```

---

## 16. Shared Security & System Dialogs (`PinPromptDialog`)

```text
+------------------------------------------+
|  Enter Shopkeeper PIN                    |
+------------------------------------------+
|  Required to open: Khata / Reports /     |
|  Cancel Bill / Restore Backup            |
|                                          |
|         [ • ] [ • ] [ • ] [   ]          |
|                                          |
|   [ 1 ]    [ 2 ]    [ 3 ]                |
|   [ 4 ]    [ 5 ]    [ 6 ]                |
|   [ 7 ]    [ 8 ]    [ 9 ]                |
|   [Clear]  [ 0 ]    [ <- ]               |
|                                          |
|  ! Incorrect PIN (cooldown after 5 tries)|
|  [ Cancel ]                   [ Unlock ] |
+------------------------------------------+
```
