#!/bin/bash
# Builds EasyNotch (Release) and installs it to /Applications, then relaunches it.
# Usage: Scripts/install-dev.sh
set -euo pipefail
cd "$(dirname "$0")/.."

xcodebuild -project EasyNotch.xcodeproj -scheme EasyNotch -configuration Release \
    -derivedDataPath /tmp/EasyNotchBuild build 2>&1 \
    | grep -E '^/.*(error|warning):|BUILD (SUCCEEDED|FAILED)' | sort -u

pkill -x EasyNotch || true
sleep 0.5
rm -rf /Applications/EasyNotch.app
cp -R /tmp/EasyNotchBuild/Build/Products/Release/EasyNotch.app /Applications/
open /Applications/EasyNotch.app
