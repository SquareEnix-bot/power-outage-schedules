#!/usr/bin/env bash
# Ad-hoc sign the simulator build so App Groups (widget snapshot) work.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT/build/ios/iphonesimulator/Runner.app}"
APEX="$APP/PlugIns/LutskOutagesWidget.appex"
codesign --force --sign - \
  --entitlements "$ROOT/ios/LutskOutagesWidget/LutskOutagesWidget.entitlements" \
  "$APEX"
codesign --force --sign - --deep \
  --entitlements "$ROOT/ios/Runner/Runner.entitlements" \
  "$APP"
echo "Signed $APP (App Group entitlements applied)."
