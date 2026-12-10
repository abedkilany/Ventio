# D-DEC10-FINAL-REPAIR evidence

Run 37 and Run 38 source evidence is linked in the final repair report. This
folder preserves a compressed archive of the focused local Cloud test logs,
formatter checks and analyzer output in `targeted-local-logs.tar.gz`. Those
logs were run with Flutter 3.44.1 and Dart 3.12.1. They contain only the named
cases listed in each log; no full regression was run.

## GitHub Actions verification

All runs below use `integration/dec09-ab-repair`.

- [Windows S010/S014 authenticated numbering, final pass](https://github.com/abedkilany/Ventio/actions/runs/48444788734)
- [Windows S069 CSV paging, pass](https://github.com/abedkilany/Ventio/actions/runs/48443959829)
- [Windows S069 CSV roundtrip, pass](https://github.com/abedkilany/Ventio/actions/runs/48445477915)
- [Windows S069 formula handling, pass](https://github.com/abedkilany/Ventio/actions/runs/48445845199)
- [Windows S089 atomic publication, pass](https://github.com/abedkilany/Ventio/actions/runs/48446237086)
- [Windows Native Client analyzer, no issues](https://github.com/abedkilany/Ventio/actions/runs/48446682656)
- [First Windows S010/S014 attempt, failed on a wrong test finder key and then repaired](https://github.com/abedkilany/Ventio/actions/runs/48443881987)

## Targeted local log index

- `w1-*`: S069, S083, S089, S092, S093 and saved/Host print verification.
- `w2-*`: S070, S071, S072 draft and owner replay passes; S072 member receipt
  isolation failure is preserved separately.
- `w3-*`: S022, independent writer and S066 targeted passes.
- `manager-s071-*`: final S071 UI case after analyzer-driven UI migration.
- `manager-s075-*`: S075-NATIVE15 failure before the intended rollback assertion.
- `manager-windows-s010-first-attempt-failed.log`: original Windows finder-key
  failure; the later listed run passes.
- `manager-*-format-final.log` and `manager-*-analyzer-final.log`: final zero
  format drift / zero analyzer findings.
