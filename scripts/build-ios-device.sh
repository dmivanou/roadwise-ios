#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ROADWISE_DEVICE_UDID:?Set the connected iPhone UDID}"
: "${ROADWISE_APPLE_TEAM_ID:?Set the Apple development team ID}"
xcodebuild -project native/Roadwise/Roadwise.xcodeproj -scheme Roadwise \
  -configuration Release -destination "id=$ROADWISE_DEVICE_UDID" \
  -derivedDataPath "${ROADWISE_DEVICE_BUILD_DIR:-/private/tmp/roadwise-device-build}" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  "DEVELOPMENT_TEAM=$ROADWISE_APPLE_TEAM_ID" CODE_SIGN_STYLE=Automatic \
  'CODE_SIGN_IDENTITY=Apple Development' build
