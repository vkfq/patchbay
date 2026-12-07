#!/usr/bin/env bash
# Prints the UDID of an available iPhone simulator on the newest iOS 26.x
# runtime, preferring a Pro model (ProMotion-class screen size).
set -euo pipefail

udid=$(xcrun simctl list devices available -j | jq -r '
  [ .devices | to_entries[]
    | select(.key | test("SimRuntime\\.iOS-26"))
    | .value[]
    | select(.name | startswith("iPhone")) ]
  | (map(select(.name | test("Pro"))) + .)
  | .[0].udid // empty')

if [[ -z "$udid" ]]; then
  echo "No iOS 26 iPhone simulator found. Available devices:" >&2
  xcrun simctl list devices available >&2
  exit 1
fi

echo "$udid"
