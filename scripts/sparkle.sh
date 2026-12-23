#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.1
sha256=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
sdk="$PWD/.build/Sparkle-$version"
if [[ ! -d "$sdk" ]]; then
    mkdir -p .build
    stage="$(mktemp -d "$PWD/.build/sparkle.XXXXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    curl --proto '=https' --proto-redir '=https' --retry 2 --max-time 180 -fsSL \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" \
        -o "$stage/sdk.tar.xz"
    echo "$sha256  $stage/sdk.tar.xz" | shasum -a 256 -c - >&2
    mkdir "$stage/sdk"
    tar -xf "$stage/sdk.tar.xz" -C "$stage/sdk"
    mv "$stage/sdk" "$sdk"
fi
echo "$sdk"
