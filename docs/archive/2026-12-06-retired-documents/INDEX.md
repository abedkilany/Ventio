# Retired documents — 2026-12-06

Source revision: [ce7db36385fc3d342bca9e6097a10bbd39743d77](https://github.com/abedkilany/Ventio/commit/ce7db36385fc3d342bca9e6097a10bbd39743d77). This is an archival cleanup only; no mission launch, product change, verification, acceptance change or deletion of original content.

Each archived file is an exact Git blob from the source revision. Former paths retain a short historical pointer (or a current README). Original relative links and line-number citations can be inspected at the immutable source revision. Existing archives and evidence remain unchanged.

| Original path | Archive copy | Original blob SHA | Reason |
| --- | --- | --- | --- |
| `README.md` | [original](README.md) | `aeda7850141608ae97d4a83588ef314ef3158dad` | Stale project status (15/99) and superseded per-wave verification policy; replaced with a current landing page. |
| `Report.md` | [original](Report.md) | `079534d410a71b7aaf58fc4a3f96b65ab0f5d791` | Historical Stage 000 progress report; not current project status. |
| `docs/management/REPOSITORY_CONSOLIDATION_PREFLIGHT.md` | [original](docs/management/REPOSITORY_CONSOLIDATION_PREFLIGHT.md) | `204601aa2f24d43684ba5f7b4e2e50e6fe60ab86` | Pre-consolidation inventory of 282 branches and obsolete BLOCKED instructions; main is now the sole branch. |
| `docs/management/mission/DECISION_LOG.md` | [original](docs/management/mission/DECISION_LOG.md) | `30a2422ae966fd22fad3ef59f4095d69da7e54ac` | Closed Wave02 decisions; immutable archived copy already exists. |
| `docs/management/mission/WAVE02_CLOSURE_HANDOFF_R2.md` | [original](docs/management/mission/WAVE02_CLOSURE_HANDOFF_R2.md) | `cc5d011bb5f766c56343cd40aa0d78e2e7e99831` | Completed replacement-team handoff; obsolete remote branch and launch instructions. |
| `docs/management/mission/R006_D006_B4_COMPLETION_PREPARATION.md` | [original](docs/management/mission/R006_D006_B4_COMPLETION_PREPARATION.md) | `8d4cace61ed26565420c70a4c5c0eb728a47e579` | Historical preparation superseded by the reviewed R006 closure. |
| `docs/management/templates/DECISION_LOG.md` | [original](docs/management/templates/DECISION_LOG.md) | `084fdf62a0551e4bb6b8940f47111bbcdb717cab` | Old prose decision template superseded by the single-guide workflow. |
| `docs/management/templates/LEAD_DIRECTIVES.md` | [original](docs/management/templates/LEAD_DIRECTIVES.md) | `4dcbe319c79a83c9dfd1f2e4729544bd71b3be3c` | Old receipt-in-WORKER_REPORT template; structured acknowledgements now required. |
| `docs/management/templates/MISSION.md` | [original](docs/management/templates/MISSION.md) | `a637e27178395e0e2e03ed315d95fbf848d4f6e5` | Old remote branch and wave verification template. |
| `docs/management/templates/TASK_QUEUE.md` | [original](docs/management/templates/TASK_QUEUE.md) | `5945013acb29f789f5ecbac56e2201334f4e3b36` | Old prose queue and per-wave verification template. |
| `docs/management/templates/WORKER_REPORT.md` | [original](docs/management/templates/WORKER_REPORT.md) | `a2e5a47958e93031da9c479ca2c3f955528865fa` | Old duplicate report template; telemetry is now the checkpoint. |
| `docs/architecture/REFACTORING_PLAN.md` | [original](docs/architecture/REFACTORING_PLAN.md) | `96382c83a31b3542c7c568774601550fbb7ec8e1` | R001–R006 historical mission plan, not a new assignment. |
| `docs/architecture/R006_ACCEPTANCE_BATCH.md` | [original](docs/architecture/R006_ACCEPTANCE_BATCH.md) | `3806bc3e3d56f64952b2d292eea6f31ab6d4186e` | Old NOT_RUN preparation, superseded by R006 acceptance evidence. |
| `docs/coordination/IMPLEMENTATION_THROUGH_S036.md` | [original](docs/coordination/IMPLEMENTATION_THROUGH_S036.md) | `cd594abba46db6eb98e2bf9b092380d314a19785` | Old implementation mission and stage ledger; historical evidence only. |
| `docs/coordination/UNIFIED_SYNC_CORRECTION_LEDGER.md` | [original](docs/coordination/UNIFIED_SYNC_CORRECTION_LEDGER.md) | `aa0dda6376d152d99b0d03048ffbf42c9ca146d4` | Old active integration instructions for retired branches. |
| `docs/coordination/WINDOWS_CLOUD_VERIFICATION_S036.md` | [original](docs/coordination/WINDOWS_CLOUD_VERIFICATION_S036.md) | `e9de00c9e05ed9376044f80b9cf7b6005a5679e1` | Explicitly historical S036 hosted verification instructions. |
| `docs/coordination/STAGE011_CHILD_TABLES_PREPARATION.md` | [original](docs/coordination/STAGE011_CHILD_TABLES_PREPARATION.md) | `d047fd2108890aed3f0139e862440954e2ba6381` | Old preparation for delivered S011. |
| `docs/coordination/STAGE012_HIERARCHY_PREPARATION.md` | [original](docs/coordination/STAGE012_HIERARCHY_PREPARATION.md) | `b9775990f1f5655c0b2c6e887dddf391c0ef81b9` | Old preparation for delivered S012. |
| `docs/coordination/STAGE015_CHATGPT_ASSIGNMENT.md` | [original](docs/coordination/STAGE015_CHATGPT_ASSIGNMENT.md) | `3cc976cc3c9d15706af3aedbc19c6b0f2410e333` | Old assignment on retired branch. |
| `docs/coordination/STAGE018_CLOUD_ASSIGNMENT.md` | [original](docs/coordination/STAGE018_CLOUD_ASSIGNMENT.md) | `244fffcf01bfaa1002b325f3604afe280e4e56b3` | Old assignment on retired branch. |
| `docs/IMPLEMENTATION_STATUS.md` | [original](docs/IMPLEMENTATION_STATUS.md) | `e012fc0bfd35f6ea870842b2fb47c05b1410e0eb` | Historical Host/Client status; not current standalone status. |

## Intentionally retained

- AGENTS.md, MISSION.md, LEAD_DIRECTIVES.md, telemetry.json, active-wave.json, project-state.json, verification policy, architecture charter, roadmap and all acceptance criteria remain authoritative or required technical references.
- Closed Wave02 TASK_QUEUE.md and WORKER_REPORT.md at docs/management/mission remain byte-identical to the pinned report because dashboard-data-sync.yml explicitly validates their blob identities. Exact archival copies already exist under docs/archive/reports/vads-wave-02/. Retire these operational-path copies only with a reviewed MAIN_ACTIVE transition or a separately authorized compatible workflow migration.
- Historical test evidence, Host/deferred documentation, versioned specifications, scripts and workflows remain untouched. Historical material may still be required as future technical references or for reproducibility.
- The existing superseded protocol pointers are retained; their original documents were previously archived under docs/archive/operating-instructions-20261206/.
