#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library -strict-concurrency=complete -warnings-as-errors \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseConfiguration.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CheckoutClient.swift" \
  "$PROJECT_ROOT/Tests/CheckoutTests.swift" -o "$TEST_DIR/checkout-tests"
"$TEST_DIR/checkout-tests"
