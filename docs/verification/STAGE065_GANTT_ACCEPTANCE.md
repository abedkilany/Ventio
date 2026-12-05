# Stage 065 — Gantt view source trace

**Wave:** VADS-WAVE-02  
**Roadmap stage:** S065, optional Local capability  
**Implementation branch:** `worker/vads-wave-02-s065`  
**Implementation source commit:** `236d5e620a95310cd079b505118b47839d524cc6` / tree `192f136641073c0d547c1447d75320204f3a4d96`  
**Implementation start observed:** `2026-12-05T13:11:40Z`  
**Implementation source commit observed:** `2026-12-05T13:26:35Z`  
**Source-and-trace delivery prepared:** `2026-12-05T13:28:06Z`  
**Requested model:** Luna / High  
**Effective model identity:** unavailable in this runtime; unverified  
**Trace status:** implementation and test source authored; current cases `NOT_RUN`. This source trace is not test evidence or central acceptance.

## Scope and prerequisites

The roadmap requires metadata-bound task timelines using start/end dates, progress, and optional dependency references; date validation and dependency-cycle detection; bounded rendering; and no automatic rescheduling unless declared. Acceptance requires correct representation of permitted tasks, rejection of invalid ranges/cycles, preservation of data rules on edits, and no disclosure of hidden dependency details. Minimum automated coverage names timeline fixtures, overlapping tasks, invalid ranges, cycles, permission denial, resize, and authorized edit persistence.

S042, S043, S049, and S064 are the listed prerequisites. This implementation uses the stable S064 civil-date helpers and authorized local application projections. The calendar conversion contract is reused directly: date-only values remain civil dates without timezone shifting; date-time values are converted from instants to device-local dates.

## Criteria trace

| Roadmap requirement / criterion | Source mapping | Source review trace |
|---|---|---|
| Metadata-bound start/end date and date-time fields | [`dynamic_record_gantt_page.dart`](../../packages/ventio_native_client/lib/src/application_runtime/dynamic_record_gantt_page.dart), `_load`, `_date`, `_start`, `_end`, `calendarCivilDate` | Start/end selectors are populated only from metadata date/date-time fields included in the current S043 readable field set. Invalid/unparseable values do not create bars. Date-time instants use the device-local civil date through the S064 contract. |
| Timeline view and month navigation | Same file, `_month`, `_moveMonth`, `_axis`, `_taskRow`, `_ganttRangeOverlapsMonth` | The page shows a bounded civil-month viewport with previous/next month controls, inclusive start/end bars, and clipping at month boundaries. Empty months show a generic no-authorized-tasks state. |
| Progress display | Same file, `_progressFields`, `_progress`, `ganttProgressFraction` | A user-selectable readable integer/decimal field is interpreted as a 0–100 percentage. Non-numeric, non-finite, or out-of-range values produce an empty progress track rather than a fabricated percentage. |
| Optional dependency references and cycle handling | Same file, `_dependencyFields`, `_dependencies`, `_cycleIds`, `ganttCycleRecordIds` | Only readable same-DocType/same-module reference fields are offered. A dependency label is rendered only when its target is in the authorized loaded record projection, and its title is derived from readable fields. Missing or inaccessible targets remain opaque. Cycles among loaded authorized records are identified, shown with a generic notice, and their bars are suppressed. |
| Invalid ranges and data preservation | Same file, `ganttValidDateRange`, `_taskRow`, `_scheduleFields`, `_edit` | Start-after-end ranges show an invalid-range label and no bar. The validated form can edit only currently writable non-schedule fields; all metadata date and same-DocType dependency fields stay out of the generic edit mask, so Gantt edits cannot create an invalid date interval or dependency cycle. No automatic rescheduling is performed. |
| Authorization and hidden-detail protection | Same file, `_load`, `_recordTitle`, `_dependencyTitle`; entry point in [`extension_details_page.dart`](../../packages/ventio_native_client/lib/src/application_builder/extension_details_page.dart), `_openRecordView`, `_openGantt` | Entry requires the installed active DocType and record-read permission. The page rechecks `platform.records.read`, asks S043 for the readable field set, and loads through `LocalApplicationService.listRecords`. Record titles and dependency titles use only that projection. Returning to foreground reloads and reauthorizes. Update affordances require `platform.records.update`; editing re-fetches through `getRecord` and uses `DynamicRecordFormPage`. |
| Bounded rendering | Same file, `ganttRecordLimit`, `_load`, `ganttHasOverflow`, `ganttOverflowNotice` | Reads are capped at 1,000 authorized records. If the first page is full, the page performs an authorized offset-1,000, limit-1 probe and announces overflow only when another projected record exists. Cycle detection is limited to the loaded projection; the notice does not disclose details of omitted records. |
| Installed entry wiring | [`extension_details_page.dart`](../../packages/ventio_native_client/lib/src/application_builder/extension_details_page.dart), `_openGantt`, `open-gantt-view` | The Open Gantt action appears only for active installed DocTypes with at least one declared date/date-time field. The shared route guard checks installed metadata and read permission before constructing the Gantt page. |

The view does not add persistence or database/schema changes. The roadmap does not require saved Gantt settings. Editing date/dependency fields through Gantt is intentionally withheld because the standard form does not provide a Gantt-level cross-record transaction validator; other edits still use standard validation, current write masks, and authorization.

## Current authored test identities

Canonical identity is repository-relative source path plus `::` plus the full test name. Source: [`stage065_gantt_view_test.dart`](../../packages/ventio_native_client/test/application_runtime/stage065_gantt_view_test.dart), source SHA `236d5e620a95310cd079b505118b47839d524cc6`, [source reference](https://github.com/abedkilany/Ventio/blob/236d5e620a95310cd079b505118b47839d524cc6/packages/ventio_native_client/test/application_runtime/stage065_gantt_view_test.dart).

| Case | Full test name | Current source outcome |
|---|---|---|
| S065-GANTT01 | `S065 Gantt view date-only and instant values use the S064 civil-date contract` | NOT_RUN |
| S065-GANTT02 | `S065 Gantt view overlapping task ranges clip to the visible civil month` | NOT_RUN |
| S065-GANTT03 | `S065 Gantt view invalid date ranges are identified and rejected for bars` | NOT_RUN |
| S065-GANTT04 | `S065 Gantt view dependency cycle detection includes only visible authorized tasks` | NOT_RUN |
| S065-GANTT05 | `S065 Gantt view progress is limited to finite percentages from zero through one hundred` | NOT_RUN |
| S065-GANTT06 | `S065 Gantt view bounded rendering reports only authorized records beyond its page` | NOT_RUN |
| S065-GANTT07 | `S065 Gantt view timeline fixtures render overlapping authorized task bars and dependencies` | NOT_RUN |
| S065-GANTT08 | `S065 Gantt view role denial hides task names and dependency details` | NOT_RUN |
| S065-GANTT09 | `S065 Gantt view layout remains bounded at narrow and wide window sizes` | NOT_RUN |
| S065-GANTT10 | `S065 Gantt view authorized edit persists through the validated record form` | NOT_RUN |

No S065 product test, analyzer, formatter, build, CI, or verification command was run for this source delivery. No earlier S065 execution evidence was reviewed or claimed.

## Pending verification and acceptance boundary

- All ten current S065 test identities remain `NOT_RUN` on source commit `236d5e620a95310cd079b505118b47839d524cc6`.
- Windows-native resize behavior remains pending Lead/Owner verification. The authored resize case covers narrow and wide Flutter widget constraints only; it is not Windows execution evidence.
- The comprehensive VADS-WAVE-02 standalone gate remains on HOLD pending separate Owner authorization under D-W02-003. No central stage acceptance or release authorization is claimed.
- Dependency-cycle detection is scoped to the first 1,000 authorized records. If the authorized dataset exceeds that bound, the page reports overflow and the cycle graph does not include omitted records; hidden or unloaded reference targets are never named or described.
