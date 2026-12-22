#!/usr/bin/env bash
# Use the same XcodeGen release and bundled presets on both Apple and Intel hosts.
# Release and archive digest: https://github.com/yonaskolb/XcodeGen/releases/tag/2.49.0
set -euo pipefail
version=2.49.0
digest=ae5598b33a19ad1e23e775d6648f97375c3529c970905f489358a21055b65e53
work="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/fitness-xcodegen.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
archive="$work/xcodegen.zip"
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --retry 3 --connect-timeout 15 --max-time 90 \
    "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip" \
    -o "$archive"
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c -
unzip -q "$archive" -d "$work"
"$work/xcodegen/bin/xcodegen" --version
"$work/xcodegen/bin/xcodegen" generate
