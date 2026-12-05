# D-024 — ID189 integrated focused verification

Owner-provided Windows PowerShell transcript confirms detached worktree `C:\Users\User\Desktop\Ventio-D024` at exact HEAD `280907fe26ef944c4406c1ffa8d43c6d78513fb7`. `flutter pub get` completed successfully; package update notices only. Toolchain version and post-pub-get worktree cleanliness were not independently captured in this transcript.

Command from `packages/ventio_native_client`:

```powershell
flutter test --no-pub --reporter expanded test/application_manager/extension_store_test.dart --plain-name "Host field masks scrub cached values and constrain partial edits"
```

Observed output:

```text
00:00 +0: loading C:/Users/User/Desktop/Ventio-D024/packages/ventio_native_client/test/application_manager/extension_store_test.dart
00:00 +0: (setUpAll)
00:00 +0: Host field masks scrub cached values and constrain partial edits
00:00 +1: (tearDownAll)
00:00 +1: All tests passed!
```

Disposition: PASS, one focused selector on the reported integrated revision. Owner transcript, no raw log digest or separately printed exit code. Preserve prior frozen reconciliation and Lead-09 report as historical snapshots; this evidence supersedes ID189's pending focused disposition. IDs1323 and 1368 remain the only scheduled focused checks. ID1091 retains its separate historical evidence qualification. No broad regression, new worker assignment, or main merge authorized.
