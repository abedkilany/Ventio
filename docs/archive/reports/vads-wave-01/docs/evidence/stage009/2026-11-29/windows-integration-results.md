# S009 integration — Windows owner results

Merge commit: `b0c6bccb4c4335e1aabfe894d0b06ddeb96f1bb5` (tree `4e68608f4bf6f643bb6f7be8bfc683b73138692b`).
The owner ran the tests in a detached Windows worktree after correcting a repository-local core.worktree setting that had incorrectly pointed linked worktrees at the main checkout.

- Offline locked dependency resolution: passed.
- `flutter test --no-pub test/application_manager/stage009_constraints_test.dart test/application_manager/extension_store_test.dart test/platform/attachments --reporter expanded`: 81 passed, 0 failed, 0 skipped; elapsed 01:04; exit 0.
- `flutter analyze --no-pub` (native client): no issues found, 9.7 seconds, exit 0.
- `dart format --output=none --set-exit-if-changed` (five changed Dart source/test files): failed, two files require formatting: core metadata.dart and extension_bundle.dart. This command did not write changes.
- `git diff --check HEAD^1 HEAD`: passed.
- Normal push from 887f96f to b0c6bcc succeeded despite the earlier formatter failure; PR #1 head independently confirmed at the merge commit. No main merge.

Source: owner-supplied PowerShell transcripts. Prior isolated Windows run: 59/59. Prior Linux evidence: RESULTS.md and TARGETED_REVIEW_CORRECTIONS.md. S009 remains TESTING until formatting is corrected, reviewed and verified. No full regression, Release build or human acceptance claimed.
