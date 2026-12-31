---
name: billbench-qa-gate
description: >-
  Runs BillBench verification checks across integer-paise math, Drift atomic
  transactions, offline voice billing, security/privacy boundaries, and release
  readiness. Use when auditing code quality, running T1-T18 tests, or preparing
  a pilot or Version 1.0 release.
---

# BillBench QA & Release Gate

Use this checklist to verify changes against [04_TST_Testing_Strategy.md](../../docs/04_TST_Testing_Strategy.md) and [SECURITY.md](../../SECURITY.md):

## Automated Checks

1. Run static analysis and all full CI test suites (never rely solely on filtered test files):
   ```powershell
   flutter analyze --no-pub
   flutter test --no-pub -j 4 test/unit
   flutter test --no-pub -j 4 test/database
   flutter test --no-pub -j 4 test/widget
   flutter test --no-pub -j 4 test/integration
   ```
2. Verify all unit invariants in `test/unit/`:
   - `lineTotalPaise` (`T1`, `T2`) and `qtyFromBudgetPaise` (`T15`)
   - Discount bounds (`0 <= discount_paise <= subtotal_paise`, `T8`)
   - Split-tender conservation (`cash + upi + khata == total`, `T7`)
   - Voice phrase parser safety (`V1–V7`, `T16`)
3. Verify Drift database & transaction tests in `test/database/`:
   - Atomic rollback on simulated mid-save failure (`T9`)
   - Non-destructive PIN cancellation reversing stock & khata (`T10`)
   - Historical snapshot immutability on product price edit (`T11`)
   - Encrypted backup export & clean-phone restore (`T13`)

## Physical Device & Privacy Gate

- Confirm airplane-mode execution (`T12`) including on-device offline STT and `SL` anti-double-billing (`T4`, `T17`).
- Confirm `A4 3x8` PDF and thermal labels decode via camera scanner (`T14`).
- Confirm `#`-fragment Digital Bill payload omits customer phone numbers and total khata dues (`B1–B6`).
- Confirm zero real customer PII, signing keys, or keystores appear in `git status` or history.
