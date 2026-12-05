# S009 Windows focused verification

Tested source commit: `6a8cfad3339fafd06031562b48d8b55ba9e20195`
Branch: `codex/cloud1-s009-constraints`
Date: 2026-11-29 (owner-provided Windows PowerShell transcript).

The owner fetched the remote branch and created a detached disposable worktree at `%USERPROFILE%\Desktop\Ventio-s009-6a8cfad`. Git reported HEAD at the exact requested checkpoint. No integration-branch changes were made by this verification.

From `packages/ventio_native_client`:

| Command | Exit | Result |
|---|---:|---|
| `flutter pub get --offline --enforce-lockfile` | 0 (subsequent exit guard did not throw) | Dependencies resolved; newer incompatible versions were informational only. |
| `flutter test --no-pub test/application_manager/stage009_constraints_test.dart test/application_manager/extension_store_test.dart --reporter expanded` | 0 | 59 passed, 0 failed, 0 skipped; reporter elapsed 00:17. |

The combined run includes S009 acceptance and the entire affected extension-store regression file. The supplied transcript ends with:

```text
00:17 +59: All tests passed!
Test exit code: 0
```

This is a transcription of the owner-executed Windows result, not a test run by ChatGPT. Linux formatter and analyzer evidence is recorded separately in TARGETED_REVIEW_CORRECTIONS.md and RESULTS.md. Windows formatter/analyzer were not rerun in this command. The tested code has not yet been integrated with concurrent S015 wiring; review and focused post-integration verification remain required before marking S009 AUTO-VERIFIED.
