# Core baseline source repair A

Parent 3843b6a693e91293e7a91d225ceab8527bfcc483; evidence run 48112650175, jobs 147641765862 and 147641616559. NOT_RUN. Nine test files and one production evaluator edited. No acceptance, registry, or release changes.

- Base harness: correct catalog type casts after JSON deep-copy; retain unknown-type rejection using a truly unsupported type rather than the now supported S082 currency type.
- S071: encode field operands as canonical field expressions; customer resource uses Customer rather than Invoice. Retain original denial assertions including the platform permission case. Core documentation currently specifies permission syntax and native apply-time authorization, whereas S071-CORE03 expects platform.records.update to be rejected at Core validation. That discrepancy remains open for review; no authorization bypass or weakened expectation.
- S072: derive custom fixture entry from first node, preserving parser entry validation. For ordered comparison operands explicitly present as null, return null and route to declared whenNull as S072-EVAL02 requires; missing/type-invalid snapshots still reject before evaluation, logical null operands still fail closed. Verify security and native behavior in targeted testing.
- S076/S077/S082/S083: use canonical package imports for ContractError and associated types, so W2Cases catches the same Dart library identity; fix malformed assignments in S076. Original expected error codes unchanged.
- S085: add missing English labels for the two real calculated-report outputs; do not relax label validation.
- S094 datetime grouping: remove invalid const AggregateAccessScope construction.
- Core package:test dependency and supplemental runner are a separate tranche. Early exit of legacy W2Cases means subsequent cases remain NOT_RUN. Further failures may be revealed. No tests executed.

