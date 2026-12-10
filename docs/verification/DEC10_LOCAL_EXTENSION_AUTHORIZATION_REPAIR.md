# D-DEC10-AUTH-FINAL | Local extension authorization

The local extension role grants and the S072 receipt isolation fix are ready for integration review. S075 remains failed. Product repair stopped after the targeted run reported the failure.

## Provenance

- Repository and branch — `abedkilany/Ventio`, `integration/dec09-ab-repair`.
- Verified starting SHA — `7c0ae46eb256ed92738889d6476ea319f4c6d951`.
- Implementation SHA — `06b5ca3298c25de1b38256dec1d59e30c68d2ec2`.
- Tested source tree — `72947f6ebd561d4e3f5cb1bb80c7b6357b3b4fc6`. Applying the archived S075 patch to the implementation SHA reproduces the tested source tree.
- Single-agent execution began at 08:27:39 UTC on 2026-12-10. Verification finished at 08:35:48 UTC, 8 minutes 9 seconds after the recorded start. The hard deadline was 08:42:39 UTC.
- Verification ran on Cloud Linux x64 with Flutter 3.44.1 and Dart 3.12.1. The test command ran from `packages/ventio_native_client`.

## Authorization contract

The local workspace owner can set ALLOW or DENY and remove effects through `setLocalExtensionRolePermission` and `removeLocalExtensionRolePermission` on `LocalExtensionStore`. Each effect is scoped to the workspace, role, exact module ID, DocType, create or update operation, and permission key. Setting an effect requires the exact declaration in the current active effective DocType metadata. Revocation can remove an effect after the declaration becomes inactive.

The S041 platform API still uses its platform key allowlist. Extension effect rows use a separate encoded key in the existing role table and do not authorize platform operations. Runtime checks verify the active declaration and S041 permission on the same SQLite executor, resolve the live session and role assignments, and require explicit ALLOW for a member. Any assigned DENY takes precedence and missing effects deny. The authenticated owner continues to derive authority from the active workspace owner pointer. Lifecycle transitions retain their owner authority. Declared action grants do not supply S042 row access or S043 field access.

## Targeted verification

| Exact test case | Result |
| --- | --- |
| S072-NATIVE-EXEC07 receipt identity is isolated per authenticated user | PASS |
| S075-NATIVE15 later field denial rolls back earlier automatic effects and records a terminal delivery failure | FAIL |

S072 passed the original receipt assertions and added coverage for owner-only administration, rejection of wildcard and undeclared keys, isolation from the platform grant API, wrong-DocType rejection, missing grants, DENY precedence across roles, and revocation while the member remains signed in. Receipt replay rechecks authorization.

S075 rejected a field permission at the extension operation grant API, proceeded with an explicit DocType update grant, and recorded a dead delivery on the first attempt. The error code assertion expected `AUTOMATION_EXECUTION_REJECTED` and received `AUTOMATION_GRAPH_INVALID`. The fixture subscribes to record updates and its first effect updates the same record, which attempts to enqueue the same trigger in its own ancestry. The existing cycle guard throws a contract error that the executor maps to the observed code. The harness preserves the application error code only, so the cycle is a source-based diagnosis. The later field denial and the subsequent rollback assertions were not reached in this run.

The S075 fixture and attempted change to the ordering of automatic field checks are archived as evidence. The integration branch keeps the original automatic S043 preflight. The exact grant mechanism and passing S072 fixture changes were selected for delivery. The final source tree omits those S075 changes and was not rerun after the failure. Verification consisted of the two exact cases above. Windows and other authorization flows were outside runtime coverage.

## Changed files

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`
- `packages/ventio_native_client/lib/src/identity/local_identity_repository.dart`
- `packages/ventio_native_client/lib/src/records/local_record_repository.dart`
- `packages/ventio_native_client/test/records/stage072_native_execution_test.dart`
- `packages/ventio_native_client/test/support/local_field_policy_fixture.dart`
- This report and the evidence files below.

[Flutter test transcript](../evidence/mission/2026-12-10/dec10-auth-final/flutter-test.log) · [Machine-readable runner events](../evidence/mission/2026-12-10/dec10-auth-final/flutter-test.jsonl) · [Withheld S075 patch](../evidence/mission/2026-12-10/dec10-auth-final/s075-withheld.patch.gz)
