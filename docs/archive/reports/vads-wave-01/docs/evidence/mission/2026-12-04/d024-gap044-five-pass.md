# D-024 — remaining five S044 selectors PASS

Owner PowerShell transcript confirms detached HEAD `59c6f6b1beac9e9c83676dcad694e5b08a3498bf`, then `flutter test --no-pub --reporter expanded test/security/stage044_direct_navigation_permissions_test.dart --name "^S044-CACHE01 (removing|and S044-REVOKE01 (logout|idle expiry|absolute expiry|workspace transition))"`.

All five named selectors passed, elapsed 2:24, including removing selected section (00:28), logout (00:55 cumulative), idle expiry (01:19), absolute expiry (01:44), workspace transition (02:24). 5 PASS, no reported failures/skips. No independently printed exit code or SDK/clean status. Prior two passing selectors on `03ef1678b3817b847adb5e726f653a5b68a3e1d0` retained; their bodies and used helper inputs were preserved by successor. S044 seven-case gap lane complete; overall 7/26, 19 remaining (18 S054, 1 S040). No broader S044 stage acceptance claimed, no main merge, no comprehensive rerun.
