# Stage 064 — Calendar view acceptance trace

**Wave:** VADS-WAVE-02  
**Roadmap stage:** S064, optional Local capability  
**Current reviewed source base:** `e0e3d185c41a506d2511774f9d55dfd8e24ab5d4` / tree `174398b1053fa2a28b755a07a43d60201905df27`  
**Overflow bound correction:** `3d2ed2237a2e40852df35e7addb29468e421f865` / tree `481766803e05f2862085902ea4ad0320eeb8fa3b`  
**Trace status:** implementation delivery recognized by Lead under D-W02-004. This trace does not grant central stage acceptance. Current source cases are `NOT_RUN`; previously observed results remain attached only to their exact historical revisions below.

## Scope and prerequisites

The roadmap requires a metadata-bound native calendar for date and date-time fields, day/week/month navigation, explicit local timezone semantics, permitted event details, and optional edits through the validated form. Acceptance requires correct event dates and boundaries, omission of inaccessible records, and standard validation and permission checks on edits. Minimum tests include date-only/timezone boundaries, multi-day/empty cases, role denial, create/update, and restart settings.

S042, S043, S049, and S052 are listed as baseline-accepted prerequisites in the Wave02 assignment record. The reviewed S064 implementation is integrated on the current candidate at `e0e3d185c41a506d2511774f9d55dfd8e24ab5d4`. The current calendar implementation and test source are linked to commit `3d2ed2237a2e40852df35e7addb29468e421f865`; the latter adds the explicit 1,000-record overflow probe and test.

## Criteria trace

| Roadmap requirement / criterion | Source mapping | Review trace |
|---|---|---|
| Date/date-time native calendar with explicit timezone semantics | [`dynamic_record_calendar_page.dart`](../../packages/ventio_native_client/lib/src/application_runtime/dynamic_record_calendar_page.dart), `calendarCivilDate`, `calendarCivilDay`, `_label` | Date values are parsed as timezone-free civil components. Date-time values are parsed as instants and converted to device-local time. Calendar day arithmetic uses civil components rather than elapsed 24-hour durations, so DST changes do not shift day boundaries. |
| Day, week, and month navigation | Same file, `_periodStart`, `_periodLength`, `_dayAt`, `_move`, `_selectDay`, and mode selector | Day/week/month states are typed as `LocalCalendarViewMode`; month selection moves to a saved day view. |
| Events on correct dates, boundaries, and multi-day intervals | Same file, `_start`, `_end`, `_eventsOn`, `calendarEventCoversDay` | Start and optional end fields are selected only from currently readable date/date-time fields. End dates are inclusive. A missing end field means a single-day event. |
| Only authorized event details are shown; inaccessible records are absent | Same file, `_load`, `_recordTitle`, `_permittedDetails`; existing `LocalApplicationService.listReadableLocalFields` and `listRecords` | Current `platform.records.read` is required. Record lists and displayed field values come from authorized projections. Denied/unavailable state clears the projection and shows a generic unavailable message. The create action is withheld until the authorized projection loads. |
| Standard create/update validation and permission checks | Same file, `_create`, `_edit`; `DynamicRecordFormPage` | Create opens the shared validated form. Edit re-fetches the record through the authorized `getRecord` call before passing it to that form; the form retains its own current authorization and write validation. |
| Reauthorization when returning to foreground/routes | Same file, `didChangeAppLifecycleState`, `_load`, `_create`, `_edit` | Resume reloads preferences and records; returning from create/edit reloads the authorized projection. |
| Restart-persistent preferences | `LocalCalendarPreferencesService`, `LocalCalendarPreferencesRepository`, and `LocalExtensionStore` calendar table registration in the candidate | Settings are per authenticated user/module/DocType, with typed Day/Week/Month mode, readable date-field names, optional readable end field, and strict civil `YYYY-MM-DD` anchor. Repository reads and saves recheck `platform.records.read`, active schema, and current S043 field readability transactionally; malformed or no-longer-readable fields fail closed. |
| Bounded result visibility | Same file, `_load`, `calendarRecordPageLimit`, `calendarHasOverflow`, and `calendarOverflowNotice` | The first authorized query remains capped at 1,000 records. If it fills that page, a second authorized query probes offset 1,000 with limit 1. A visible notice states that some events are not shown only when the probe finds another authorized record. The probe returns no event details and does not raise the cap. |

## Current test source identities

The test source is [`stage064_calendar_view_test.dart`](../../packages/ventio_native_client/test/application_runtime/stage064_calendar_view_test.dart), source SHA `3d2ed2237a2e40852df35e7addb29468e421f865`, [source reference](https://github.com/abedkilany/Ventio/blob/3d2ed2237a2e40852df35e7addb29468e421f865/packages/ventio_native_client/test/application_runtime/stage064_calendar_view_test.dart). Canonical identities are repository-relative source path plus the full case name; the package is part of the path.

| Case ID | Full case name | Current source outcome |
|---|---|---|
| S064-CALENDAR01 | `S064 calendar view date-only timezone boundaries preserve civil dates` | NOT_RUN |
| S064-CALENDAR02 | `S064 calendar view date-time instants are shown on the device-local date` | NOT_RUN |
| S064-CALENDAR03 | `S064 calendar view local civil-day boundaries remain adjacent across DST` | NOT_RUN |
| S064-CALENDAR04 | `S064 calendar view multi-day events appear on each inclusive calendar day` | NOT_RUN |
| S064-CALENDAR05 | `S064 calendar view empty calendar dates do not match an event interval` | NOT_RUN |
| S064-CALENDAR06 | `S064 calendar view calendar date parsing rejects unsupported field types` | NOT_RUN |
| S064-CALENDAR07 | `S064 calendar view role denial hides calendar records and event details` | NOT_RUN |
| S064-CALENDAR08 | `S064 calendar view create and update event use the validated record form` | NOT_RUN |
| S064-CALENDAR09 | `S064 calendar view calendar view settings survive authenticated store reopen` | NOT_RUN |
| S064-CALENDAR10 | `S064 calendar view calendar view settings are isolated by local user` | NOT_RUN |
| S064-CALENDAR11 | `S064 calendar view malformed or revoked calendar preference fields fail closed` | NOT_RUN |
| S064-CALENDAR12 | `S064 calendar view calendar overflow notice follows the bounded query probe` | NOT_RUN |

The twelve current source identities remain unexecuted on source SHA `3d2ed2237a2e40852df35e7addb29468e421f865`. The new overflow test checks that the notice predicate requires both a full first page and a nonempty authorized overflow probe, and that an exactly-full page or a shorter page alone does not show the notice.

## Preserved historical scoped evidence

The following outcomes were recorded before D-W02-003 prohibited further product verification during development. They refer only to the exact revisions/run identities listed; they are not rerun evidence for the overflow correction or central acceptance.

| Run / attempt | Tested revision | Recorded outcome |
|---|---|---|
| `W02-LINUX-S064-ATTEMPT25-20261205T135624+0200` / 25 | `136eea3b8ce459d52dac8960ca18841454933640` | All eleven then-authored cases were `NOT_RUN_COMPILE_ERROR`; fixture code called nonexistent `DocTypeDefinition.toJson()`. |
| `W02-LINUX-S064-ATTEMPT26-20261205T135652+0200` / 26 | `ef5f7c0edcc2338d318bc1ca0ba5c698b579ab88` | CALENDAR01–06 and CALENDAR09–11 recorded PASS. CALENDAR07 and CALENDAR08 each timed out at 60 seconds while widget fixtures awaited I/O under fake async. |
| `W02-LINUX-S064-ROLE-ATTEMPT27-20261205T140101+0200` / 27 | `c64a77aed4853097f792a7e65d58d7be6b61c863` | CALENDAR07 `TIMEOUT_60S`. |
| `W02-LINUX-S064-ROLE-ATTEMPT28-20261205T140317+0200` / 28 | `72fc34fd1f9967d512d6bcf9a0d70d97470cae53` | CALENDAR07 `TIMEOUT_60S`. |
| `W02-LINUX-S064-ROLE-ATTEMPT29-20261205T140450+0200` / 29 | `3de84beab9fd41cc6e8f981a2cc82a3aebdf5435` | CALENDAR07 `FAIL_UNAUTHORIZED_CREATE_ACTION_VISIBLE`; the source was corrected to withhold the action before authorized load. |
| `W02-LINUX-S064-ROLE-ATTEMPT30-20261205T140518+0200` / 30 | `94e4df22da63f40990c5b01d743e4c0b0a71fc06` | CALENDAR07 PASS. |
| `W02-LINUX-S064-FORM-ATTEMPT31-20261205T140533+0200` / 31 | `94e4df22da63f40990c5b01d743e4c0b0a71fc06` | CALENDAR08 `FAIL_OFFSCREEN_TAP`. |
| `W02-LINUX-S064-FORM-ATTEMPT32-20261205T140633+0200` / 32 | `1610b9591dcad02765619b7222170724f7835a46` | CALENDAR08 `FAIL_WIDGET_ROUTE_NOT_CLOSED`. |
| `W02-LINUX-S064-FORM-ATTEMPT33-20261205T140736+0200` / 33 | `fb084c4eac67a476fe982e7ad8e79e0c77dac336` | CALENDAR08 `FAIL_EDIT_FORM_FIELD_LOOKUP`. |
| `W02-LINUX-S064-FORM-ATTEMPT34-20261205T140839+0200` / 34 | `3e5d608b6571ef96cc439114a4a46f83f951a4db` | CALENDAR08 `FAIL_EDIT_FORM_FIELD_LOOKUP`. |
| `W02-LINUX-S064-FORM-ATTEMPT35-20261205T140946+0200` / 35 | `d6ee5e23cd228963ebbc17fca27678828d53d07a` | CALENDAR08 `FAIL_NO_EDIT_FORM_FIELDS`; source review then added a fresh authorized `getRecord` before form navigation. |
| `W02-LINUX-S064-FORM-ATTEMPT36-20261205T141205+0200` / 36 | `c13fdd5f98a1f1e3ff5c0f53fa48542a1a93da13` | CALENDAR08 PASS; recorded duration 18 seconds, exit 0, log `/tmp/vads-wave-02-S064-create-update-run35.log`. |

The above history matches the Wave02 report's case-result ledger and Worker Report checkpoint. Do not overwrite those attempts with current source statuses or treat older PASS records as verification of the newly authored overflow case.

## Pending checks and acceptance boundary

- No current tests, analyzers, formatters, builds, CI, or product verification were run for this trace task. The twelve current source identities are `NOT_RUN` on the current source revision.
- Windows-native resize behavior has no current S064-specific execution evidence and remains pending Lead/Owner Windows verification.
- Lifecycle regression after S070 and the comprehensive standalone wave gate remain pending. Wave-wide verification/full regression remains on HOLD until separate Owner authorization under D-W02-003.
- No central stage acceptance or Release authorization is claimed here. Lead review and the required Windows/wave-gate evidence remain outstanding.
