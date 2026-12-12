"""Run precisely the 84 failing Native cases from VITO Run 52, once each."""
import json
import os
import pathlib
import sys

import vito
import vito_guarded

CASES = [
    (0, "R52-001", "test/application_builder/stage023_dependency_package_preview_test.dart", "package review shows actionable missing dependency without network"),
    (1, "R52-002", "test/application_builder/stage023_dependency_package_preview_test.dart", "package review shows platform requirement and blocks incompatible install"),
    (2, "R52-003", "test/application_builder/extension_studio_test.dart", "Builder exports, reviews and installs a declarative package locally"),
    (3, "R52-004", "test/application_builder/extension_studio_test.dart", "Extension Studio builds and exports a bounded report"),
    (4, "R52-005", "test/application_builder/extension_studio_test.dart", "Generated typed form preserves optional boolean states and explicit null defaults"),
    (5, "R52-006", "test/application_builder/extension_studio_test.dart", "Builder requires and saves decimal precision for new fields"),
    (6, "R52-007", "test/application_builder/extension_studio_test.dart", "Builder adds and reorders optional custom fields used by generated records"),
    (7, "R52-008", "test/application_builder/extension_studio_test.dart", "Builder creates, previews, activates and runs a generated DocType"),
    (8, "R52-009", "test/application_builder/extension_studio_test.dart", "Field editor configures Host-granted field permissions"),
    (9, "R52-010", "test/application_builder/extension_studio_test.dart", "DocType Builder authors a validated migration step"),
    (10, "R52-011", "test/application_builder/extension_studio_test.dart", "DocType Builder saves declarative numbering settings"),
    (11, "R52-012", "test/application_builder/extension_studio_test.dart", "DocType Builder authors a typed child DocType"),
    (12, "R52-013", "test/application_builder/extension_studio_test.dart", "DocType Builder can author an integer expression field"),
    (13, "R52-014", "test/application_builder/extension_studio_test.dart", "Builder saves an explicitly selected extension dependency"),
    (14, "R52-015", "test/application_builder/extension_studio_test.dart", "Builder saves configured list columns and form order"),
    (15, "R52-016", "test/application_builder/extension_studio_test.dart", "The full builder setup flow fits a phone-sized viewport"),
    (0, "R52-017", "test/application_builder/extension_studio_test.dart", "Generated record list and form fit a phone-sized viewport"),
    (1, "R52-018", "test/application_builder/extension_studio_test.dart", "Standalone Extension Builder creates and runs local data with networking disabled"),
    (2, "R52-019", "test/application_builder/stage025_application_installation_ui_test.dart", "valid local package installs as a visible draft app"),
    (3, "R52-020", "test/application_builder/stage056_page_builder_test.dart", "S056-BUILDER01 composes previews saves reopens and packages supported components"),
    (4, "R52-021", "test/application_builder/stage054_conditional_visibility_builder_test.dart", "S054-BUILDER-01 Builder saves typed declarative conditions and rejects scripts"),
    (5, "R52-022", "test/application_builder/stage054_conditional_visibility_builder_test.dart", "S054-BUILDER-02 preserves untouched nested condition groups on save"),
    (6, "R52-023", "test/application_builder/stage051_form_sections_test.dart", "S051-BUILDER01 Builder reorder, save, reopen and preview keep records unchanged"),
    (7, "R52-024", "test/application_builder/stage051_form_sections_test.dart", "S051-BUILDER02 Builder creates a section from a legacy flat layout"),
    (8, "R52-025", "test/application_builder/stage045_sensitive_classification_builder_test.dart", "S045-CLASSIFICATION-01 imported sensitive DocType stays sensitive after Builder edit and reopen"),
    (9, "R52-026", "test/application_runtime/dynamic_record_revision_history_page_test.dart", "owner opens authorized record history from the real details route"),
    (10, "R52-027", "test/application_runtime/dynamic_record_grid_page_test.dart", "S050 validates text and numeric edits at the trusted write boundary"),
    (11, "R52-028", "test/application_runtime/dynamic_record_grid_page_test.dart", "S050 keyboard focus traverses cells and Escape cancels editing"),
    (12, "R52-029", "test/application_runtime/dynamic_record_grid_page_test.dart", "S050 child reorder and edits save once through parent aggregate"),
    (13, "R52-030", "test/application_runtime/dynamic_record_grid_page_test.dart", "S050 uses stable ties and stops at 1,000 with generic lookahead"),
    (14, "R52-031", "test/application_runtime/stage049_dynamic_record_list_acceptance_test.dart", "S049 member list omits denied rows and fields in rendered semantics"),
    (15, "R52-032", "test/application_runtime/stage049_dynamic_record_list_acceptance_test.dart", "S049 empty and failed queries present safe states"),
    (0, "R52-033", "test/application_runtime/stage049_dynamic_record_list_acceptance_test.dart", "S049 detail edit returns changed and reloads the retained page"),
    (1, "R52-034", "test/application_runtime/stage049_dynamic_record_list_page_test.dart", "S049 local pages are bounded, deterministic and accessible"),
    (2, "R52-035", "test/application_runtime/stage049_dynamic_record_list_page_test.dart", "S049 detail return keeps page and refresh reconciles delete"),
    (3, "R52-036", "test/application_runtime/stage053_sorting_grouping_grid_test.dart", "S053-GRID01 selectors drive local multi-sort and full group chips"),
    (4, "R52-037", "test/application_runtime/stage053_sorting_grouping_grid_test.dart", "S053-GRID02 existing S050 local cell editing survives query controls"),
    (5, "R52-038", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM01 applies one active mapping only after explicit selection"),
    (6, "R52-039", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-REG01 existing reference has one hidden placeholder while loading"),
    (7, "R52-040", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM03 unrelated unsaved edits disable a mapping action"),
    (8, "R52-041", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM04 ambiguous active mappings fail closed"),
    (9, "R52-042", "test/application_runtime/stage055_custom_actions_runtime_test.dart", "S055-RUN01 trusted list action resolves and opens an installed same-app target"),
    (10, "R52-043", "test/application_runtime/stage058_custom_interface_renderer_test.dart", "S058-RUNTIME01 contrasting native pages render configured component allowlist"),
    (11, "R52-044", "test/application_manager/stage010_relationships_test.dart", "native relationship selector displays and links local targets"),
    (12, "R52-045", "test/application_manager/stage010_relationships_test.dart", "DocType Builder authors and persists a named relationship"),
    (13, "R52-046", "test/records/stage067_bulk_record_update_test.dart", "S067-BULK-UI01 update role selects row and previews typed patch"),
    (14, "R52-047", "test/application_builder/stage083_report_detail_preview_test.dart", "S083-PAGE01 sends only declared filter values and renders projected detail rows"),
    (15, "R52-048", "test/application_builder/stage083_report_detail_preview_test.dart", "S083-PAGE02 renders projected summary groups"),
    (0, "R52-049", "test/application_builder/stage083_report_detail_preview_test.dart", "S083-PAGE03 rejects a result whose declared detail field is hidden"),
    (1, "R52-050", "test/application_builder/stage083_report_detail_preview_test.dart", "S083-PAGE04 rejects inexact decimal filters and cancel skips the report"),
    (2, "R52-051", "test/application_builder/stage083_report_detail_preview_test.dart", "S083-PAGE05 rejects malformed aggregate decimal scale safely"),
    (3, "R52-052", "test/application_builder/stage083_report_detail_preview_test.dart", "S083-PAGE06 rejects a detail row missing a declared field"),
    (4, "R52-053", "test/application_builder/stage083_report_detail_preview_test.dart", "S083-PAGE07 rejects applied filters that differ from submitted values"),
    (5, "R52-054", "test/application_builder/stage083_report_detail_preview_test.dart", "S083-PAGE08 re-resolves the field mask after filter interaction"),
    (6, "R52-055", "test/application_builder/stage044_local_report_dialog_test.dart", "owner sees the saved local report result dialog"),
    (7, "R52-056", "test/application_builder/stage044_local_report_dialog_test.dart", "granted member dialog contains no unreadable field values"),
    (8, "R52-057", "test/application_builder/stage044_local_report_dialog_test.dart", "missing records.read shows generic denial without report data"),
    (9, "R52-058", "test/application_runtime/stage086_report_chart_test.dart", "S086 chart projection renders responsively and exposes empty state text"),
    (10, "R52-059", "test/application_runtime/stage093_report_execution_status_panel_test.dart", "status displays retry timing and only redacted safe error codes"),
    (11, "R52-060", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 session change clears report and page state"),
    (12, "R52-061", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-REVOKE01 clears an open saved report after same-member records.read revocation on resume"),
    (13, "R52-062", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 removing the selected section clears nested report state"),
    (14, "R52-063", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 logout clears an open report and page"),
    (15, "R52-064", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 idle expiry clears an open report and page"),
    (0, "R52-065", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 absolute expiry clears an open report and page"),
    (1, "R52-066", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 workspace transition clears prior state"),
    (2, "R52-067", "test/security/stage044_navigation_report_role_matrix_test.dart", "S044-MAT01 owner reaches Extension Studio and runs the saved report"),
    (3, "R52-068", "test/security/stage044_navigation_report_role_matrix_test.dart", "S044-MAT01 explicitly granted member reaches Studio and saved report"),
    (4, "R52-069", "test/security/stage045_local_report_result_sensitivity_test.dart", "S045-A02/A04 local report results disclose only authorized projections"),
    (5, "R52-070", "test/tasks/stage080_local_task_repository_test.dart", "record and workflow targets round-trip as immutable references"),
    (6, "R52-071", "test/tasks/stage080_local_task_repository_test.dart", "create, reassign and complete persist ordered lifecycle history"),
    (7, "R52-072", "test/tasks/stage080_local_task_repository_test.dart", "repeated create is idempotent and changed payload is rejected"),
    (8, "R52-073", "test/tasks/stage080_local_task_repository_test.dart", "create replay keeps its original assignee after reassignment"),
    (9, "R52-074", "test/tasks/stage080_local_task_repository_test.dart", "assigned user sees only their tasks and needs update permission to complete"),
    (10, "R52-075", "test/tasks/stage080_local_task_repository_test.dart", "task owner can read a task assigned to another active local user"),
    (11, "R52-076", "test/tasks/stage080_local_task_repository_test.dart", "an unrelated authorized local user cannot read another task"),
    (12, "R52-077", "test/tasks/stage080_local_task_repository_test.dart", "revoked target access redacts links and blocks task mutations"),
    (13, "R52-078", "test/tasks/stage080_local_task_repository_test.dart", "inaccessible target cannot be used to create a task"),
    (14, "R52-079", "test/tasks/stage080_local_task_repository_test.dart", "stale task revision cannot overwrite a newer assignment"),
    (15, "R52-080", "test/tasks/stage080_local_task_repository_test.dart", "history write failure rolls back the task mutation"),
    (0, "R52-081", "test/tasks/stage080_local_task_repository_test.dart", "tasks and lifecycle history survive reopening the local database"),
    (1, "R52-082", "test/platform/stage089_report_csv_export_service_test.dart", "S089 local report CSV publication workflow S089-WORKFLOW-ATOMIC writes then publishes only the finished file"),
    (2, "R52-083", "test/platform/stage089_report_csv_export_service_test.dart", "S089 local report CSV publication workflow S089-WORKFLOW-WRITE failure removes the partial temporary file"),
    (3, "R52-084", "test/platform/unified_workspace_shell_test.dart", "hover reveals overlay without resizing content and hides on exit"),
]


def main():
    flutter = sys.argv[1]
    root = pathlib.Path(sys.argv[2]).resolve()
    root.mkdir(parents=True, exist_ok=True)
    commit = vito.git("rev-parse", "HEAD")
    if commit != os.environ["GITHUB_SHA"] or os.environ["GITHUB_REF_NAME"] != "main":
        raise ValueError("Unexpected revision or branch")
    if not {path for _, _, path, _ in CASES} <= set(vito.inventory()):
        raise ValueError("Untracked case path")
    if len({(path, name) for _, _, path, name in CASES}) != len(CASES):
        raise ValueError("Duplicate case")
    shard = int(sys.argv[3])
    if shard not in range(16):
        raise ValueError("Invalid shard")
    report = root / "case-results.json"
    if len(CASES) != 84 or len({path for _, _, path, _ in CASES}) != 27:
        raise ValueError("Run 52 inventory mismatch")
    rows = [dict(id=i, path=p, name=n, status="NOT_RUN", exitCode=None, seconds=None)
            for assigned, i, p, n in CASES if assigned == shard]
    if not rows:
        raise ValueError("Empty shard")
    result = dict(commit=commit, run_id=os.environ["GITHUB_RUN_ID"],
                  attempt=os.environ["GITHUB_RUN_ATTEMPT"], shard=shard, cases=rows)
    vito_guarded.save(report, result)
    os.chdir(vito.NATIVE)
    for row in rows:
        log = root / (row["id"] + ".log")
        command = [flutter, "test", "--no-pub", "--reporter=json", "--concurrency=1",
                   row["path"]]
        if row["name"] is not None:
            command.extend(["--plain-name", row["name"]])
        row.update(status="RUNNING", log=log.name, command=command)
        vito_guarded.save(report, result)
        print("[CASE START] " + (row["name"] or row["path"]), flush=True)
        try:
            code, elapsed = vito_guarded.run(command, log, 480)
        except Exception as exc:
            row.update(status="RUNNER_ERROR", error=str(exc))
            vito_guarded.save(report, result)
            # If process ownership or termination is uncertain, do not start another test.
            raise
        row.update(exitCode=code, seconds=elapsed,
                   status="TIMEOUT" if code == 124 else "FAIL")
        if code == 0:
            try:
                cases, _ = vito.parse_log(log, [row["path"]])
                if cases != {(row["path"], row["name"]): "PASS"}:
                    raise ValueError("Expected exactly one named passing case")
                row["verifiedCases"] = len(cases)
                row["status"] = "PASS"
            except (ValueError, KeyError, TypeError, OSError) as exc:
                row["status"] = "INVALID_EVIDENCE"
                row["error"] = str(exc)
        vito_guarded.save(report, result)
        vito_guarded.relay(log)
        print("[CASE " + row["status"] + "] " + row["id"], flush=True)
    result["passed"] = sum(row["status"] == "PASS" for row in rows)
    vito_guarded.save(report, result)
    print(json.dumps(result, indent=2), flush=True)
    return 0 if result["passed"] == len(rows) else 1


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="backslashreplace")
    sys.exit(main())
