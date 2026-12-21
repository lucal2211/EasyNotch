#!/bin/bash
# Copies the shared HomeKit message definitions into the helper add-on.
# With --check it only verifies that both copies are equal (used by CI).
set -euo pipefail
cd "$(dirname "$0")/.."
SRC=EasyNotch/Services/HomeKitProtocol.swift
DST=Addons/HomeKitHelper/EasyNotchHome/HomeKitProtocol.swift
if [ "${1:-}" = "--check" ]; then
    cmp -s "$SRC" "$DST" || { echo "HomeKitProtocol.swift differs, run Scripts/sync-homekit-protocol.sh"; exit 1; }
else
    cp "$SRC" "$DST"
fi
