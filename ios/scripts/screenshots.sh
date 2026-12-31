#!/bin/bash
# Captures every screen of the app on an iPhone and an iPad simulator.
# Usage: screenshots.sh <path to BennettSchool.app> <output directory>
set -euo pipefail

APP="$1"
OUT="$2"
BUNDLE_ID="com.bscdecatur.portal"
SCREENS="login loginBiometric setPassword dashboard hours examGrades wsGrades changePin manager managerStudent managerReview managerActivity managerAddEntry managerEditShift managerPhotos managerAddStudent managerEditStudent managerExport managerAttention kioskLocked kioskPin kioskActions kioskSuccess kioskLockPrompt"

mkdir -p "$OUT"

# Picks the first device type this Xcode knows from a list of candidates.
pick_device() {
  local available
  available="$(xcrun simctl list devicetypes)"
  for name in "$@"; do
    if grep -qF "$name (" <<<"$available"; then
      echo "$name"
      return 0
    fi
  done
  echo "No matching simulator device type among: $*" >&2
  return 1
}

capture() {
  local label="$1" device="$2" udid
  echo "== $label: $device"
  udid="$(xcrun simctl create "screenshots-$label" "$device")"
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 || true
  xcrun simctl install "$udid" "$APP"

  local wait=12   # the first launch on a fresh simulator is slow
  for screen in $SCREENS; do
    xcrun simctl launch "$udid" "$BUNDLE_ID" -uiPreview "$screen"
    sleep "$wait"
    xcrun simctl io "$udid" screenshot "$OUT/$label-$screen.png"
    xcrun simctl terminate "$udid" "$BUNDLE_ID" || true
    wait=4
  done

  xcrun simctl shutdown "$udid"
  xcrun simctl delete "$udid"
}

capture iphone "$(pick_device "iPhone 17" "iPhone 16" "iPhone 15")"
capture ipad "$(pick_device "iPad Pro 11-inch (M5)" "iPad Pro 11-inch (M4)" "iPad Air 11-inch (M3)" "iPad Air 11-inch (M2)" "iPad (10th generation)")"

ls -l "$OUT"
