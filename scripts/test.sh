#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library -module-cache-path "$TEST_DIR/module-cache" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/TranslationEngine.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/BenchmarkRunner.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/TranslationLanguages.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/HyMTTranslationEngine.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/Q4ModelDownload.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/NativeModelRuntime.swift" \
  "$PROJECT_ROOT/Tests/BenchmarkTests.swift" \
  -o "$TEST_DIR/benchmark-tests"
"$TEST_DIR/benchmark-tests"

xcrun swiftc -parse-as-library -module-cache-path "$TEST_DIR/module-cache" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/TranslationEngine.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/TranslationLanguages.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/HyMTTranslationEngine.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/Q4ModelDownload.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/NativeModelRuntime.swift" \
  "$PROJECT_ROOT/Tests/HyMTTests.swift" \
  -o "$TEST_DIR/hymt-tests"
"$TEST_DIR/hymt-tests"
python3 "$PROJECT_ROOT/Tests/RuntimeTests.py"
xcrun swiftc -parse-as-library \
  "$PROJECT_ROOT/OfflineTranslatorPOC/SelectedTextReader.swift" \
  "$PROJECT_ROOT/Tests/SelectedTextTests.swift" \
  -o "$TEST_DIR/selected-text-tests"
"$TEST_DIR/selected-text-tests"
xcrun swiftc -parse-as-library \
  "$PROJECT_ROOT/OfflineTranslatorPOC/UpdateConfiguration.swift" \
  "$PROJECT_ROOT/Tests/UpdateConfigurationTests.swift" \
  -o "$TEST_DIR/update-configuration-tests"
"$TEST_DIR/update-configuration-tests"
xcrun swiftc -parse-as-library \
  "$PROJECT_ROOT/OfflineTranslatorPOC/ModelLibrary.swift" \
  "$PROJECT_ROOT/Tests/ModelLibraryTests.swift" \
  -o "$TEST_DIR/model-library-tests"
"$TEST_DIR/model-library-tests"

xcrun swiftc -parse-as-library -module-cache-path "$PROJECT_ROOT/build/DownloadModuleCache" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/Q4ModelDownload.swift" \
  "$PROJECT_ROOT/Tests/Q4ModelDownloadTests.swift" \
  -o "$TEST_DIR/q4-download-tests"
python3 "$PROJECT_ROOT/Tests/Q4DownloadNetworkTests.py" "$TEST_DIR/q4-download-tests"

xcrun swiftc -parse-as-library \
  "$PROJECT_ROOT/OfflineTranslatorPOC/Q4ModelDownload.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/NativeModelRuntime.swift" \
  "$PROJECT_ROOT/Tests/NativeRuntimeTests.swift" \
  -o "$TEST_DIR/native-runtime-tests"
"$TEST_DIR/native-runtime-tests"
