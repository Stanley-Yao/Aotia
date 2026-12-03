#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
APP="${1:-$PROJECT_ROOT/build/developer-id-release/Build/Products/Release/Aotia.app}"
Q4="${2:-$PROJECT_ROOT/models/Hy-MT2-1.8B-Q4_K_M.gguf}"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
for TEST in NativeRuntimeTests NativeRuntimeIntegrationTests NativeRuntimeFailureTests; do
    xcrun swiftc -parse-as-library \
        "$PROJECT_ROOT/OfflineTranslatorPOC/Q4ModelDownload.swift" \
        "$PROJECT_ROOT/OfflineTranslatorPOC/NativeModelRuntime.swift" \
        "$PROJECT_ROOT/Tests/$TEST.swift" -o "$TEST_DIR/$TEST"
    "$TEST_DIR/$TEST" "$APP/Contents/Resources/LocalRuntime" "$Q4"
done
