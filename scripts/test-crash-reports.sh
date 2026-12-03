#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library -strict-concurrency=complete -warnings-as-errors \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CrashReport.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CrashReporter.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/MetricKitCrashSubscriber.swift" \
  "$PROJECT_ROOT/Tests/CrashReportTests.swift" -o "$TEST_DIR/crash-reports"
"$TEST_DIR/crash-reports"
xcrun swiftc -parse-as-library -strict-concurrency=complete -warnings-as-errors \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CrashReport.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/CrashReporter.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/MetricKitCrashSubscriber.swift" \
  "$PROJECT_ROOT/Tests/MetricKitSubscriptionTests.swift" -o "$TEST_DIR/metric-kit-subscriptions"
"$TEST_DIR/metric-kit-subscriptions"
