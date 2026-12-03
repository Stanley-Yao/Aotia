# Aotia — AI Offline Translator in App

Select text in another Mac app, press **Control + Option + T**, and read the translation without switching to a browser or pasting it manually.

[Website and official download](https://aotia.app) · [Help](https://aotia.app/en/help/) · [Privacy](https://aotia.app/en/privacy/) · [Contact](mailto:info@nvapp.ai)

![Aotia translating a sample Slack message](website/public/screenshots/slack-aotia-english.png)

- **On-device translation:** Apple Translation and local Hy-MT2 engines.
- **Selection translation:** global shortcut and menu-bar entry point; availability depends on the source app exposing its selection or responding to Copy.
- **Language controls:** automatic source detection, source/target switching, and 33 interface languages. Actual translation-language availability depends on the engine and installed system resources.
- **Rephrase (Beta):** proofreading, casual and formal styles in the original language. Check the meaning before using AI output.
- **Mac controls:** configurable shortcut, resizable windows, appearance settings and font size.

Created by [nvapp.ai](https://nvapp.ai). Apple Silicon and macOS 26 or newer are required; use Xcode 26 or newer. The Xcode project and scheme retain their original `OfflineTranslatorPOC` names.

## Build from source

The repository contains app, website and backend/CDK source. It does **not** contain model weights, runtime binaries, credentials, customer records or signing certificates.

### Start with Apple Translation

This builds directly from the checkout without downloading a model. Xcode resolves the pinned Sparkle dependency over the network.

```sh
git clone git@github.com:Stanley-Yao/Aotia.git
cd Aotia
xcodebuild -project OfflineTranslatorPOC.xcodeproj \
  -scheme OfflineTranslatorPOC -configuration Release \
  -derivedDataPath build AOTIA_APPLE_ONLY=YES CODE_SIGNING_ALLOWED=NO build
```

The app is at `build/Build/Products/Release/Aotia.app`. This unsigned developer build is not a notarized distribution. For local signed builds, select your own signing team in Xcode. Grant Accessibility permission to your build before using cross-app selection. Apple may request an initial language-resource download; offline translation is available after those resources are installed.

`AOTIA_APPLE_ONLY=YES` intentionally omits the GGUF helper and models; selecting Hy-MT2 in this build cannot run local inference. See [local model build instructions](docs/building-local-models.md) for the full build.

### Self-built versus official versions

Self-builds use bundle ID `app.aotia.opensource`, a separate Keychain license/trial service and an unconfigured updater (`SelfBuildInfo.plist`). They must not overwrite the official app or its trial/license record. The official release metadata/public verification keys are retained as source examples; no private signing key is included. Do not run the official app and a GGUF self-build concurrently: both currently use the same local inference port and model-data directory.

The source retains the official 30-day trial and licensing implementation; MIT permits you to modify it for your own build. Public licensing/checkout endpoints in `LicenseConfiguration.swift` belong to the official service. Do not send automated tests or your fork's customers to it: configure your own backend, public verification key and URLs before redistribution. Crash reporting is optional and off by default; configure your own endpoint for redistributed builds. The official signed/notarized installer, paid licenses and updates remain available from the website; the MIT source license is separate from that service.

This is a development snapshot. The source includes an experimental Reply Beta flow that is **not a released or recommended feature**. Translation and rephrasing are the supported product focus.

## Tests

Run the tests relevant to your changes. Most core tests use synthetic data and require no model or cloud account:

```sh
./scripts/test.sh
./scripts/test-checkout.sh
./scripts/test-license.sh
./scripts/test-license-recovery.sh
./scripts/test-license-settings.sh
./scripts/test-crash-reports.sh
./scripts/test-localization.sh
python3 Tests/UpdateReleaseGateTests.py
```

License/recovery tests need Node.js and the dependencies installed under `infra` (`npm ci --prefix infra`). Native model integration and signature tests require separately built runtime/model artifacts. UI harnesses interact with macOS and should be run deliberately. The localization catalog has known incomplete legacy model-download translations; see [verification notes](docs/open-source-verification.md).

## Website and infrastructure

- [`website/`](website/README.md): Next.js/TypeScript English and Chinese landing pages. Copy `.env.example` to `.env.local` and configure public URLs as needed. Never place a Stripe secret key in frontend configuration.
- [`infra/`](infra/README.md): AWS CDK stacks and anonymous metrics/crash collectors, Stripe fulfillment, license activation/recovery and email templates. Deployment configuration uses synthetic examples; checkout is disabled by default. This repository publication does not change production resources.

## Privacy

Translation inference runs on the Mac; Apple language downloads and optional model downloads need a connection. Selection capture first reads Accessibility text and can fall back to an automatic Copy operation, which updates the clipboard. The app does not continuously monitor selections. Purchases, activation/recovery, update checks and opted-in crash diagnostics use network services; “offline translation” does not mean every product operation is offline.

Never attach selected private text, activation codes, `.env` files, raw crash reports or customer records to GitHub issues. See [SECURITY.md](SECURITY.md) for private security reports.

## License

Aotia-owned source is [MIT licensed](LICENSE). Third-party code/models keep their own licenses: [third-party notices](THIRD_PARTY_NOTICES.md). Model weights and upstream runtime source are downloaded separately; the MIT license does not relicense those artifacts. The Aotia name and logo identify the official project; modified distributions should use their own branding and must not imply official endorsement.
