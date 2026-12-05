# R006 final Windows verification — operator evidence and Lead disposition

Status: B1 PASS_WITH_ALLOWED_SKIPS; B2/B3 retained PASS; B4 operator verification PASS. Final human acceptance and main integration remain pending. No further execution authorized.

## Provenance
- Exact tested checkout: 745226d84695b4dc9bbb03956105fe91da975199 (worker/r006-d007-lockfix). Detached disposable Windows worktree Ventio-R006-Final. Pre-B1 git diff --quiet HEAD passed; generated plugin paths had line-ending warnings only. Empty binary diff SHA256 e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855.
- Actual B4 ordinary Debug executable SHA256 c30e3a70c8e4fa2d7489b2ad2d1730c212ea84a68855d4bbddb94b3659eaf89d. B1 integration builds subsequently replace the Debug executable; do not claim that the current binary is the original B4 binary.
- Operator-provided B1/lock console transcript received 2026-12-01; supplied text file SHA256 aab9fde0a1989e090cea153504b7aa9e4cdfa16fe9b0abd6983e3fafd5b34920. Lead read the actual supplied text. Individual original log files and B1 summary.json have not yet been independently retrieved.
- B1 evidence leaf: Ventio-R006-B1-Final-15530346b1514fb0b763cf54e849e80a under Windows TEMP. B1 command: existing Invoke-LocalWindowsVerification.ps1 -Operation full-regression -EvidenceRoot <isolated root>, no IncludeRelease.

## B1 results
| Suite | Pass | Fail | Skip |
|---|---:|---:|---:|
| Core unit | 87 | 0 | 0 |
| Core declarative contracts | 31 | 0 | 0 |
| Native unit/widget | 534 | 0 | 2 |
| Windows SQLite integration | 1 | 0 | 0 |
| Windows Builder integration | 1 | 0 | 0 |
| Total | 654 | 0 | 2 |

Final status PASS_WITH_ALLOWED_SKIPS, exit 0. Native formatter 202 files/0 changed, analyzer no issues, Core formatter 28 files/0 changed, offline dependency preparation passed. Two allowed skips are real Host offline client writes/upgraded package on another device and Windows SQLite/PostgreSQL Host reconciliation. Neither is a pass; no live distributed Host acceptance claimed. Prior diagnostic assertion and owner-session revocation failures corrected; their tests now pass. New Windows error-33 classifier test passes. Both actual integration builds pass.

## B2/B3 and B4
- B2 Windows remote 46638414916 on 299d92a: 1/0/0 PASS. B3 owner-local on scroll-only test correction committed as 7efa5af: 1/0/0 PASS. Retain exact historical provenance; no claim they were rerun on final SHA.
- B4 original local smoke and D-011 follow-up (see previous reports/directives). Fixture setup, real Windows capacity check, actual restore with owner reauthentication, verified logical DB equivalence, attachment payload hashes, unchanged pending marker and durable queue, and actual interrupted startup recovery passed per operator evidence. First restored app closed with unavailable exit code; do not invent zero. No physical equality asserted for extension DB after reauthentication. Fresh recovery postcheck passed prior DB/attachment bytes and IDs, no residue.
- Final lock summary printed in supplied transcript: PASS, 17:30:38.531–17:30:43.536 +02:00, exact SHA and executable digest above; holder PID 19264, denied PID 16780, denied exit 1 within 10-second bound; holder remained alive; workspace/backup unchanged, first lock released and fresh acquisition succeeded, owned children cleaned, output collection complete, failureReason null. Evidence leaf Ventio-R006-lock-evidence-7b25df59f00b43238f6bdeef37fb097c. Summary contains nine log digests; raw logs not retrieved. Original harness SHA 8e11418741e0d47f037f9b431c8380a0b613a6f76d8badd2aaf31a2857809105, external shared-read corrected SHA 287113e1ddaa7ea24a4bd57a3ee0ec7f5af799f68bf539338bdd61ccc13ce4c8. Harness and Flutter runtime adapter corrections were outside tracked source. Preserve failed attempt evidence. No B4 rerun.

## Disposition
Engineering execution gate passes based on owner console evidence; hold further test/build/workflow execution. Preserve and collect existing evidence only, review exact integration diff against current main, retain final tested product source, reconcile outstanding roadmap issues separately, and request Owner human acceptance before main merge. No Release, no claim of all roadmap stages accepted, no new features. Main 1d20751d79e38c41b00ba6a0ee75d210efbaeb23 and repair head 7efa5afe208fc824715685ff1a8b903f8c4e7c77 unchanged; final worker branch 745226d. Record any eventual durable test-tool corrections separately from product source provenance.

## Lead archive review and integration inventory
- Received R006-Final-Evidence.zip, 64,037 bytes, SHA256 3473fb08ef450b7a613004cc26afb22c8222ae8a7fe97e3f8efd4a69a434dc78. 34 entries; ZIP CRC check passed. Archive itself retained by Owner; this report records review, not a repository upload of the archive.
- Independently read B1 summary and native/integration raw JSON events: 534 nonhidden successful Native tests and 2 skips, SQLite 1 success, Builder 1 success, all done success true. Summary 654/0/2, no unexpected skips, exit 0, pinned Flutter 3.44.1/Dart 3.12.1, Windows x64 real device, releaseRequested false, synthetic temp cleanup succeeded. B1 17:32:07–17:37:38 +02:00. Core counts agree with console.
- Read B4 actual restore/recovery postcheck logs and capacity evidence; both postchecks pass. Restore stderr and recovery stderr empty. All nine lock log SHA256 digests independently match summary; duplicated final summary byte-identical. Adapted script SHA256 matches D-012, source-diff.patch empty. Actual denied stderr contains required message, denied trace stops after binding before workspace lock acquisition/DB open; holder/retry/recovery traces show lock acquired before DB opens and UI ready. Archive excludes failed lock-probe logs, original fixture database/manifest and original B4 restore exit code; do not infer unavailable evidence. No further execution needed for agreed local gate.
- GitHub comparison: main 1d20751d79e38c41b00ba6a0ee75d210efbaeb23 and tested head 745226d84695b4dc9bbb03956105fe91da975199 diverged from 117453c95e678ca4b6f8f35e2f5d3a281b7cfe5e. Candidate 62 commits ahead/10 behind; main-only changes limited to AGENTS.md, local verification policy, Progress.html and three dashboard source/readme files. No overlapping changed paths in forward/reverse compare. Repair head 7efa5af is ancestor of tested head (3 commits ahead). Preserve main policy/dashboard changes via normal merge, not reset/force-push. This is comparison/path review, not an executed merge or exhaustive semantic audit. Preserve final tested product tree. Known tooling invocation defects require durable documentation/harness follow-up; temporary runtime/shared-read adapters were used successfully, original tracked runbook/harness not fixed by those local adapters.
- Lead recommends local R006 acceptance, conditional on Owner explicit human approval for merge. D-013 holds tests/builds/workflows, no Release. Integration and roadmap/dashboard reconciliation remain unperformed. Do not assign blanket roadmap or Host completion.
