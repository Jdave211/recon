#!/bin/bash
# Build and open Recon on an installed iPhone simulator. Never erases app data.
set -euo pipefail
repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_dir"
device_id=""
app_arguments=()

usage() {
  cat <<'EOF'
Usage: ./scripts/run_simulator.sh [--device UDID] [--demo] [-- APP_ARGUMENTS...]

  --device UDID  Use an installed simulator; otherwise prefer a booted iPhone.
  --demo         Seed a fictional profile/progress and open the main app (Debug).
  --             Forward remaining arguments to the app, e.g. -reconSamplePlans.

Requires full Xcode, an installed iPhone simulator runtime, and Python 3.
RECON_DERIVED_DATA overrides the build directory (default: ./DerivedData).
Demo records persist. Use a separate simulator and do not sign in with real data.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      device_id="$2"; shift 2 ;;
    --demo)
      app_arguments+=(-reconSeedProfile -reconSeedProgress -reconMain); shift ;;
    --)
      shift; app_arguments+=("$@"); break ;;
    --help|-h)
      usage; exit 0 ;;
    *)
      echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$device_id" ]]; then
  device_id="$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = [d for group in json.load(sys.stdin)["devices"].values() for d in group
           if d.get("isAvailable") and "iPhone" in d["name"]]
devices.sort(key=lambda d: d["state"] != "Booted")
if not devices:
    sys.exit("No iPhone simulator installed. Add an iOS runtime/device in Xcode Settings > Components and Window > Devices and Simulators.")
print(devices[0]["udid"])
')"
fi

device_state="$(xcrun simctl list devices available --json | python3 -c '
import json, sys
device = next((d for group in json.load(sys.stdin)["devices"].values() for d in group
               if d["udid"] == sys.argv[1]), None)
if device is None:
    sys.exit("Simulator not found. Run xcrun simctl list devices available for valid IDs.")
print(device["state"])
' "$device_id")"
if [[ "$device_state" != "Booted" ]]; then
  xcrun simctl boot "$device_id"
fi
open -a Simulator
xcrun simctl bootstatus "$device_id" -b

derived_data="${RECON_DERIVED_DATA:-$repo_dir/DerivedData}"
xcodebuild -quiet -project Recon.xcodeproj -scheme Recon -configuration Debug \
  -destination "platform=iOS Simulator,id=$device_id" \
  -derivedDataPath "$derived_data" CODE_SIGNING_ALLOWED=NO build
xcrun simctl install "$device_id" "$derived_data/Build/Products/Debug-iphonesimulator/Recon.app"
# macOS ships Bash 3.2, where an empty array otherwise fails under `set -u`.
xcrun simctl launch --terminate-running-process "$device_id" com.davejaga.recon ${app_arguments[@]+"${app_arguments[@]}"}
echo "Recon opened on simulator $device_id."
