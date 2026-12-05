# D-024 — ID1323 integrated focused verification

Owner-provided Windows PowerShell transcript, continuing the previously verified detached worktree `C:\Users\User\Desktop\Ventio-D024` at reported HEAD `280907fe26ef944c4406c1ffa8d43c6d78513fb7`. HEAD and cleanliness were not printed again in this transcript.

```powershell
flutter test --no-pub --reporter expanded test/security/stage044_navigation_report_role_matrix_test.dart --plain-name "S044-MAT01 anonymous and explicit DENY cannot reach Studio or saved report"
```

```text
00:00 +0: loading C:/Users/User/Desktop/Ventio-D024/packages/ventio_native_client/test/security/stage044_navigation_report_role_matrix_test.dart
00:00 +0: (setUpAll)
00:00 +0: S044-MAT01 anonymous and explicit DENY cannot reach Studio or saved report
00:16 +1: (tearDownAll)
00:16 +1: All tests passed!
```

Disposition: PASS on the reported integrated revision, based on owner transcript. No independently captured log digest or separately printed exit code. This supersedes the pending focused ID1323 disposition in the Lead-09 reconciliation snapshot. ID189 already recorded PASS in `d024-id189-windows-pass.md`. ID1368 remains the final scheduled focused selector; ID1091 retains its separate historical evidence qualification. No full regression, new worker assignments, or main merge authorized.
