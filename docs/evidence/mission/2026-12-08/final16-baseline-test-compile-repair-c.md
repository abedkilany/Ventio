# Test compilation repair C — baseline 48112650175

Parent dd50c6485598e747f64748bc20aa2ef2fe1a94d7. Full analyzer inventory has 38 unique native test source paths with error diagnostics (prior manual count 37 was off by one). Tranches A/B changed 29 paths; this tranche changes the remaining 9. All 38 paths have source edits, NOT_RUN. No tests or assertions dropped. No production, registry, acceptance, dashboard or workflow changes.

- Correct non-const widget/report result construction, static table creation, required deterministic record IDs, sqlite OpenDatabaseOptions, internal authenticated member calls, and exception type import.
- Supply explicit rejecting condition-graph profile validators in the two fixtures that do not admit condition graphs. Existing graph-specific coverage in S076 is unchanged.
- S085 malformed report fixture accidentally interleaved ordinary summary/detail and external relationship report definitions. Restore ordinary pair in the ordinary bundle; place the external detail alongside its real external summary in the cross-application bundle. Relocate the unchanged LOCAL_REPORT_UNAVAILABLE assertion to that joined fixture after the successful summary assertion, where it exercises a real declared detail relationship join rather than a missing report. LocalDataAggregationService.executeReportDetails explicitly rejects relationship joins. No expected outcome weakened.
- Tranches A/B/C require actual analyzer and targeted execution before closure. Core-specific compiler/dependency errors, shared localization, S080 resource cleanup, product runtime failures, VITO and remaining NOT_RUN are subsequent work.

