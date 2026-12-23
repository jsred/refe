#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-prepare}"
case "$mode" in
    prepare|sign|publish) ;;
    *) echo "Usage: scripts/release.sh [prepare|sign|publish]" >&2; exit 2 ;;
esac
repo=jsred/refe
account=jsred.refe
plist=Resources/Info.plist
field() { plutil -extract "$1" raw "$plist"; }
version="$(field CFBundleShortVersionString)"
build="$(field CFBundleVersion)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[1-9][0-9]*$ ]] || exit 1
tag="v$version"
notes="releases/$version.md"
archive="Refe-$version-universal.zip"
base="https://github.com/$repo/releases/download/$tag/"
dest="dist/releases/$tag"

if [[ "$mode" == publish ]]; then
    head="$(git rev-parse HEAD)"
    [[ -z "$(git status --porcelain)" && "$(gh api "repos/$repo/commits/main" --jq .sha)" == "$head" ]] || {
        echo "Push a clean working tree to main first." >&2; exit 1;
    }
    previous="$(gh release list --repo "$repo" --exclude-drafts --exclude-pre-releases --limit 1 --json tagName --jq '.[0].tagName // empty')"
    if [[ -n "$previous" ]]; then
        old="$(gh api "repos/$repo/contents/$plist?ref=$previous" -H 'Accept: application/vnd.github.raw+json' | plutil -extract CFBundleVersion raw -)"
        [[ "$old" =~ ^[1-9][0-9]*$ && "$build" -gt "$old" && "$tag" != "$previous" && "$(printf '%s\n' "$previous" "$tag" | sort -V | tail -1)" == "$tag" ]] || {
            echo "Increase both release and build numbers." >&2; exit 1;
        }
    fi
fi
sdk="$(scripts/sparkle.sh)"
if [[ "$mode" != prepare ]]; then
    [[ -s "$notes" ]] || { echo "Missing $notes" >&2; exit 1; }
    [[ "$("$sdk/bin/generate_keys" --account "$account" -p)" == "$(field SUPublicEDKey)" ]] || {
        echo "Expected the Refe signing key in Keychain." >&2; exit 1;
    }
fi

scripts/swift.sh test
scripts/build.sh
tmp="$(mktemp -d "$PWD/.build/release.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
ditto -c -k --keepParent --norsrc --noextattr --noacl dist/Refe.app "$tmp/$archive"
ditto -x -k "$tmp/$archive" "$tmp/unpacked"
codesign --verify --deep --strict "$tmp/unpacked/Refe.app"
mkdir -p "$dest"
if [[ "$mode" == prepare ]]; then
    cp "$tmp/$archive" "$dest/"
    rm -f "$dest/appcast.xml"
    echo "Prepared $dest/$archive"
    exit 0
fi

cp "$notes" "$tmp/${archive%.zip}.txt"
"$sdk/bin/generate_appcast" --account "$account" --download-url-prefix "$base" --embed-release-notes "$tmp"
feed="$tmp/appcast.xml"
grep -Fq "$base$archive" "$feed"
grep -Fq "<sparkle:version>$build</sparkle:version>" "$feed"
grep -Fq "<sparkle:bundleIdentifier>$(field CFBundleIdentifier)</sparkle:bundleIdentifier>" "$feed"
"$sdk/bin/sign_update" --account "$account" --verify "$feed"
signature="$(xmllint --xpath 'string(//enclosure/@*[local-name()="edSignature"])' "$feed")"
"$sdk/bin/sign_update" --account "$account" --verify "$tmp/$archive" "$signature"
cp "$feed" "$tmp/$archive" "$dest/"
echo "Verified $dest"
if [[ "$mode" == publish ]]; then
    [[ "$(git rev-parse HEAD)" == "$head" && -z "$(git status --porcelain)" ]] || exit 1
    gh release create "$tag" --repo "$repo" --target "$head" --latest --title "Refe $version" \
        --notes-file "$notes" "$dest/$archive" "$dest/appcast.xml"
fi
