#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BINARY="${1:-$ROOT/build/Release-iphoneos/LiveContainerShared.framework/LiveContainerShared}"
xcrun lipo "$BINARY" -verify_arch arm64
xcrun nm -gU "$BINARY" | grep -q ' _LCOrbitStartBuiltIn$'
xcrun nm -gU "$BINARY" | grep -q ' _LCFloatingMenuCreateReturnBead$'
xcrun nm -gU "$BINARY" | grep -q ' _LCFloatingMenuSetPreference$'
if xcrun otool -L "$BINARY" | grep -Fq 'LCFloatingMenu.dylib'; then
    echo "Unexpected dependency on a standalone floating menu" >&2
    exit 1
fi
python3 "$ROOT/LCOrbit/Tests/check-native-settings-row.py"
