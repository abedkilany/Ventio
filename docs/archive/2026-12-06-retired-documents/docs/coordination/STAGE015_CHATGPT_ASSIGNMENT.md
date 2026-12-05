# Stage 015 — ChatGPT Worker Assignment

You are the independent ChatGPT Worker for Ventio Stage 015. Implement only this stage while the Local Lead continues S008 and reviews Cloud S018.

## Repository and base
- Repository: `abedkilany/Ventio`
- Exact base SHA: `9c72b69a749fc5ed9260b18c918bb9a6a512af1b`
- Source branch: `codex/stage000-control-center`
- Dedicated branch: `codex/chatgpt-s015-local-attachments`, created from that exact SHA.
- Prerequisites S003 and S004 are AUTO-VERIFIED at the base. Do not use main, uncommitted changes, force-push, bypass branch protection, modify production data, or implement any other stage.

## Official specification
`VENTIO_ROADMAP.md`, Stage 015 — Files and attachments; reference 13, Essential, LOCAL.

Implementation requirements: Implement local attachment storage and metadata, ownership, size/type limits, content hashing, safe filenames, and controlled open/export; prevent path traversal and executable auto-launch; keep later backup/removal integration possible.

Acceptance: Permitted files can be attached/read/removed; record-deletion policy and storage consistency are defined; failed writes do not leave accessible orphan files; missing/corrupt attachments are detected. Minimum tests cover upload/read/hash, invalid names/path traversal, quota, corrupt/missing data, interrupted write, permission checks after the later permission stage, and cleanup.

## Architecture and existing implementation
The base has no attachment-storage implementation in native client or Core. Existing dependencies include `crypto`, `path`, `path_provider`, `sqflite_common`, and `sqflite_common_ffi`. Preserve the native Windows Flutter standalone product, SQLite local-data authority, English product content, and offline behavior. Do not access Host/PostgreSQL/network services. Keep existing business-record tables/schema and `LocalExtensionStore` unchanged. Add a bounded attachment service under a new module using injected storage root and database factory for tests; production files/metadata live under application support. Store attachment metadata and bytes only, not duplicate record payloads. Never derive disk paths from user filenames. Apply explicit authorization at upload/read/export/remove service boundaries; do not claim multi-user roles before their roadmap stages. Define the record-deletion policy and a record cleanup API without editing the current record store.

Use bounded allowlisted file types and documented per-file/total quotas. Reject traversal, separators, invalid/reserved names, disallowed/mismatched types, executable types, oversize input and quota overflow. Stage writes so metadata never exposes incomplete bytes; make cleanup/reconciliation recover safely from injected failures and interrupted operations. Verify SHA-256 and size on read; report missing/corrupt data with typed errors. Export only to an explicitly supplied/selected safe destination; never execute a process, shell or attachment automatically.

## File ownership
Allowed new implementation: `packages/ventio_native_client/lib/src/platform/attachments/**`
Allowed new tests: `packages/ventio_native_client/test/platform/attachments/**`
Allowed documentation/evidence: `docs/verification/STAGE015_ATTACHMENTS_ACCEPTANCE.md`, `docs/evidence/stage015/<date>/**`

Do not edit `Progress.html`, `tools/progress/progress-data.json`, dashboard template/generator, AGENTS.md, roadmap/architecture, Core metadata, `LocalExtensionStore`, dynamic record pages, DocType Builder, localization, Studio navigation, or any S008/S018 files/docs/evidence. Do not add dependencies without first documenting why an installed dependency cannot satisfy the requirement. Do not expand scope without reporting the exact file and reason.

## Acceptance assertions — define before implementation
- `S015-AC01`: Authorized upload persists attachment bytes and metadata; on-disk reopen returns exact bytes, size, safe display name, owner/record identity, content type and SHA-256.
- `S015-AC02`: Invalid/traversal/reserved filenames, unsupported/mismatched types, executable content, per-file size overflow and total quota overflow are rejected before the attachment becomes readable.
- `S015-AC03`: A deny policy blocks upload/read/export/remove at the service boundary; prove it against real disposable persistence.
- `S015-AC04`: Interrupted file/database writes and injected failures leave no accessible orphan; safe recovery/retry does not remove valid attachments.
- `S015-AC05`: Missing or tampered bytes yield explicit integrity errors; metadata and bytes remain consistent after reopen/reconciliation.
- `S015-AC06`: Explicit removal deletes the intended item/bytes; documented record-deletion behavior has a tested cleanup API.
- `S015-AC07`: Export is explicit and bounded to a caller-selected safe destination; no executable, OS process or shell is launched.

Use temporary directories and real on-disk SQLite with `sqflite_common_ffi`. Cover valid, invalid, boundary, quota, authorization, persistence/reopen, corruption/missing files, write interruption/recovery, removal, and export. Record the later permission-regression obligation after roles/permissions are implemented. Never weaken assertions to get green results.

## Verification responsibility
The owner will execute tests and Windows verification in an isolated Git worktree and return actual outputs. Do not claim commands passed unless actual results are present. Provide exact PowerShell commands from `packages/ventio_native_client`, with reproducible evidence paths. Recommended targeted commands after adding the files:

```powershell
dart format --output=none --set-exit-if-changed lib/src/platform/attachments test/platform/attachments
flutter test --no-pub test/platform/attachments --reporter expanded --timeout 180s
flutter analyze --no-pub
```

If Windows-specific executable behavior is required, give a narrowly scoped Debug-only command. Do not require routine full platform regression or Windows Release builds. Skips are not passes.

## Commit and handoff
Review the full diff for scope, authorization, path safety, quotas, atomic/recoverable writes, cleanup, offline behavior, LF, and `git diff --check`. Commit and push normally on `codex/chatgpt-s015-local-attachments`, preserving branch protections/history. Return exact base/final SHAs, changed files, all AC results/evidence, commands actually run and owner-run commands pending, failures/fixes, remote status, and later integration obligations. Do not edit the central dashboard and do not mark S015 AUTO-VERIFIED; the Local Lead integrates only after review and actual owner-run results.
