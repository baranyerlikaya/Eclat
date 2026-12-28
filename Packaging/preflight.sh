#!/usr/bin/env bash
# Offline checks before handing a revision to the iOS build machine.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

sources=()
while IFS= read -r -d '' file; do
    sources+=("$file")
done < <(find Koda KodaCore/Sources Shared KodaWidgets KodaShare -name '*.swift' -print0)
for target in arm64-apple-ios26.0 arm64-apple-macosx26.0; do
    swiftc -frontend -parse -swift-version 6 -target "$target" "${sources[@]}"
    echo "Swift syntax passed for $target"
done

# Ownership errors can first appear during SIL generation. Compile through
# object generation and execute the file access paths, including failures.
swiftc -swift-version 6 -default-isolation MainActor -O -whole-module-optimization \
    Koda/Cloud/CoordinatedFile.swift Packaging/CheckCoordinatedFile.swift \
    -o "$work/check-file"
"$work/check-file"

swiftc -swift-version 6 -default-isolation MainActor -O -whole-module-optimization \
    Koda/Player/PlayerPull.swift Packaging/CheckPlayerPull.swift -o "$work/check-pull"
"$work/check-pull"
