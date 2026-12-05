# S068 — Data import acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 068](../VENTIO_ROADMAP.md#stage-068--data-import)

## Criteria and implementation trace

| Roadmap requirement / criterion | Candidate source | Evidence state |
|---|---|---|
| Explicit CSV mapping, UTF-8/BOM/delimiter handling, typed values, preview and row errors | `packages/ventio_core/lib/src/data_transfer.dart`; `packages/ventio_native_client/lib/src/records/local_csv_import_dialog.dart` | Integrated; tests not run |
| Explicit create/update match mode and deterministic duplicate handling | Core parser/preview and `LocalCsvImportService` | Integrated; tests not run |
| Apply only when the fresh transactional preview matches; atomic rollback | `packages/ventio_native_client/lib/src/records/local_record_repository.dart`; `local_extension_store.dart`; `local_store_contracts.dart` | Integrated; tests not run |
| Reauthorize rows/fields and preserve audit/revision records | Transaction-scoped repository and audit adapter | Integrated after review corrections; tests not run |
| Reconciled attempted/succeeded/failed report, no silent coercion | `CsvImportApplyReport` and dialog | Integrated; tests not run |

## New selectors

- `ventio_core :: packages/ventio_core/test/stage068_local_csv_import_test.dart :: Strict UTF-8 bytes support BOM and selected delimiters` (`S068-CORE-01`)
- `ventio_core :: packages/ventio_core/test/stage068_local_csv_import_test.dart :: Preview maps typed rows to deterministic create and update operations` (`S068-CORE-02`)
- `ventio_core :: packages/ventio_core/test/stage068_local_csv_import_test.dart :: Duplicate IDs and invalid match outcomes reject every affected row` (`S068-CORE-03`)
- `ventio_core :: packages/ventio_core/test/stage068_local_csv_import_test.dart :: Create-only matching rejects existing IDs and unauthorized mappings` (`S068-CORE-04`)
- `ventio_native_client :: packages/ventio_native_client/test/records/stage068_local_csv_import_test.dart :: S068-NATIVE-01 local import atomically creates and updates exact IDs`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage068_local_csv_import_test.dart :: S068-NATIVE-02 a changed revision invalidates preview before writes`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage068_local_csv_import_test.dart :: S068-NATIVE-03 a later unique conflict rolls back all imported rows`

## Status and outstanding obligations

The S068 source is integrated after coordinator review of BOM handling, the baseline repository constructor mismatch, and audit/revision preservation. No S068 selector has run. Later lifecycle regression for this import remains dependent on S070 and is deferred; no broader or Windows verification is included here.
