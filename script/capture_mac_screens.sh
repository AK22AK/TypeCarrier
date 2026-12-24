#!/usr/bin/env bash
# Saves PNGs of the running Mac debug app's windows, one per page, into the given folder.
# Debug builds only (see Apps/macOS/App/DebugScreenCapture.swift); needs no Screen Recording
# permission because the app reads its own windows.
#
# Usage: script/capture_mac_screens.sh <output dir> [page ...]
#   pages: main connections general diagnostics about pairing (default: all)
set -euo pipefail

OUT="${1:?output directory}"
shift || true
PAGES=("$@")
[ ${#PAGES[@]} -eq 0 ] && PAGES=(main connections general diagnostics about pairing)
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

for page in "${PAGES[@]}"; do
  /usr/bin/swift - "$page|$OUT/mac-$page.png" <<'SWIFT'
import Foundation
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("org.typecarrier.debug.capture"),
    object: CommandLine.arguments[1],
    userInfo: nil,
    deliverImmediately: true
)
SWIFT
  sleep 2
  [ -f "$OUT/mac-$page.png" ] && echo "Saved $OUT/mac-$page.png" || echo "No image for $page (is the debug app running?)"
done
