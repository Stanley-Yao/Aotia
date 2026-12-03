#!/bin/zsh
set -eu
# Build-time packaging only; installed Aotia launches the signed helper directly.
# An explicit Apple-only developer build needs no GGUF downloads or helper binary.
# Normal builds still fail closed if the pinned runtime/model is absent or invalid.
if [[ "${AOTIA_APPLE_ONLY:-NO}" == YES ]]; then
    /bin/rm -rf "${TARGET_BUILD_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/LocalRuntime"
    print 'Apple-only build: local GGUF engines are unavailable.'
    exit 0
fi
TASK_ROOT="${SRCROOT:?}"
DESTINATION="${TARGET_BUILD_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/LocalRuntime"
BINARY="$TASK_ROOT/runtime/release-macos26/bin/llama-server"
MODEL="$TASK_ROOT/models/Hy-MT2-1.8B-1.25Bit-STQ43.gguf"
BUILD_RECORD="$TASK_ROOT/docs/releases/runtime-build.json"
EXPECTED_BINARY=$(/usr/bin/plutil -extract unsignedBinarySHA256 raw -o - "$BUILD_RECORD")
ACTUAL_BINARY=$(/usr/bin/shasum -a 256 "$BINARY" | /usr/bin/awk '{print $1}')
[[ "$ACTUAL_BINARY" == "$EXPECTED_BINARY" ]] || { print -u2 'Unverified runtime binary; rebuild and verify provenance first.'; exit 1; }
ACTUAL_MODEL=$(/usr/bin/shasum -a 256 "$MODEL" | /usr/bin/awk '{print $1}')
[[ "$ACTUAL_MODEL" == e482a38ceaaf8420573483c96ddc8449922b5f5de6a8023b70316e65d41e6de7 ]] || { print -u2 'Bundled model checksum mismatch.'; exit 1; }
/bin/mkdir -p "$DESTINATION/models" "$DESTINATION/Notices"
/usr/bin/ditto "$BINARY" "$DESTINATION/llama-server"
/bin/chmod 755 "$DESTINATION/llama-server"
if [[ "${CODE_SIGNING_ALLOWED:-YES}" != NO ]]; then
    /usr/bin/codesign --force --options runtime --timestamp --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$DESTINATION/llama-server"
fi
# Validate compiled bytes independently of Xcode's later export re-signing.
TASK_TEMP=$(/usr/bin/mktemp -d)
trap '/bin/rm -rf "$TASK_TEMP"' EXIT
/usr/bin/ditto "$DESTINATION/llama-server" "$TASK_TEMP/llama-server"
/usr/bin/codesign --remove-signature "$TASK_TEMP/llama-server"
EXECUTABLE_SHA=$(/usr/bin/shasum -a 256 "$TASK_TEMP/llama-server" | /usr/bin/awk '{print $1}')
# Keep the original signed-file digest for release provenance too.
FINAL_BINARY=$(/usr/bin/shasum -a 256 "$DESTINATION/llama-server" | /usr/bin/awk '{print $1}')
/usr/bin/ditto "$MODEL" "$DESTINATION/models/Hy-MT2-1.8B-1.25Bit-STQ43.gguf"
/usr/bin/ditto "$TASK_ROOT/docs/Hy-MT2-LICENSE.txt" "$DESTINATION/Notices/Hy-MT2-LICENSE.txt"
/usr/bin/ditto "$TASK_ROOT/docs/llama-runtime-LICENSE" "$DESTINATION/Notices/llama-runtime-LICENSE"
/usr/bin/ditto "$TASK_ROOT/docs/stq-conversion.json" "$DESTINATION/Notices/stq-conversion.json"
/bin/cat > "$DESTINATION/manifest.json" <<MANIFEST
{"sourceRevision":"1e411d8f5a1e23525fa3265dfb4bd76265465397","sourceArchiveSHA256":"e7b9788ae7d41bf388ce4f89d38d372ed17aab2c2da1169f7620acb8419c8e51","binarySHA256":"$FINAL_BINARY","executableSHA256":"$EXECUTABLE_SHA","GGML_METAL":"OFF","minimumSystemVersion":"26.0","architecture":"arm64"}
MANIFEST
