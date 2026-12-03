#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library -strict-concurrency=complete -warnings-as-errors \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseConfiguration.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseManager.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseRecoveryClient.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseRecoveryView.swift" \
  "$PROJECT_ROOT/Tests/LicenseRecoveryTests.swift" -o "$TEST_DIR/persistence"
"$TEST_DIR/persistence"
xcrun swiftc -parse-as-library -strict-concurrency=complete -warnings-as-errors \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseConfiguration.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseRecoveryClient.swift" \
  "$PROJECT_ROOT/Tests/LicenseRecoveryClientTests.swift" -o "$TEST_DIR/client"
"$TEST_DIR/client"
