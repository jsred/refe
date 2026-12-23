#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="$(scripts/sparkle.sh)"
args=(-c release --arch arm64 --arch x86_64)
scripts/swift.sh build "${args[@]}" -Xswiftc -DREFE_SPARKLE -Xswiftc -F -Xswiftc "$sdk" \
    -Xlinker -F -Xlinker "$sdk" -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'
bin="$(scripts/swift.sh build "${args[@]}" --show-bin-path)"
mkdir -p dist .build/Refe.iconset
stage="$(mktemp -d "$PWD/dist/build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Refe.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Frameworks"
cp "$bin/Refe" "$contents/MacOS/Refe"
cp Resources/Info.plist "$contents/"
ditto "$sdk/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
cp "$sdk/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
swift scripts/icon.swift .build/Refe.iconset
iconutil -c icns .build/Refe.iconset -o "$contents/Resources/Refe.icns"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
lipo "$contents/MacOS/Refe" -verify_arch arm64
lipo "$contents/MacOS/Refe" -verify_arch x86_64
otool -L "$contents/MacOS/Refe" | grep -F '@rpath/Sparkle.framework/'
if [[ -d dist/Refe.app ]]; then mv dist/Refe.app "$stage/old.app"; fi
mv "$app" dist/Refe.app
echo "Built dist/Refe.app"
