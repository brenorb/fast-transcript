#!/bin/bash
# Local development only. Build the existing signed Swift UI and its platform
# services first, then install the Blood CLI as the app's transcription entry.
set -euo pipefail
cd "$(dirname "$0")"
# SwiftUI macros ship with full Xcode on the macOS 27 SDK.
if [[ -z ${DEVELOPER_DIR:-} && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
app="$PWD/../target/desktop/Fast Transcript Blood.app"
if [[ ${1:-} != --use-built-app ]]; then
    ../scripts/build_macos_app.sh --sign-identity - --output "$app"
fi
./build.sh
./build-tinyasr.sh
./build-metal.sh
helpers="$app/Contents/Helpers"
resources="$app/Contents/Resources"
if [[ ! -e "$helpers/fscript-platform" ]]; then
    mv "$helpers/fscript" "$helpers/fscript-platform"
fi
mkdir -p "$helpers/lib"
cp build/fscript-tinyasr build/fscript-metal build/install-model.sh "$helpers/"
cp build/tinyasr-LICENSE build/whisper-LICENSE build/whisper-THIRD_PARTY.md "$resources/"
cp build/fscript build/model.sh build/python_worker.py build/ultra_lanes.py build/ultra.metal "$helpers/"
cp build/lib/libultra.dylib build/lib/libonnxruntime.1.24.2.dylib "$helpers/lib/"
cp build/onnxruntime-osx-arm64-1.24.2/LICENSE "$resources/ONNXRuntime-LICENSE.txt"
cp build/onnxruntime-osx-arm64-1.24.2/ThirdPartyNotices.txt "$resources/ONNXRuntime-NOTICE.txt"
/usr/libexec/PlistBuddy -c 'Set :LSMinimumSystemVersion 15.0' "$app/Contents/Info.plist"
codesign --force --sign - "$helpers/lib/libonnxruntime.1.24.2.dylib"
codesign --force --sign - "$helpers/lib/libultra.dylib"
codesign --force --sign - "$helpers/fscript"
codesign --force --sign - "$helpers/fscript-tinyasr"
codesign --force --sign - "$helpers/fscript-metal"
codesign --force --sign - "$helpers/install-model.sh"
codesign --force --sign - "$helpers/model.sh"
codesign --force --sign - "$helpers/python_worker.py"
codesign --force --sign - "$helpers/ultra_lanes.py"
codesign --force --sign - "$helpers/ultra.metal"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
"$helpers/fscript" --version
"$helpers/fscript" models --json >/dev/null
"$helpers/fscript" agents --json >/dev/null
echo "$app"
