#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Use SwiftSyntax from the selected Xcode toolchain without fetching packages.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
host="$(dirname "$(xcrun --find swiftc)")/../lib/swift/host"
xcrun swift -I "$host" -L "$host" -Xlinker -rpath -Xlinker "$host" \
    scripts/lint_desktop_notices.swift desktop/Sources/FastTranscriptApp/*.swift
