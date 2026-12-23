#!/bin/bash
set -eu
# Some standalone Command Line Tools ship the macOS 27 SDK without SwiftUIMacros.
sdk="$(xcrun --sdk macosx --show-sdk-path)"
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ "$1" == test && -d "$plugins" ]]; then
    set -- "$@" -Xswiftc -plugin-path -Xswiftc "$plugins"
fi
fallback="$(dirname "$sdk")/MacOSX26.5.sdk"
if [[ "$sdk" == *CommandLineTools* && -d "$fallback" ]]; then
    exec swift "$@" --sdk "$fallback"
fi
exec swift "$@"
