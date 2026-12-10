#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
mode=${1:-build}
case "$mode" in
    build|test) ;;
    *) printf 'Usage: %s [build|test]\n' "$0" >&2; exit 2 ;;
esac
out="$root/.build"
mkdir -p "$out/toolchain" "$out/ModuleCache" "$out/debug"
options=(-swift-version 6 -sdk "$(xcrun --show-sdk-path)" -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$out/ModuleCache")
headers=/Library/Developer/CommandLineTools/usr/include/swift
if [[ "$(xcode-select -p)" == /Library/Developer/CommandLineTools &&
      -f "$headers/module.modulemap" && -f "$headers/bridging.modulemap" ]] &&
    diff -I '^// Copyright' "$headers/module.modulemap" "$headers/bridging.modulemap" >/dev/null; then
    # Mask an identical duplicate SwiftBridging declaration in some CLT installs.
    overlay="$out/toolchain"
    touch "$overlay/empty"
    empty="${overlay//\\/\\\\}/empty"
    empty="${empty//\"/\\\"}"
    printf '{"version":0,"use-external-names":false,"roots":[{"type":"file","name":"%s/bridging.modulemap","external-contents":"%s"}]}\n' \
        "$headers" "$empty" > "$overlay/module.json"
    options+=(-vfsoverlay "$overlay/module.json" -Xcc -ivfsoverlay -Xcc "$overlay/module.json")
fi
swiftc "${options[@]}" -enable-testing -emit-module -emit-module-path "$out/RenameCore.swiftmodule" \
    -emit-library -static -module-name RenameCore Sources/RenameCore/*.swift -o "$out/libRenameCore.a"
links=(-I "$out" -L "$out" -lRenameCore)
if [[ "$mode" == build ]]; then
    swiftc "${options[@]}" "${links[@]}" Sources/SuprenamMac/*.swift -o "$out/debug/Suprenam"
else
    swiftc "${options[@]}" "${links[@]}" -parse-as-library Tests/RenameCoreTests/*.swift -o "$out/RenameCoreTests"
    "$out/RenameCoreTests"
fi
