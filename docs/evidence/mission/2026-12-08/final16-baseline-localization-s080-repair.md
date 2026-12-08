# Shared localization and S080 fixture cleanup repair

Parent 2d8a49953cd9ef0f96d262974503ae724a26c6d1. Original VITO run 48112650175. Source changes only; tests NOT_RUN.

- Native English catalog contains 1470 distinct literal keys. Three camelCase S072 route message keys violated Core EnglishCatalog's lowercase message-key contract, blocking controller initialization. Rename those keys to snake_case; explicitly map graph edge wire values to the valid catalog keys without changing graph metadata or validation. Static literal-key scan now finds zero invalid/duplicate keys. Add a catalog initialization/route-label regression test.
- S080 task target adapter's fixture failed PERMISSION_NAMESPACE before identity and transaction initialization. Use extension.sales permissions and label keys, matching localPermissionPrefix; no production permission policy changes.
- Register teardown callbacks immediately after acquiring each fixture resource, capturing the actual resource for the current test. Setup store closes on failure and before reopening; identity signs out before coordinator closes; coordinator closes before directory deletion. Apply equivalent partial-setup cleanup to the S080 repository fixture. Preserve all original test expectations. No claim this proves the original cancellation cause or resolves all runtime failures.
- No test execution, no full rerun, no acceptance or registry changes. Core-specific compiler/runner issues and remaining behavioral failures still open. Targeted S072/S080 and catalog validation required.
