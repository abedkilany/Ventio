# Stage 018 Cloud Worker Assignment

You are the independent Cloud Worker for Ventio Stage 018.

## Mission and base

Implement Stage 018 — System settings while the Local Lead continues Stage 008. Do not wait for Stage 008.

Repository: `abedkilany/Ventio`

Exact base commit: `9c72b69a749fc5ed9260b18c918bb9a6a512af1b`

Base branch: `codex/stage000-control-center`

Create and use only `codex/cloud-s018-system-settings`, based exactly on that SHA. Do not use main or an uncommitted working tree. S002 and S003 are AUTO-VERIFIED at this base. Do not modify main, force-push, bypass branch protection, existing installations, or production data. Push only through the permitted workflow; report the exact result if policy requires a PR or prevents push.

## Official stage contract

Roadmap: `VENTIO_ROADMAP.md`, Stage 018, reference 85, Essential, LOCAL. Implement only S018.

Requirements: validated durable local settings with defaults, explicit scope, change-history hooks and safe reset; keep secrets separate from ordinary preferences; settings UI independent of Host. Acceptance: survives restart, rejects invalid changes, reset is explicit, credentials are not exposed, and administrative settings enforce authorization at the service boundary. Minimum tests: set/read/reset/restart; invalid value, missing version and corrupt storage; secret redaction; later-role denial.

Before implementation, inspect standalone launch/navigation, storage conventions, installed plugins and S018 dependencies at the base. Keep business data authoritative in the existing SQLite store; do not modify the LocalExtensionStore schema or behavior. Store S018 preferences in a separate, versioned local settings store under application support (prefer SQLite with transactional updates). Use existing `flutter_secure_storage` for secrets if required, behind a small injectable interface for headless Linux tests. Never place secrets in ordinary settings storage, change-history events, exceptions, logs or diagnostics. History hooks run only after durable commit and contain keys/scope, never raw values. Corrupt or unsupported storage must fail safely; no implicit reset or data loss. Reset must clearly state its effect and must not silently delete credentials. Enforce authorization at service boundaries. Since future roles are implemented later, retain an authorization seam and test a denied principal against real disposable persistence, proving no read/write effect.

## Ownership and allowed files

You own new files under:
- `packages/ventio_native_client/lib/src/platform/system_settings/`
- `packages/ventio_native_client/test/platform/system_settings/`
- `docs/evidence/stage018/<date>/`
- `docs/verification/STAGE018_SYSTEM_SETTINGS_ACCEPTANCE.md`

Minimum standalone UI/navigation/localization integration edits are allowed only in:
- `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`
- `packages/ventio_native_client/lib/src/application_builder/extension_studio_page.dart`
- `packages/ventio_native_client/lib/src/platform/localization/app_localization.dart`

If needed, put S018 English fallback keys in a new module-local message file and register that map through `app_localization.dart`.

Do not edit `Progress.html`, `tools/progress/progress-data.json`, or dashboard generation code; the Local Lead is the sole dashboard maintainer. Do not edit Stage 008-owned/actively edited files, including `local_extension_store.dart`, `dynamic_record_pages.part.dart`, `doctype_builder.part.dart`, `native_english_messages.dart`, their tests, Core metadata/extension bundle sources/tests, or S008 documentation/evidence. Do not edit `AGENTS.md`, `VENTIO_ROADMAP.md`, `docs/STANDALONE_ARCHITECTURE.md`, historical Host/Client/PostgreSQL/synchronization code, or unrelated stages. Do not create a second source of business data, depend on Host/network services, or implement deferred capabilities.

## Stable acceptance assertions

Define these assertion IDs and measurable checks in the acceptance document before implementation; refine as necessary without weakening the official contract:
- `S018-AC01`: typed scoped defaults are stable; valid set/read survives close and reopen of a real on-disk store.
- `S018-AC02`: invalid key/type/range/value and missing/unsupported schema versions are rejected without changing committed settings.
- `S018-AC03`: explicit reset atomically restores defaults and does not silently remove credentials.
- `S018-AC04`: change-history hook fires only after durable commit and excludes values/secrets.
- `S018-AC05`: preferences and secrets use separate stores; sentinel secrets are absent from ordinary persistence, logs, diagnostics and UI readback.
- `S018-AC06`: administrative reads/writes enforce authorization at the service boundary; denied access leaves real persisted state unchanged.
- `S018-AC07`: standalone offline settings UI is reachable without Host configuration and exposes validation, reset and failure states in English.

Test normal, invalid, boundary, persistence/reopen, reset, missing-version/corrupt-storage, authorization, secret-separation/redaction, and UI behavior with disposable data. Do not rely only on mocks, compilation, static analysis, or source inspection for acceptance evidence.

## Verification policy

Follow `AGENTS.md` and `docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md`. Run S018 acceptance tests and relevant affected-component regressions, Dart formatter, and Flutter static analysis. On Linux, use targeted Linux-compatible commands; do not run the full platform regression suite or Windows Release build routinely. Use a Debug build only if executable behavior needs it and no suitable build exists. Record exact commands, exits, pass/fail/skip counts, evidence paths, failures and recovery. Skips are not passes. Do not claim Windows runtime behavior verified on Linux; identify narrowly scoped Windows checks for the Local Lead. Do not claim human acceptance or production readiness.

## Review, commit, and handoff

Review the complete diff for scope, security, offline operation, data integrity, LF line endings, whitespace, and generated/secret artifacts. Commit implementation, tests, acceptance documentation and reproducible text evidence on `codex/cloud-s018-system-settings`; push normally when permitted. Never mark S018 AUTO-VERIFIED. The Local Lead will review and integrate, maintain the central dashboard, and run only necessary Windows-specific verification.

Return the final commit SHA and remote status; exact files changed; every AC result and evidence path; exact verification commands, exits and counts; failed attempts/resolutions; and remaining integration or Windows verification.
