#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
OUTPUT="${1:-$PROJECT_ROOT/work/AotiaCrashReportHarness.app}"
mkdir -p "$OUTPUT/Contents/MacOS"
xcrun swiftc -parse-as-library -strict-concurrency=complete -warnings-as-errors \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CrashReport.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CrashReporter.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CrashReportSettingsSection.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/AppLocalization.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/TranslationLanguages.swift" \
  "$PROJECT_ROOT/Tests/CrashReportUIHarness.swift" -o "$OUTPUT/Contents/MacOS/AotiaCrashReportHarness"
cat > "$OUTPUT/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>ai.nvapp.AotiaCrashReportHarness</string><key>CFBundleExecutable</key><string>AotiaCrashReportHarness</string><key>CFBundleName</key><string>Aotia Crash Report Harness</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PLIST
print "Built isolated UI harness: $OUTPUT (launch with native UI tools)"
