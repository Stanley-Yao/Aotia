#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
APP_BUNDLE="$PROJECT_ROOT/build/Build/Products/Release/Aotia.app"
python3 "$PROJECT_ROOT/Tests/LocalizationCatalogTests.py"
xcrun swiftc -parse-as-library \
  "$PROJECT_ROOT/OfflineTranslatorPOC/TranslationLanguages.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/AppLocalization.swift" \
  "$PROJECT_ROOT/Tests/LocalizationTests.swift" \
  -o "$TEST_DIR/localization-tests"
"$TEST_DIR/localization-tests" "$APP_BUNDLE"
