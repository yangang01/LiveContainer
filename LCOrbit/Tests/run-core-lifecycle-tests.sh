#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/orbit-core-lifecycle.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
python3 - "$ROOT" "$WORK/core.inc" <<'PY'
from pathlib import Path
import sys
source=(Path(sys.argv[1])/'LCOrbit/Core/LCOrbitCore.m').read_text()
parts=[]
for method in ['- (void)synchronizeModuleStates {','- (BOOL)registerModule:', '- (BOOL)isModuleEnabled:', '- (void)setModule:', '- (void)notifyModules:', '- (void)refreshHostMultitasking {']:
    if method in source:
        start=source.index(method)
        parts.append(source[start:source.index('\n}',start)+2])
Path(sys.argv[2]).write_text('\n'.join(parts))
multitask=(Path(sys.argv[1])/'LCOrbit/Core/LCOrbitMultitask.m').read_text()
start=multitask.index('+ (BOOL)isEnabled {')
Path(sys.argv[2]).with_name('multitask-enabled.inc').write_text(multitask[start:multitask.index('\n}',start)+2])

PY
xcrun --sdk macosx clang -fobjc-arc -Wall -Wextra -Werror -Wno-unused-parameter \
    -framework Foundation -I "$WORK" "$ROOT/LCOrbit/Tests/core_lifecycle_tests.m" -o "$WORK/core-tests"
"$WORK/core-tests"
