#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUTPUT="${1:-$ROOT/build}"
xcodebuild -project "$ROOT/LiveContainer.xcodeproj" -target LiveContainerShared \
    -sdk iphoneos -configuration Release SYMROOT="$OUTPUT" OBJROOT="$OUTPUT/Intermediates" \
    CODE_SIGNING_ALLOWED=NO build
sh "$ROOT/LCOrbit/Tests/verify.sh" "$OUTPUT/Release-iphoneos/LiveContainerShared.framework/LiveContainerShared"
