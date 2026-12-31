#!/bin/bash
# Captures every screen of the app on an iPhone, an iPad and, where the Xcode
# has one, an iPhone Duo simulator, at the sizes the App Store accepts.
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

# Saves <base>.png. A device with two displays (iPhone Duo: outer and inner)
# refuses a plain screenshot and lists its displays instead; the primary one
# (the Duo's outer display) is then captured. The inner display is off while
# the simulator is folded, and simctl has no command to unfold it, so it
# would only come out black. Inner-display shots have to be taken by hand in
# Xcode's Device Hub.
shoot() {
  local udid="$1" base="$2" out
  if out="$(xcrun simctl io "$udid" screenshot "$base.png" 2>&1)"; then
    return 0
  fi
  local display
  display="$(sed -n 's/.*--display=\([0-9][0-9]*\) .*(primary).*/\1/p' <<<"$out" | head -1)"
  if [ -z "$display" ]; then
    echo "$out" >&2
    return 1
  fi
  xcrun simctl io "$udid" screenshot --display="$display" "$base.png" >/dev/null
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
    shoot "$udid" "$OUT/$label-$screen"
    xcrun simctl terminate "$udid" "$BUNDLE_ID" || true
    wait=4
  done

  xcrun simctl shutdown "$udid"
  xcrun simctl delete "$udid"
}

# These sizes are the ones App Store Connect asks for: an iPhone with Dynamic
# Island (medium display) and a 13-inch iPad. See ios/AppStore.md.
capture iphone "$(pick_device "iPhone 17" "iPhone 18 Pro" "iPhone 16")"
capture ipad "$(pick_device "iPad Pro 13-inch (M5)" "iPad Pro 13-inch (M4)" "iPad Air 13-inch (M4)" "iPad Air 13-inch (M3)")"

# Required from April 2027 for builds made with the iOS 27.1 SDK or later.
# Only the outer display (1398x2034) is captured; see shoot().
if duo="$(pick_device "iPhone Duo" 2>/dev/null)"; then
  capture duo "$duo"
else
  echo "== duo: no iPhone Duo simulator on this Xcode, skipped"
fi

ls -l "$OUT"
