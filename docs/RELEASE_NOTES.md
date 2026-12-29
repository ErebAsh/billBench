# BillBench — Offline Voice, Barcode & Khata Counter

Turn any Android phone into a fast, **100% offline** kirana & retail billing counter — no internet connection, desktop POS, or monthly subscription required.

| Detail | Value |
| :--- | :--- |
| **Package ID** | `io.github.erebash.billbench` |
| **Minimum Android** | Android 7.0 (API 24) or higher |
| **Connectivity** | 100% Offline-First (SQLite + on-device speech & barcode scanning) |
| **Languages** | English & Hindi (`hi` / `en`) |
| **License** | AGPL-3.0-or-later |

---

## Which APK Should I Download?

Download **only the one APK** matching your device from the **Assets** section below:

| File | Best For |
| :--- | :--- |
| **`app-arm64-v8a-release.apk`** *(Recommended)* | Almost all modern Android phones (2018+) |
| **`app-armeabi-v7a-release.apk`** | Older 32-bit or entry-level Android phones |
| **`app-x86_64-release.apk`** | Android Emulators, ChromeOS, or x86_64 tablets |
| **`app-release.apk`** *(when attached)* | Universal single installer for any Android ABI |

> **Note:** On older devices or first install, choose **`app-arm64-v8a-release.apk`** first; Android will tell you immediately if your phone needs `armeabi-v7a` instead.

---

## Key Features

- **Voice Billing (Hindi & English):** Speak multi-item orders, fractional weights (*"aadha kilo cheeni"*, *"pauna kilo"*, *"1 dozen"*), and rupee budgets (*"₹20 ki dal"*) with a confirmation review gate before items enter the bill, plus alias correction learning.
- **Weight-First Barcode Labels & Printing:** Generate and print `SL` weighed-pack and `SP` shop-pack Code 128 labels on **A4 sticker sheets (3×8 PDF)** or **58mm / 80mm ESC/POS Bluetooth/LAN thermal printers**, with snapshot pricing and anti-double-billing protection.
- **Sub-Second Camera & HID Scanner Billing:** Scan product barcodes and `SL` weighed labels, park/hold parallel customer carts cleanly across app restarts, and capture live weight readings from supported weighing scales.
- **Split Checkout & NPCI UPI QR:** Accept **Cash + UPI QR + Khata** on a single atomic bill, generate dynamic `upi://pay` QR codes with exact paise amounts, and share serverless QR digital receipts viewable in any phone browser.
- **Dispute-Proof Digital Khata & Daily Accounts:** Track itemized customer credit ledgers, stock-in purchases, returns/write-offs, staff PIN roles, daily cash closing, P&L margins, and multi-counter encrypted LAN sync.
- **Digital Receipt Viewer:** [BillBench • Digital Receipt](https://erebash.github.io/billBench/)

---

## How to Install the APK

### Option A — Directly on Your Android Phone *(Recommended)*

1. **Download the APK:** Expand the **Assets** section at the bottom of this release on your phone and download **`app-arm64-v8a-release.apk`** (works on almost all modern Android phones; use `app-armeabi-v7a-release.apk` only if your phone shows an incompatible-CPU error).
2. **Open the downloaded file:** Tap the finished download notification, or open your phone's **Files / File Manager → Downloads** folder and tap the `.apk` file.
3. **Allow unknown apps (first time only):** If Android says *"For your security, your phone isn't allowed to install unknown apps from this source"*, tap **Settings**, turn on **Allow from this source** for your browser or file manager, then press **Back**.
4. **Confirm installation:** Tap **Install**.
   - If **Google Play Protect** shows a warning (common for APKs distributed outside the Play Store), tap **More details → Install anyway**.
   - If an older differently signed test build was previously installed and fails with an update conflict, uninstall the old build first (back up any important data beforehand), then install cleanly.
5. **Finish 1-minute shop setup:** Open **BillBench**, enter your **Shop Name**, choose **English** or **Hindi**, set your **4-digit Owner PIN** (and optional UPI ID), grant **Camera** / **Microphone** permissions when prompted for scanning or voice billing, and start billing 100% offline.

### Option B — From a Computer via USB (`adb`)

1. Enable **Developer options → USB debugging** on your Android phone (or boot your Android emulator) and connect via USB.
2. Download **`app-arm64-v8a-release.apk`** (or **`app-x86_64-release.apk`** for x86_64 emulators) and run:
   ```bash
   adb install -r app-arm64-v8a-release.apk
   ```
   *(On MIUI/HyperOS devices, tap **Install** on the phone screen if prompted for "Install via USB".)*

---

## Build Integrity & Verification

Every official release workflow builds reproducibly across two clean passes (`Pass A == Pass B`) and publishes verification files alongside the APKs:

- **`SHA256SUMS.txt`** — SHA-256 checksums for all APKs (`sha256sum -c SHA256SUMS.txt`)
- **`artifact_manifest.json`** — Deterministic artifact size & digest manifest
- **`sbom.cdx.json`** — CycloneDX 1.5 Software Bill of Materials
