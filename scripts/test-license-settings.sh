#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library -strict-concurrency=complete -warnings-as-errors \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseConfiguration.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseManager.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CheckoutClient.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseRecoveryClient.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseRecoveryView.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseSettingsView.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/AppLocalization.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/TranslationLanguages.swift" \
  "$PROJECT_ROOT/Tests/LicenseSettingsCopyTests.swift" -o "$TEST_DIR/license-settings-tests"
"$TEST_DIR/license-settings-tests"
