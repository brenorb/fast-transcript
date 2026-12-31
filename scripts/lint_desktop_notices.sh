#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/run_swift_lint.sh scripts/lint_desktop_notices.swift desktop/Sources/FastTranscriptApp/*.swift
