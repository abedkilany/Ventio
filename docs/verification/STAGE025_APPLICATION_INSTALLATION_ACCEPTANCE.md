# Stage 025 — Application Installation Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`
**Roadmap contract:** S025, reference 78, Essential / Local; prerequisites S017, S021–S024.
**Focused evidence:** `docs/evidence/stage025/2026-11-29/`.

## Stable assertions

- `S025-AC01`: local package export carries a deterministic SHA-256 content checksum; import verifies a supplied checksum before preview, and the store rechecks it at the persistence boundary.
- `S025-AC02`: a valid declarative local bundle installs atomically as a draft, exposes its DocType screen metadata, survives database close/reopen and can be explicitly activated afterward.
- `S025-AC03`: invalid/tampered content, unsupported capabilities and missing dependencies do not create or replace an installed application.
- `S025-AC04`: a duplicate application version with changed package contents is rejected without changing the previously installed version or metadata.
- `S025-AC05`: activation is a separate transactional action; an injected SQLite activation failure rolls back and leaves the installed package in `DRAFT`.
- `S025-AC06`: package import/export remains local, declarative and independent of Host/network services.

## Baseline audit and implementation

The store already parsed bounded declarative bundles and installed them in one SQLite transaction as drafts; activation was separately guarded and transactional. The Builder already exposed a local application catalog and generated DocType-driven details/screens. The gap was local portable bundle integrity metadata. `exportLocalPackage` now adds a canonical SHA-256 `packageSha256`; local import validates it before preview, and `installLocalPackage` validates it again before invoking the existing atomic install. The UI exports/checks this package form and leaves activation as a separate action. Existing raw manifest-v0 packages without a checksum remain importable for compatibility.

The checksum detects accidental or uncoordinated payload changes. It is not a signature and does not prove who authored the package; Host review/approval remains a separate authority boundary.

## Verification results

| Command (from `packages/ventio_native_client`) | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage025_application_installation_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped; export/import/install/reopen/activate, tamper rejection with existing state preserved, duplicate version/missing dependency/unsupported capability rejection, and injected activation rollback. |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage025_application_installation_ui_test.dart --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; local package review and visible draft application/DocType screen after import. |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded` | 0 | 2 passed, 0 failed, 0 skipped; directly affected S023 dependency review and S024 API compatibility UI regressions. |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found. |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/src/application_builder/parts/studio_shell.part.dart test/application_manager/stage025_application_installation_test.dart test/application_builder/stage025_application_installation_ui_test.dart` | 0 | 6 files, 0 changes. |
| `git diff --check` | 0 | Clean. |

**Distinct S025 focused tests:** 5 passed, 0 failed, 0 skipped. The two tests from the S023 review file are directly affected regressions and are excluded from the S025 total. Exact command logs are committed in `docs/evidence/stage025/2026-11-29/`.

Tests use disposable SQLite files and a temporary SQLite trigger for the injected activation failure. No Host services, network downloads or executable extension code were used. No S010/S014 feature tests were rerun.

## Windows verification

`S025-WINDOWS_VERIFICATION_PENDING`: run on Windows x64 with Flutter 3.44.1 stable and Dart 3.12.1 from `packages/ventio_native_client`, with dependencies resolved and disposable SQLite files:

- `flutter test test/application_manager/stage025_application_installation_test.dart --reporter expanded`
- `flutter test test/application_builder/stage025_application_installation_ui_test.dart --reporter expanded`
- `flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded`
- `flutter analyze --no-pub`
- `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/src/application_builder/parts/studio_shell.part.dart test/application_manager/stage025_application_installation_test.dart test/application_builder/stage025_application_installation_ui_test.dart`

Expected: 7 distinct tests pass, 0 fail, 0 skip across the three test files (5 S025 and 2 affected regressions); analyzer and formatter pass. GitHub issue [#11](https://github.com/abedkilany/Ventio/issues/11) records checkpoint SHA `0fdef8607db8330c51d20ed7d65315ea3bc8057b`, source/test paths and exact commands.

## Later obligations

- S026 preview must verify local package checksums and must not mutate the installed catalog or business data.
- S027 sandbox must keep imported declarative definitions isolated from live records.
- S028/S029 must preserve immutable installed versions/checksums and explicit activation boundaries through update/rollback.
- S019/S020 and S030/S031 must preserve local package snapshots/checksums while protecting records during backup, restore and removal.
- Digest-less legacy v0 packages remain supported; once imported, newly exported local packages include the checksum.
