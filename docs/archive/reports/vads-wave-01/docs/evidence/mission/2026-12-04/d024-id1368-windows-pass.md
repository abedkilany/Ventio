# D-024 — ID1368 integrated focused verification

Owner-provided Windows PowerShell transcript, continuing the detached worktree `C:\Users\User\Desktop\Ventio-D024` at previously printed HEAD `280907fe26ef944c4406c1ffa8d43c6d78513fb7`. HEAD and cleanliness were not independently reprinted in this transcript. Flutter displayed a version availability notice; no upgrade was performed in the supplied transcript.

```powershell
flutter test --no-pub --reporter expanded test/security/stage044_navigation_report_role_matrix_test.dart --plain-name "S044-MAT01 member operation-grant matrix denies each missing read key"
```

```text
00:00 +0: loading C:/Users/User/Desktop/Ventio-D024/packages/ventio_native_client/test/security/stage044_navigation_report_role_matrix_test.dart
00:00 +0: (setUpAll)
00:00 +0: S044-MAT01 member operation-grant matrix denies each missing read key
00:39 +1: (tearDownAll)
00:39 +1: All tests passed!
```

Disposition: PASS on reported integrated revision, owner transcript; no independent raw log digest or separately printed exit code. The three focused D-024 selectors ID189, ID1323, ID1368 now have reported integrated Windows PASS. ID1091 remains separately qualified historical evidence. This is not a full integrated regression or authorization to merge main.
