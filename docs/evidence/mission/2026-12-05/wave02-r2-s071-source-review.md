# Wave 02 R2 — S071 source review

Review date: 2026-12-05 (Asia/Beirut)

## Disposition

S071 programming delivery is complete on the pinned R2 candidate. The bounded
criteria-to-source review found the required typed, bounded rule contract,
transactional Native application path, installed-active manual runner, and
authored source cases already integrated. No implementation gap requiring new
S071 code was found. This is programming-delivery accounting only; it does not
claim test execution, central acceptance, or Owner acceptance.

## Criteria trace

| Roadmap obligation | Integrated source | Authored source coverage |
| --- | --- | --- |
| Typed declarative expressions, field references, bounded operators and operations; reject unknown/unsafe capabilities | `packages/ventio_core/lib/src/business_rules.dart`; `packages/ventio_core/test/stage071_business_rules_test.dart` | `S071-CORE01`–`05` |
| Deterministic bounded evaluation over immutable snapshots | `packages/ventio_native_client/lib/src/records/local_business_rule_interpreter.dart`; `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart` | `S071-NATIVE-EVAL01`–`09` |
| Current authorization, scope, expected revisions and atomic multi-record updates with bounded outcomes | `packages/ventio_native_client/lib/src/records/local_record_repository.dart` (`applyBusinessRuleBatch`); `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart` | `S071-NATIVE-EXEC01`–`15` |
| No-code cross-record rule definition and manual execution against current selected row revisions | `packages/ventio_native_client/lib/src/application_builder/local_business_rule_run_page.dart`; `packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart` | `S071-RUNUI01`–`04` |
| Manual runner is limited to installed active extensions and rechecks current route eligibility | `packages/ventio_native_client/lib/src/application_builder/extension_details_page.dart`; `packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart` | `S071-ROUTE01`–`06` |

The runner passes selected record IDs and revisions to the service, which
applies the validated batch through the transaction-scoped repository method.
The route exposes the runner only from the active installed extension path and
revalidates state at navigation. The 39 authored identities listed above are
present in source. All remain **NOT_RUN** under D-W02-003.

No persisted active-rule registry, scheduled trigger, or automatic execution
path was introduced; those are outside S071 and S072 has its own graph format.

## Review boundary

This was a single bounded review of S071 criteria and existing integrated
source. Product tests, analyzers, formatters, builds, CI, and product
verification were not run. Lead review and all verification remain pending.
