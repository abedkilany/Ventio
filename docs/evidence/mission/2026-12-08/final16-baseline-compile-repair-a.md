# Baseline compile repair A — 2026-12-08

Owner approved direct Lead repair after cancelled VITO baseline [48112650175](https://github.com/abedkilany/Ventio/actions/runs/48112650175). This is the first, mechanical production-source tranche, not a new acceptance or release. Baseline source 62c2757e578d48f688c25b7d96752ae6f80a4272; original tested revision 60e48f040eebde3acc6e87a46ec7c5b46b4e76e0. No comprehensive rerun, no targeted execution in this commit, no new branches, no acceptance/registry change. All changed source awaits verification.

## Changes

- Correct two named-parameter delimiters and missing dashboard predicate parenthesis.
- Retain scalar-safe grid display implementation rather than duplicate broad stringification.
- Import the canonical RecordScope type.
- Remove invalid const constructor modifier while preserving immutable KPI map copy.
- Return the actual saved workspace preferences to the existing callback.
- Specify immutable sharing recipient and label collection types.
- Use an explicit negated filter predicate; retain all validation.
- Guard missing business-rule target field before constructing its reference.
- Use the actual ContractError.details member.

Affected source files: 11. No test assertions changed. Review and verify all source changes against actual Dart analyzer/targeted regression execution before closing. Remaining production blockers: missing dashboard required-parameter helper in extension_details_page.dart, record-details print metadata comparisons/nullable context and session access, unsupported exclusive file-open mode in three filesystem services. Do not bypass security guards or use nonexclusive replacement writes. Test source compilation, shared localization failure, S080 teardown, Core runner/dependency problems, behavioral failures, unexecuted tests and VITO timeouts remain separate work. Historical failures retained. No claim of compilation success until verification.
