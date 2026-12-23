#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/swift.sh build -c release
bin="$(scripts/swift.sh build -c release --show-bin-path)"
contents="dist/Refe.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" .build/Refe.iconset
cp "$bin/Refe" "$contents/MacOS/Refe"
cp Resources/Info.plist "$contents/"
swift scripts/icon.swift .build/Refe.iconset
iconutil -c icns .build/Refe.iconset -o "$contents/Resources/Refe.icns"
codesign --force --sign - dist/Refe.app
codesign --verify --strict dist/Refe.app
echo "Built dist/Refe.app"
