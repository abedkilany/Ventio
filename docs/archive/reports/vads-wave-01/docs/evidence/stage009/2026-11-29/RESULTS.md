# Stage 009 Linux verification — 2026-11-29

Repository: `abedkilany/Ventio`
Branch: `codex/cloud1-s009-constraints`
Base: `f9d7da6f5613cc26434816ca99aae02deee58b35`
Runtime: Linux, Flutter/Dart from `/workspace/.tools`; disposable SQLite FFI files were created under the system temporary directory and deleted by test teardown.

## Commands and results

Commands ran from repository root unless a `cd` is shown. All final checks exited `0`.

| Command | Exit | Result |
|---|---:|---|
| `dart format --output=none --set-exit-if-changed packages/ventio_core/lib/src/metadata.dart packages/ventio_core/lib/src/extension_bundle.dart packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_manager/parts/extension_store_constraints.part.dart packages/ventio_native_client/test/application_manager/stage009_constraints_test.dart` | 0 | 5 files checked, 0 changed. `format-final.txt` |
| `cd packages/ventio_native_client && flutter test --no-pub test/application_manager/stage009_constraints_test.dart --reporter expanded` | 0 | 5 passed, 0 failed, 0 skipped. Real on-disk SQLite acceptance. `acceptance-final.txt` |
| `cd packages/ventio_native_client && flutter test --no-pub test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped. `regression-reference-final.txt` |
| `cd packages/ventio_native_client && flutter analyze --no-pub` | 0 | No issues found. `analyze-native-final.txt` |
| `cd packages/ventio_core && flutter analyze --no-pub` | 0 | No issues found. `analyze-core-final.txt` |
| `git diff --check` | 0 | Clean. `diff-check.txt` |

Total focused test count: **6 passed, 0 failed, 0 skipped**. No full platform suite or platform build was run.

## Failed attempts and resolution

- The first expanded acceptance-test compile omitted the import for `ContractError`; added the core contract import and reran successfully.
- The next test run expected the unchanged fixture value `B`, while the seeded value was `Beta`; corrected the assertion to verify the exact pre-update value and reran successfully.
- Initial `dart analyze` exited `4` because the analysis server tried to create `/home/agent/.dartServer/.plugin_manager` on a read-only filesystem. Retried both affected packages using `flutter analyze --no-pub`; each exited `0` with no issues.

These attempts did not require weakening assertions or changing application behavior.

## Remaining platform verification

Linux FFI confirms the transaction, collision, rollback, and restart behavior on SQLite. The Windows-native SQLite/runtime execution path itself was not available here; the Local Lead should run the focused S009 acceptance and reference regression on Windows as part of branch integration. No Windows-only source implementation remains outstanding.
