#!/usr/bin/env bash
# Install the XcodeGen version pinned in Configs/xcodegen.env from its GitHub release.
#
#   script/install_xcodegen.sh [dir]   install into dir (default .build/xcodegen)
#
# Prints the bin directory to put first on PATH. In GitHub Actions it also adds it to GITHUB_PATH.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../Configs/xcodegen.env
source "$ROOT_DIR/Configs/xcodegen.env"

INSTALL_DIR="${1:-$ROOT_DIR/.build/xcodegen}"
URL="https://github.com/yonaskolb/XcodeGen/releases/download/${XCODEGEN_VERSION}/xcodegen.zip"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

echo "==> Downloading XcodeGen ${XCODEGEN_VERSION}" >&2
curl -fsSL --retry 3 -o "$work/xcodegen.zip" "$URL"

actual="$(shasum -a 256 "$work/xcodegen.zip" | awk '{print $1}')"
if [[ "$actual" != "$XCODEGEN_SHA256" ]]; then
  echo "error: xcodegen.zip SHA-256 is $actual, expected $XCODEGEN_SHA256 (Configs/xcodegen.env)." >&2
  exit 1
fi

unzip -q "$work/xcodegen.zip" -d "$work/unpacked"
# The binary finds its setting presets in ../share/xcodegen, so keep the bin and share layout.
rm -rf "$INSTALL_DIR"
mkdir -p "$(dirname "$INSTALL_DIR")"
mv "$work/unpacked/xcodegen" "$INSTALL_DIR"

"$INSTALL_DIR/bin/xcodegen" --version >&2
if [[ -n "${GITHUB_PATH:-}" ]]; then
  echo "$INSTALL_DIR/bin" >> "$GITHUB_PATH"
fi
echo "$INSTALL_DIR/bin"
