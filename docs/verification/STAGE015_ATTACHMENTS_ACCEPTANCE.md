# Stage 015 — Local files and attachments

Status: FOCUSED WINDOWS SERVICE TESTS PASSED (15/15); LOCAL LEAD REVIEW AND INTEGRATION PENDING. This is not AUTO-VERIFIED.
Roadmap reference 13, Essential, LOCAL; prerequisites S003/S004.
Exact base: 9c72b69a749fc5ed9260b18c918bb9a6a512af1b.

## Stable acceptance assertions

| ID | Required observable evidence |
| --- | --- |
| S015-AC01 | Authorized upload, metadata and exact bytes after closing and reopening real SQLite; filename, owner/workspace/application/DocType/record, MIME, length and SHA-256 match. |
| S015-AC02 | Invalid/reserved/traversal names, unsupported/mismatched MIME, executable binary content, per-file oversize and aggregate quota rejected; nothing readable is created. |
| S015-AC03 | Service policy rejects upload/read/list/export/remove/record cleanup for a denied principal; cross-scope lookups never reveal another record's attachment. |
| S015-AC04 | Inject failures after staging, publishing bytes and metadata insertion; rollback and reconciliation remove unreferenced managed bytes; restart preserves valid attachments and removes interrupted-write remnants. |
| S015-AC05 | Missing, truncated, oversized or same-length modified bytes return typed integrity errors on read/reopen; cleanup does not silently discard committed metadata. |
| S015-AC06 | Explicit attachment removal and record-level cleanup delete committed references and intended bytes without deleting another record's attachments. |
| S015-AC07 | Explicit export verifies bytes, writes only a new file inside a selected directory; rejects overwrite, unsafe directories and unauthorized requests. No automatic process, shell or network launch. |

## Scope and design

Isolated attachment repository under application support, separate SQLite metadata database and managed byte files. Existing business record SQLite, navigation and Host paths remain untouched. The caller must provide a trusted authorization policy, and later integration must derive record scope and owner from authenticated local records, not untrusted UI inputs. The current one-owner foundation does not establish multi-user role enforcement.

Supported file types: PDF, PNG, JPEG and UTF-8 plain text, recognized by an extension/MIME allowlist and bounded content checks. No executable extensions, binary executable payloads disguised as supported types, automatic launch or shell execution. These checks are not a malware scanner, complete image/PDF parser or proof that exported files are safe in external viewers.

A random internal ID, never a supplied filename, determines managed byte paths. Each upload holds an exclusive SQLite transaction while writing and flushing a staging file, renaming to final storage, and inserting metadata. Only committed metadata makes bytes accessible through the service. Reconciliation under an exclusive transaction removes only unreferenced managed files and staging remnants; it never follows symbolic links or recursively removes unknown files. A failed or ambiguous transaction is reconciled against actual committed metadata, not blindly deleted. Explicit removal commits metadata deletion before cleaning unreferenced bytes; a crash in between leaves inaccessible orphan bytes for reconciliation. Read verifies bounded length and SHA-256. Physical disk/power loss can still cause missing or corrupt bytes, which must be surfaced rather than treated as successful reads.

Record deletion policy: explicit cascade of attachments for the exact owner/record scope, invoked by later business-record deletion integration. No implicit edits to business records or foreign keys across databases; deletion coordinator must handle the cross-store boundary and retries. Backup/restore and uninstall/removal stages must include this store and coordinate a consistent snapshot/maintenance boundary. Later S042 permission coverage must exercise actual role/record policy and multiple owners, including cleanup of all authorized owners on record deletion. No production data or existing installation is used.

## Verification

All seven assertions have passing focused service-level test evidence at the original tested commit; full stage acceptance remains pending integration and review. Focused tests use synthetic data, disposable directories and real on-disk SQLite. No full platform regression or Windows Release build required for this isolated service. Record exact commands, exits, counts and any failures under docs/evidence/stage015/2026-11-29/. No manual owner acceptance claimed.

Implementation handoff, test mapping, and outstanding integration obligations: `docs/evidence/stage015/2026-11-29/owner-verification-pending.md`. Original handoff retained for history. Actual results: `docs/evidence/stage015/2026-11-29/windows-focused-results.md`. 15 passed, 0 failed, 0 skipped; static analysis clean; initial formatting failure corrected using the owner's exact two-file patch. Tests were run before the formatting-only correction.
