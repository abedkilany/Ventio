# Ventio single-branch consolidation — preflight inventory

Owner target: main is the only remaining branch. Status: BLOCKED pending verified recoverable backup, reviewed integration/migration, and authorized Git ref deletion capability. No branch has been deleted or moved in this preflight. No product code, acceptance or canonical registry has been modified. No tests/builds run.

## Observed branch inventory

282 branches, including main. Names enumerated through all GitHub branch-search pages. This is a name inventory only, not a complete SHA manifest or recoverable backup. Re-enumerate all refs immediately before any operation.

- ci: 1
- codex: 17
- coordinator: 3
- fix: 1
- integration: 1
- lead: 37
- local-manager: 1
- main: 1
- manager: 1
- reports: 10
- state: 1
- worker: 208

## Critical refs observed

| Ref | Observed SHA |
| --- | --- |
| main | d659713dfb4a2bb3b6fad224fe4cca83e01bbf25 |
| worker/vads-wave-02 | d8f453279f5f3a1c6a4298789a48021997e4834c |
| reports/vads-wave-02 | b3f93dfef2a5009191c8d6c39211c36060c13a07 |
| reports/vads-wave-01 | 3dd0e7b0d7d49ecbcd98db79e39b642de15d8ef0 |
| reports/vito-timing-history | 1ab44a76017805601206398152517cc4a67fef75 |
| state/vads-wave02-delivery | 81d9c4ecd7494590934eb021c8e01de927c18599 |

Live comparison against main found diverged branches: Wave02 product candidate (138 ahead, 174 behind; 146 changed files); Wave02 reports (217 ahead, 174 behind); Wave01 reports (428 ahead, 851 behind); VITO timing history (2 ahead, 211 behind); prior state branch (3 ahead, 101 behind). Counts are observations, not a proof that every distinct commit must be merged. Do not delete these branches before preserving the unique work. Wave02 programming delivery 75/99 and central acceptance 55/99 must remain distinct. Owner final-only product verification policy remains binding.

## Open PR search

No open PRs returned by the connector search; recheck directly before deleting refs.

## Dashboard dependency

The current dashboard workflow still refers to report branches, candidate branches and timing history:
```
            git fetch --no-tags --depth=1 origin +refs/heads/main:refs/remotes/origin/main +refs/heads/reports/vito-timing-history:refs/remotes/origin/reports/vito-timing-history
            report_branch=$(python3 -c 'import json,re; b=json.load(open("tools/progress/active-wave.json"))["report_branch"]; assert re.fullmatch(r"reports/vads-wave-[0-9]{2}",b); print(b)')
            git fetch --no-tags --depth=1 origin "+refs/heads/$report_branch:refs/remotes/origin/$report_branch"
            report=$(git rev-parse "refs/remotes/origin/$report_branch")
            candidate_branch=$(python3 -c 'import json,re; b=json.load(open("tools/progress/active-wave.json"))["candidate_branch"]; assert re.fullmatch(r"worker/vads-wave-[0-9]{2}",b); print(b)')
            git fetch --no-tags --depth=1 origin "+refs/heads/$candidate_branch:refs/remotes/origin/$candidate_branch"
            python3 tools/progress/vims.py --archive-ref refs/remotes/origin/reports/vito-timing-history --candidate-ref "refs/remotes/origin/$candidate_branch"
            if git push origin HEAD:refs/heads/main; then exit 0; fi
    if: ${{ github.event_name == 'workflow_dispatch' && github.ref_name != 'main' && github.ref_name != 'reports/vads-wave-01' && github.ref_name != 'reports/vito-timing-history' }}
          git fetch --no-tags --depth=1 origin +refs/heads/reports/vito-timing-history:refs/remotes/origin/reports/vito-timing-history
          python3 tools/progress/vims.py --archive-ref refs/remotes/origin/reports/vito-timing-history --output /tmp/vims/progress-data.json
```

## Required execution gates

1. Freeze all writers and re-enumerate remote refs with git ls-remote. Mirror clone and create an external Git bundle with all refs; verify bundle and restore it into a separate location, comparing all original heads. Separately preserve Git LFS objects, if present, and submodule dependencies. Preserve immutable SHAs and audit trail; a list of branch names is not a backup.
2. Consolidate actual product candidate with main in isolated local integration, resolving conflicts without discarding the final-only verification policy, prior accepted evidence or registry. Inspect every other branch for unique useful source/evidence, and preserve unmerged WIP in backup. Do not blanket-merge 281 branches.
3. Migrate report/history files and dashboard inputs to namespaced main paths; review every workflow, script, config and document containing branch dependencies. Ensure immutable event evidence and historical reports remain reachable or recoverable. Preserve report-only dashboard validation; no product verification.
4. Verify consolidated main, required branch protection, PR dependencies, backup integrity, and current branch tips. Push only reviewed integration. Delete non-main refs only once the gates pass and no unexpected remote change occurred. Re-enumerate to establish exactly main remains.
5. No new development under this consolidation task.

## Enumerated branch names

```text
ci/targeted-verification-dispatch
codex/architecture-r001-r002
codex/chatgpt-s015-local-attachments
codex/cloud-implementation-through-s036
codex/cloud-s018-system-settings
codex/cloud1-s009-constraints
codex/cloud1-s010-relationships
codex/cloud2-s014-numbering
codex/integration-cloud-s036
codex/integration-s010-s014
codex/integration-s010-s014-office
codex/localization-check-s036
codex/refactoring-r003
codex/refactoring-r004-builder
codex/refactoring-r004-recovery
codex/refactoring-r004-runtime
codex/stage000-control-center
codex/windows-cloud-verification-s036
coordinator/vads-wave-01-L017-checkpoint
coordinator/vads-wave-01-repair
coordinator/vads-wave-01-runtime-repair
fix/standalone-record-delete
integration/vads-wave-01-repair
lead/automatic-dashboard-sync
lead/d008-dashboard-telemetry
lead/d009-owner-timestamp
lead/d018-focused-root-cause-repair
lead/d018-lm01-c03-closure
lead/d018-win1108-recovery-dialog
lead/d020-hosted-reconciliation
lead/d023-hosted-failure-repair
lead/d024-gap044-repair
lead/d024-policy-reconciliation
lead/d024-premerge-ready
lead/d024-wave01-integration
lead/d025-narrow-acceptance
lead/d026-security-closure
lead/dashboard-r2-registry-repair
lead/dashboard-truth-repair
lead/owner-team-freshness
lead/policy-linux-first-20261201
lead/progress-r004-start
lead/progress-r006-authorized
lead/progress-r006-ready
lead/r004-runtime-seam
lead/refactoring-r005-integration
lead/refactoring-r006-candidate
lead/refactoring-r006-repairs
lead/single-source-live-dashboard
lead/vads-wave-01-repair
lead/vims-1-metrics
lead/vims-2-evidence-accounting
lead/vito-1-closure
lead/vito-1-test-orchestrator
lead/wave01-final-quality
lead/wave01-security-final-gate
lead/wave02-launch
lead/wave02-live-evidence
lead/wave02-report-integrity
lead/wave02-source-closure
local-manager/d018-s049-s050-grid-repair
main
manager/d018-id348-id356-repair
reports/r003-central
reports/r004-builder
reports/r004-recovery
reports/r004-runtime
reports/r006-acceptance
reports/s013-calculations
reports/s036-targeted-acceptance
reports/vads-wave-01
reports/vads-wave-02
reports/vito-timing-history
state/vads-wave02-delivery
worker/d018-lm02-metadata-v2
worker/d018-lm02-security-v2
worker/d020-w1-id973
worker/d020-w2-id621-test-repair
worker/r006-d006-b4-prep
worker/r006-d007-lockfix
worker/s013-calculations
worker/s013-core
worker/s013-native
worker/s036-targeted-acceptance
worker/vads-wave-01
worker/vads-wave-01-d017-builder-manager
worker/vads-wave-01-d017-runtime-identity
worker/vads-wave-01-d017-security
worker/vads-wave-01-l017-s034-current-candidate-map
worker/vads-wave-01-l017-s044-999-boundary-source
worker/vads-wave-01-l017-s044-filter-edge-test-source
worker/vads-wave-01-l017-s044-implementation
worker/vads-wave-01-l017-s044-navigation
worker/vads-wave-01-l017-s044-navigation-tests
worker/vads-wave-01-l017-s044-report-boundary-tests
worker/vads-wave-01-l017-s044-report-dialog-test
worker/vads-wave-01-l017-s044-report-edge-test-source
worker/vads-wave-01-l017-s044-tests
worker/vads-wave-01-l017-s044-trace-current-refresh
worker/vads-wave-01-l017-s044-trace-reconcile
worker/vads-wave-01-l017-s044-trace-refresh
worker/vads-wave-01-l017-s045-clipboard
worker/vads-wave-01-l017-s045-details-projection-fix
worker/vads-wave-01-l017-s045-initial-projection-repair
worker/vads-wave-01-l017-s045-log01-observe-redaction
worker/vads-wave-01-l017-s045-projection-fix-trace-refresh
worker/vads-wave-01-l017-s045-revocation
worker/vads-wave-01-l017-s045-revocation-ui-fix
worker/vads-wave-01-l017-s045-scope-trace-update
worker/vads-wave-01-l017-s045-secret-restore
worker/vads-wave-01-l017-s045-security
worker/vads-wave-01-l017-s045-trace-log01-refresh
worker/vads-wave-01-l017-s045-ui
worker/vads-wave-01-l017-s046-l017-map-reconcile
worker/vads-wave-01-l017-s046-map-refresh
worker/vads-wave-01-l017-s047-current-map-refresh
worker/vads-wave-01-l018-s048-lifecycle-tests
worker/vads-wave-01-l018-s048-nav-catalog
worker/vads-wave-01-l018-s048-navigation-metadata-tests
worker/vads-wave-01-l018-s048-production-shell-test
worker/vads-wave-01-l018-s048-revocation-tests
worker/vads-wave-01-l018-s048-target-tests
worker/vads-wave-01-l018-s048-test-source-trace
worker/vads-wave-01-l018-s048-trace-lifecycle-refresh
worker/vads-wave-01-l018-s048-trace-refresh
worker/vads-wave-01-l018-s048-trace-revocation-refresh
worker/vads-wave-01-l018-s048-trace-target-refresh
worker/vads-wave-01-l020-record-noop-repair
worker/vads-wave-01-l020-s046-audit-test-source
worker/vads-wave-01-l022-s047-history-implementation
worker/vads-wave-01-s034-cross-app-core
worker/vads-wave-01-s034-l030-map
worker/vads-wave-01-s034-map
worker/vads-wave-01-s034-map-current-refresh
worker/vads-wave-01-s037
worker/vads-wave-01-s038
worker/vads-wave-01-s038-policy-test
worker/vads-wave-01-s038-trace
worker/vads-wave-01-s039
worker/vads-wave-01-s039-close
worker/vads-wave-01-s039-map
worker/vads-wave-01-s040
worker/vads-wave-01-s040-gate-test-sync-repair
worker/vads-wave-01-s040-legacy-recovery-ui-test
worker/vads-wave-01-s040-map
worker/vads-wave-01-s040-repair
worker/vads-wave-01-s041-configured-reset-test-source
worker/vads-wave-01-s041-impl
worker/vads-wave-01-s041-lifecycle-test-source
worker/vads-wave-01-s041-map
worker/vads-wave-01-s041-map-refresh
worker/vads-wave-01-s041-map-refresh-0251
worker/vads-wave-01-s041-numbering-test-source
worker/vads-wave-01-s041-operation-tests
worker/vads-wave-01-s041-protected-write-boundaries
worker/vads-wave-01-s041-remaining-assertions
worker/vads-wave-01-s041-remaining-boundaries-v2
worker/vads-wave-01-s041-role-matrix-test-source
worker/vads-wave-01-s042-map
worker/vads-wave-01-s042-map-refresh
worker/vads-wave-01-s042-permissions-test-correction
worker/vads-wave-01-s042-permissions-test-source
worker/vads-wave-01-s042-row-policy-correction-2
worker/vads-wave-01-s042-row-policy-implementation
worker/vads-wave-01-s042-row-policy-proposal
worker/vads-wave-01-s043-calc-write-source
worker/vads-wave-01-s043-consumer-tests
worker/vads-wave-01-s043-field-implementation
worker/vads-wave-01-s043-field-tests
worker/vads-wave-01-s043-live-diagnostics-closure
worker/vads-wave-01-s043-map
worker/vads-wave-01-s043-map-current-refresh
worker/vads-wave-01-s043-map-refresh
worker/vads-wave-01-s044-l017-residual-test-source
worker/vads-wave-01-s044-live-revocation-test-source
worker/vads-wave-01-s044-map
worker/vads-wave-01-s044-map-refresh
worker/vads-wave-01-s044-nav-role-matrix
worker/vads-wave-01-s044-report-bound-tests
worker/vads-wave-01-s044-report-coverage
worker/vads-wave-01-s044-report-oracle-repair
worker/vads-wave-01-s044-report-result-bound
worker/vads-wave-01-s045-current-trace-fix
worker/vads-wave-01-s045-l017-doc-reconcile
worker/vads-wave-01-s045-map
worker/vads-wave-01-s045-map-refresh
worker/vads-wave-01-s045-report-result-sensitivity
worker/vads-wave-01-s045-sensitive-copy-source
worker/vads-wave-01-s045-threat-model-trace-refresh
worker/vads-wave-01-s045-trace-current-refresh
worker/vads-wave-01-s045-trace-refresh
worker/vads-wave-01-s046-audit-implementation
worker/vads-wave-01-s046-audit-test-repair
worker/vads-wave-01-s046-map
worker/vads-wave-01-s046-map-refresh
worker/vads-wave-01-s046-record-noop-test
worker/vads-wave-01-s046-trace-currency
worker/vads-wave-01-s046-trace-current-refresh
worker/vads-wave-01-s046-trace-current-refresh-2
worker/vads-wave-01-s047-current-map-refresh
worker/vads-wave-01-s047-history-test-source
worker/vads-wave-01-s047-map
worker/vads-wave-01-s047-map-current-refresh
worker/vads-wave-01-s047-map-refresh
worker/vads-wave-01-s047-test-trace-repair
worker/vads-wave-01-s047-trace-candidate-refresh
worker/vads-wave-01-s047-trace-current-refresh
worker/vads-wave-01-s048-map
worker/vads-wave-01-s048-map-current-refresh
worker/vads-wave-01-s048-trace-current-refresh
worker/vads-wave-01-s048-uninstall-lifecycle-test
worker/vads-wave-01-s049-list-view
worker/vads-wave-01-s049-local-field-choice-repair
worker/vads-wave-01-s049-map
worker/vads-wave-01-s049-map-current-refresh
worker/vads-wave-01-s049-map-refresh-2026
worker/vads-wave-01-s049-test-completion
worker/vads-wave-01-s049-trace-current-refresh
worker/vads-wave-01-s049-trace-current-refresh-2
worker/vads-wave-01-s049-trace-current-refresh-3
worker/vads-wave-01-s050-current-map-refresh
worker/vads-wave-01-s050-grid-implementation
worker/vads-wave-01-s050-map
worker/vads-wave-01-s050-map-current-reconciliation
worker/vads-wave-01-s050-map-current-refresh
worker/vads-wave-01-s050-map-refresh
worker/vads-wave-01-s050-test-source
worker/vads-wave-01-s050-trace-current-refresh
worker/vads-wave-01-s051-form-sections-implementation
worker/vads-wave-01-s051-form-sections-map
worker/vads-wave-01-s051-form-sections-test-source
worker/vads-wave-01-s051-map
worker/vads-wave-01-s051-map-current-refresh-3
worker/vads-wave-01-s051-map-current-refresh-v2
worker/vads-wave-01-s051-map-refresh
worker/vads-wave-01-s052-current-map-refresh
worker/vads-wave-01-s052-map
worker/vads-wave-01-s052-map-current-refresh
worker/vads-wave-01-s052-map-refresh
worker/vads-wave-01-s052-search-filter-tests
worker/vads-wave-01-s053-map
worker/vads-wave-01-s053-map-current-refresh
worker/vads-wave-01-s053-map-current-refresh-2
worker/vads-wave-01-s053-map-refresh
worker/vads-wave-01-s053-sort-group-implementation
worker/vads-wave-01-s053-sort-group-tests
worker/vads-wave-01-s054-acceptance-map-refresh
worker/vads-wave-01-s054-builder-ast-test
worker/vads-wave-01-s054-builder-test-source
worker/vads-wave-01-s054-calculation-preflight
worker/vads-wave-01-s054-calculation-test-source
worker/vads-wave-01-s054-conditional-implementation
worker/vads-wave-01-s054-conditional-test-repair
worker/vads-wave-01-s054-conditional-test-source
worker/vads-wave-01-s054-grammar-tests
worker/vads-wave-01-s054-l016-policy-order-repair
worker/vads-wave-01-s054-l032-source
worker/vads-wave-01-s054-l032-test-repair
worker/vads-wave-01-s054-l033-s043-order-repair
worker/vads-wave-01-s054-map
worker/vads-wave-01-s054-map-current-refresh
worker/vads-wave-01-s054-map-current-refresh-3
worker/vads-wave-01-s054-map-refresh-2
worker/vads-wave-01-s054-row-before-condition-preflight
worker/vads-wave-01-s054-trace-current-refresh
worker/vads-wave-01-s055-current-map-refresh
worker/vads-wave-01-s055-l031-implementation
worker/vads-wave-01-s055-l031-map
worker/vads-wave-01-s055-map
worker/vads-wave-01-s055-map-current-refresh
worker/vads-wave-02
worker/vads-wave-02-coordinator-s075-before-commit
worker/vads-wave-02-r2-coordinator
worker/vads-wave-02-s056
worker/vads-wave-02-s060
worker/vads-wave-02-s064-trace
worker/vads-wave-02-s068-gap
worker/vads-wave-02-s072-authoring
worker/vads-wave-02-s072-before-commit-activation-api
worker/vads-wave-02-s072-core
worker/vads-wave-02-s073-before-commit
worker/vads-wave-02-s074-manual-refresh-form-action
```
