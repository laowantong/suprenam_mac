#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
Support/swift.sh build
destination="$PWD/dist/Suprenam-Mac.app"
mkdir -p "$PWD/dist"
# Stage beside the destination so the signed bundle can be installed with a rename.
staging=$(mktemp -d "$PWD/dist/.suprenam.XXXXXX")
trap 'rm -rf "$staging"' EXIT
app="$staging/Suprenam-Mac.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/debug/Suprenam "$app/Contents/MacOS/"
cp Support/AppIcon.icns LICENSE "$app/Contents/Resources/"
cp Support/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ -e "$destination" ]]; then mv "$destination" "$staging/previous.app"; fi
if ! mv "$app" "$destination"; then
    if [[ -e "$staging/previous.app" ]]; then mv "$staging/previous.app" "$destination"; fi
    exit 1
fi
printf 'Built %s\n' "$destination"
