#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/orbit-compatibility-tests.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
python3 - "$ROOT" "$WORK" <<'EXTRACT'
from pathlib import Path
import sys
root,work=map(Path,sys.argv[1:])
source=(root/'LCOrbit/Core/LCOrbitMultitaskUI.m').read_text()
parts=[]
for signature in ['static BOOL PhysicalTopAvoidanceEnabled(', 'static BOOL GuestOwnsTopInset(', 'static BOOL UIKitTopInsetEnhanced(', '+ (BOOL)usesAppTopInsetForBundle:', '+ (void)setUsesAppTopInset:', '+ (NSInteger)topInsetModeForBundle:', '+ (void)setTopInsetMode:']:
    if signature not in source:
        raise SystemExit('Missing compatibility API: '+signature)
    start=source.index(signature)
    end=source.index('}',start)+1 if signature.startswith('+ (BOOL)') or signature.startswith('+ (NSInteger)') else source.index('\n}',start)+2
    parts.append(source[start:end])
(work/'compatibility.inc').write_text('\n'.join(parts[:3])+'\n@implementation LCOrbitMultitask (Compatibility)\n'+'\n'.join(parts[3:])+'\n@end\n')
menu=(root/'LCFloatingMenu/LCFloatingMenu.m').read_text()
app=(root/'LiveContainerSwiftUI/Views/AppList/AppSettings/LCAppSettingsView.swift').read_text()
assert 'let bundlePath = appInfo.relativeBundlePath' in app, 'Compatibility must use the relative install path'
assert 'Picker("顶部布局"' in app
assert 'LCOrbitSetAppTopInsetMode(bundlePath, mode)' in app
assert 'LCOrbitSetAppAutoPiP(bundlePath, shared, enabled)' in app
assert 'topInsetModeForBundle:bundlePath' in menu and 'setTopInsetMode:mode forBundle:bundlePath' in menu
assert 'compatibilityPage:' not in menu
print('Compatibility settings source contracts: passed')
EXTRACT
xcrun --sdk macosx clang -fobjc-arc -Wall -Wextra -Werror -Wno-unused-parameter -framework Foundation \
    -I "$WORK" "$ROOT/LCOrbit/Tests/app_compatibility_tests.m" -o "$WORK/compatibility-tests"
"$WORK/compatibility-tests"
