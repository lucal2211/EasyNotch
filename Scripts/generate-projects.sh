#!/bin/bash
# Regenerates the Xcode projects after adding or removing source files.
# Usage: Scripts/generate-projects.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(grep -o 'MARKETING_VERSION = "[0-9.]*"' EasyNotch.xcodeproj/project.pbxproj | head -1 | cut -d'"' -f2)}"
Scripts/sync-homekit-protocol.sh
python3 Scripts/generate-project.py . EasyNotch de.luca.easynotch "$VERSION" 26.0 "$(cat Scripts/project-options.json)"
python3 Scripts/generate-project.py Addons/HomeKitHelper EasyNotchHome de.luca.easynotch.home 1.0 26.0 \
    "$(cat Addons/HomeKitHelper/project-options.json)"
