# S069 — Data export acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 069](../VENTIO_ROADMAP.md#stage-069--data-export)

## Criteria and implementation trace

| Roadmap requirement / criterion | Candidate source | Evidence state |
|---|---|---|
| Export selected readable fields through authorized local record queries | `packages/ventio_native_client/lib/src/platform/applications/local_csv_export_service.dart` and `LocalApplicationCsvExportSource` | Integrated; selectors not run |
| Preserve current search/filter/sort and use bounded paged streaming | Export service plus `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_grid_page.dart` | Integrated; selector not run |
| Quote UTF-8 CSV correctly and mitigate spreadsheet formulas | Export service `_csvCell` and formula-prefix protection | Integrated; selectors not run |
| Bound output, preserve existing destinations, refuse symlinks and clean failed/cancelled partial output | Export service and destination checks | Integrated; selectors not run |
| Expose local CSV export from the record grid | Grid toolbar action prompts for an absolute `.csv` path, defaulting to the application documents folder | Integrated; UI-specific selector not authored |

## Authored selectors

- `ventio_native_client :: packages/ventio_native_client/test/platform/local_csv_export_service_test.dart :: S069 local CSV export S069-CSV-ROUNDTRIP quotes Unicode, quotes, and embedded newlines`
- `ventio_native_client :: packages/ventio_native_client/test/platform/local_csv_export_service_test.dart :: S069 local CSV export S069-CSV-FORMULA neutralizes leading spreadsheet operators`
- `ventio_native_client :: packages/ventio_native_client/test/platform/local_csv_export_service_test.dart :: S069 local CSV export S069-CSV-PAGING preserves filter and multi-column sort across pages`
- `ventio_native_client :: packages/ventio_native_client/test/platform/local_csv_export_service_test.dart :: S069 local CSV export S069-CSV-DENIAL rejects unreadable selection, filter, and sort fields`
- `ventio_native_client :: packages/ventio_native_client/test/platform/local_csv_export_service_test.dart :: S069 local CSV export S069-CSV-CANCEL removes the partial artifact and publishes no result`
- `ventio_native_client :: packages/ventio_native_client/test/platform/local_csv_export_service_test.dart :: S069 local CSV export S069-CSV-BOUNDS rejects oversized output without leaving a file`
- `ventio_native_client :: packages/ventio_native_client/test/platform/local_csv_export_service_test.dart :: S069 local CSV export S069-CSV-DISKFAIL refuses an existing destination and preserves it`
- `ventio_native_client :: packages/ventio_native_client/test/platform/local_csv_export_service_test.dart :: S069 local CSV export S069-CSV-WRITEFAIL cleans the partial file after an OS write failure`

All eight service selectors are NOT_RUN under D-W02-003. This trace does not claim product verification or central acceptance.
