---
name: billbench-feature-builder
description: >-
  Implements a BillBench phase or feature cleanly following the PRD, SRS, ADD,
  and TST specifications. Use when scaffolding Flutter modules, adding Drift
  tables/repositories, building domain calculators or voice parsers, or
  implementing any F1-F19, V1-V7, U1-U7, or B1-B6 requirement.
---

# BillBench Feature Builder

Follow this workflow when implementing any feature or phase from [05_RPM_Project_Roadmap_Sprint_Plan.md](../../docs/05_RPM_Project_Roadmap_Sprint_Plan.md):

## Steps

1. **Read the Spec First:**
   - Check requirement acceptance criteria in [02_SRS_Software_Requirements_Specification.md](../../docs/02_SRS_Software_Requirements_Specification.md).
   - Check module boundaries and schema constraints in [03_ADD_Architecture_Design_Document.md](../../docs/03_ADD_Architecture_Design_Document.md).
   - Check planned verification IDs (`T1–T18`) in [04_TST_Testing_Strategy.md](../../docs/04_TST_Testing_Strategy.md).

2. **Separate Pure Domain Logic from UI & Storage:**
   - Put integer-paise math, split-tender checks, barcode routing (`SP`/`SL`/EAN), and Hindi/English phrase/budget/batch parsers in `lib/core/` or `lib/domain/` as pure Dart.
   - Put SQLite table definitions and atomic `db.transaction(...)` operations in `lib/data/`.
   - Keep `lib/features/<module>/` screens focused on Riverpod state consumption and `>= 48 dp` counter-friendly widgets.

3. **Verify Before Finishing:**
   - Run `dart run build_runner build --delete-conflicting-outputs` if Drift code changed.
   - Run `flutter analyze --no-pub` and run the **entire** affected suites — not just the new test file:
     - `flutter test --no-pub -j 4 test/unit`
     - `flutter test --no-pub -j 4 test/database`
     - `flutter test --no-pub -j 4 test/widget`
     - `flutter test --no-pub -j 4 test/integration`
   - Ensure any reads/writes to idempotent post-migration tables guard with `sqlite_master` checks so historical DB upgrade paths in `migration_matrix_test.dart` never fail.
   - Update the phase status in [05_RPM_Project_Roadmap_Sprint_Plan.md](../../docs/05_RPM_Project_Roadmap_Sprint_Plan.md) only after all `"Done when"` checks pass.
