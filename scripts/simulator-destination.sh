#!/usr/bin/env bash
# Prints an xcodebuild destination for an available iPhone simulator on the newest
# installed iOS runtime, e.g. "platform=iOS Simulator,id=<UDID>".
#
# Simulator names and runtimes differ between machines and CI images, so the Makefile
# uses this instead of a hard-coded device name. Override with DESTINATION=... instead.
set -euo pipefail

devices_json="$(xcrun simctl list devices available --json)"

destination="$(
  jq -r '
    .devices
    | to_entries
    # Plain runtimes only, e.g. "...SimRuntime.iOS-27-2". Skip device-specific
    # variants such as "...SimRuntime.iOS-27-2-iPhone19-4" found on CI images.
    | map(select(.key | test("^com\\.apple\\.CoreSimulator\\.SimRuntime\\.iOS-[0-9]+(-[0-9]+)*$")))
    | map(.version = (.key | ltrimstr("com.apple.CoreSimulator.SimRuntime.iOS-")
                           | split("-") | map(tonumber)))
    | sort_by(.version)
    | reverse
    | map(.value[] | select(.name | startswith("iPhone")))
    | first
    | if . == null then empty else "platform=iOS Simulator,id=\(.udid)" end
  ' <<<"$devices_json"
)"

if [[ -z "$destination" ]]; then
  echo "error: no available iPhone simulator found; install one with" \
    "'xcodebuild -downloadPlatform iOS'" >&2
  exit 1
fi

echo "$destination"
