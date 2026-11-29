#!/usr/bin/env bash
# Answers the running Mac debug app's pending pairing request: allow (default) or reject.
# Also: list:<absolute json path> writes the paired devices; unpair:<deviceID> removes one.
# Debug builds only (see Apps/macOS/App/DebugScreenCapture.swift).
set -euo pipefail
/usr/bin/swift - "${1:-allow}" <<'SWIFT'
import Foundation
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("org.typecarrier.debug.pairing"),
    object: CommandLine.arguments[1],
    userInfo: nil,
    deliverImmediately: true
)
SWIFT
