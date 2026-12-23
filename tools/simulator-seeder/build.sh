#!/bin/bash
# Builds Seeder for the simulator. Needs xcodegen; no Apple account or team.
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
xcodegen generate --quiet
xcodebuild build -project Seeder.xcodeproj -scheme Seeder -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build ARCHS=arm64 CODE_SIGN_IDENTITY=- -quiet
echo "$PWD/build/Build/Products/Debug-iphonesimulator/Seeder.app"
