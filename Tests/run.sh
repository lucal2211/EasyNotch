#!/bin/bash
# Compiles the app's pure logic together with Tests/main.swift and runs it (macOS only).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/easynotch-tests"
xcrun swiftc -O -o "$OUT" \
    Tests/main.swift Tests/Stubs.swift \
    EasyNotch/Services/Calculator.swift \
    EasyNotch/Support/SecretDetector.swift \
    EasyNotch/Support/QuickEntryParser.swift \
    EasyNotch/Support/AlertRules.swift \
    EasyNotch/Support/Updater.swift \
    EasyNotch/Services/ShowTimerService.swift \
    EasyNotch/Services/HomeKitProtocol.swift
"$OUT"
