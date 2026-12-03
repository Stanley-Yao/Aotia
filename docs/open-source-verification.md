# Public source verification — 2026-12-03

This is a sanitized development-source snapshot, not a new signed/notarized app release. The original private development workspace and production AWS/Stripe resources were not modified.

## Passed

- Clean-source Apple-only Release Xcode build, with Sparkle resolved from its pinned package version; no bundled model/runtime or private signing identity required.
- `scripts/test.sh`: benchmark, Hy-MT transport/output guards, Python developer runtime, selection/clipboard, update configuration, model-import, Q4 download/network and native artifact guards.
- License wire/signature/trial tests, recovery persistence/client tests, checkout destination/privacy tests, license-settings copy tests and crash-report/MetricKit tests.
- Update-release gate regressions: 4 tests passed. They test the official release-validation source; they do not make this self-build an official signed release.
- Website dependency installation, static Next.js build and TypeScript checking.
- Infrastructure TypeScript checking and all 111 tests (93 Node tests plus 18 CDK tests), no skips. A clean-checkout test setup omission was fixed by bundling all Lambda assets in `pretest`.
- Public source privacy review by a separate read-only reviewer. No embedded real secrets or customer/payment data found; supplied website images were reviewed.
- Gitleaks scan found no leaks; exact comparison against four private local environment values found no matches. Final staged files were also inspected for private/artifact filenames and large binaries.

## Known failing gate

`./scripts/test-localization.sh` stops at its catalog completeness check: 15 existing model-download/status message entries do not cover all 33 interface languages. These are inherited source issues, not silently skipped or fixed as part of publishing. The app builds despite these omissions. The Swift localization/runtime resource check was run separately against the built app and passed: all 33 resource bundles, script/system fallbacks, RTL, immediate lookup and status arguments. This does not make the catalog completeness gate pass.

## Not verified by this publication

- Building a new GGUF helper from scratch with the public guide and then running actual local-model inference in this new checkout.
- Native GUI selection capture/global hotkeys or all third-party app compatibility.
- A new signed/notarized release, Sparkle installation or real Stripe payment.
- Every interface locale by a native speaker, or broad translation quality.

The repository includes source for those paths, but code publication and a successful Apple-only build do not prove these runtime scenarios. Existing upstream licenses remain separate from Aotia's MIT license. Actual model/effort/token/cost measurements for this task are unavailable.
