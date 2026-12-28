#!/bin/bash
# Run after desktop.sh. Exercise the same command and Swift decoder as Workspace.
set -euo pipefail
cd "$(dirname "$0")"
helpers="$PWD/../target/desktop/Fast Transcript Blood.app/Contents/Helpers"
client=../desktop/Sources/FastTranscriptClient
mkdir -p build
swiftc "$client"/{TranscriptStream,MeetingStream,JSONLines,ReadingChanges}.swift \
    verify_desktop.swift -o build/verify_desktop
export FSCRIPT_CONFIG_FILE="$PWD/build/unused-test-settings.json"
"$helpers/fscript" --stream --json --output "$PWD/build/desktop.json" -- ../tests/fixtures/jfk.wav \
    | build/verify_desktop build/desktop.json
"$helpers/fscript" export build/desktop.json --format srt --stdout > build/desktop.srt
"$helpers/fscript-platform" export build/desktop.json --format json --stdout >/dev/null
grep -q 'fellow Americans' build/desktop.srt
