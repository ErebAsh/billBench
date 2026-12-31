---
description: Core architecture, financial math, privacy, and implementation rules for BillBench.
---

# BillBench Workspace Rules

Always follow the authoritative specifications in [docs/](../../docs/) and [SECURITY.md](../../SECURITY.md):

1. **Offline-First & Zero Server in V1:** All Must features (`F1–F5`, `F7–F13`, `F17`) must run 100% locally in SQLite via Drift (`PRAGMA foreign_keys = ON`) with zero backend API calls.
2. **Integer Paise & Whole Quantities Only:** Never use `double` or `REAL` for money or stock. Store money in `INTEGER` paise and quantities in whole `piece`, `g`, or `ml`:
   - `lineTotalPaise(pricePaise, qty, unit)`: `unit == 'piece' ? pricePaise * qty : (pricePaise * qty + 500) ~/ 1000`
   - `qtyFromBudgetPaise(budgetPaise, pricePaise)`: `(budgetPaise * 1000 + (pricePaise ~/ 2)) ~/ pricePaise` (requires `pricePaise > 0`, and lock `line_total_paise = budgetPaise`).
3. **Immutable History & Atomic Transactions:**
   - Wrap multi-table checkout and cancellation writes inside `db.transaction(...)`.
   - Never delete finalized bills or edit historical `bill_items` snapshots (`name_snapshot`, `unit_price_paise`, `line_total_paise`).
   - Cancellation requires PIN verification, sets `bills.status = 'cancelled'`, and appends reversing `stock_movements` (`reason = 'cancel'`) and negative `khata_entries`.
   - Derive customer khata balances strictly as `SUM(khata_entries.amount_paise)`.
4. **Barcodes & Voice Safety Gate (`V1–V7`):**
   - Barcodes encode compact IDs only (`SP<id>`, `SL<id>`, or manufacturer EAN). Block scanning an `SL` label if already in the active cart or `sold_bill_id != NULL`.
   - Prefer on-device offline STT (with OS fallback and online disclosure). Never auto-insert spoken items into the cart—stage an editable draft review card (`Confirm`, `Correct`, `Cancel`) and never guess ambiguous quantities.
5. **Security, Privacy & Licensing:**
   - Store `shop.pin_hash` as a salted, slow hash; lock Khata, Reports, Bill Cancellation, and Backup Restore behind PIN.
   - Never persist audio recordings to disk, never log customer PII in error logs, and never include customer phone numbers or total khata dues in `#`-fragment Digital Bill URLs.
   - Keep pure business logic in `lib/core/` and `lib/domain/` outside Flutter widgets, and verify AGPL-3.0 compatibility before adding any `pub.dev` package, font, or icon.
6. **Production-Grade UI Discipline (No AI-Generated UI Tropes):**
   - **Never** use sparkle/magic icons (`✨`, `Icons.auto_awesome`), purple/indigo-pink neon gradients, glowing pill borders, decorative glassmorphism, or "AI-powered" buzzword labels anywhere in the app or `web_bill/`. Use crisp, utilitarian, daylight-readable Material 3 surfaces and standard retail/POS icons (`mic`, `qr_code_scanner`, `print`, `receipt_long`).
   - **Minimal License Placement:** Do not show license labels (`AGPL-3.0`) on counter screens, Settings rows, printed labels, or customer Digital Bill receipts—display the license name solely inside `AboutScreen` and repository/package `LICENSE` files.
7. **Full-Suite Regression & Backward-Schema Safety Gate:**
   - **Never ship or claim verification from filtered tests alone.** After modifying code, Drift tables, repositories, routes, or screens, run `flutter analyze --no-pub` and execute the full test suites (`flutter test --no-pub -j 4 test/unit`, `test/database`, `test/widget`, and `test/integration`) so zero existing tests fail in CI.
   - **Guard Post-Migration Optional Tables:** Repository reads/writes touching idempotently added tables (e.g., `product_batches`, `loyalty_*`, `upi_payment_references`, `container_deposit_entries`, `preorders`) must check `sqlite_master` before querying when running on older historical schema versions in `migration_matrix_test.dart`.
   - **Scroll Before Widget Taps:** Whenever widget UI layouts add vertical elements, call `await tester.pumpAndSettle()` after `await tester.ensureVisible(...)` before tapping widgets in scrollable lists so layout transforms settle before hit-testing.
