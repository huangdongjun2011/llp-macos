#!/usr/bin/env bash
# Extracted from .github/workflows/sign.yml
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../common/app-bundle.sh"
fail() { echo "::error::$*"; exit 1; }
app="$APP_PATH"
validate_app_executable "$app" "Before Developer ID signing"
entitlements_args=()
if [[ -n "$ENTITLEMENTS_BASE64" ]]; then
  printf '%s' "$ENTITLEMENTS_BASE64" | base64 --decode > "$ENTITLEMENTS_FILE" || fail "APPLE_SIGNING_ENTITLEMENTS_BASE64 is not valid base64."
  chmod 600 "$ENTITLEMENTS_FILE"
  plutil -lint "$ENTITLEMENTS_FILE" >/dev/null || fail "Configured signing entitlements are not a valid plist."
  entitlements_args=(--entitlements "$ENTITLEMENTS_FILE")
  echo "Using configured application entitlements."
else
  echo "No extra entitlements configured; signing with the app's default entitlement set."
fi
codesign --force --deep --options runtime --timestamp "${entitlements_args[@]}" --sign "$SIGNING_IDENTITY" "$app" || fail "Developer ID code signing failed."
codesign --verify --deep --strict --verbose=2 "$app" || fail "codesign verification failed for signed app."
details="$(codesign -dv --verbose=4 "$app" 2>&1)" || fail "Could not inspect the signed app signature."
grep -F "Authority=$SIGNING_IDENTITY_NAME" <<< "$details" >/dev/null || fail "Signed app does not report the expected Developer ID Application authority."
grep -F "TeamIdentifier=$TEAM_ID" <<< "$details" >/dev/null || fail "Signed app team ID does not match APPLE_TEAM_ID."
mkdir -p "$ARTIFACT_DIR"
ditto -c -k --sequesterRsrc --keepParent "$app" "$ARTIFACT_DIR/LLP-${VERSION}-${BUILD_NUMBER}-signed.zip" || fail "Could not package the signed app."
python3 - "$ARTIFACT_DIR/sign-metadata.json" <<'PY'
import json, os, sys
version = os.environ['VERSION']
build_number = os.environ['BUILD_NUMBER']
data = {
    'source_build_run_id': os.environ['BUILD_RUN_ID'],
    'build_artifact': os.environ['BUILD_ARTIFACT'],
    'commit_sha': os.environ['COMMIT_SHA'],
    'version': version,
    'build_number': build_number,
    'sign_run_id': os.environ['GITHUB_RUN_ID'],
    'artifact_name': f'llp-signed-{version}-{build_number}',
    'repository': os.environ['GITHUB_REPOSITORY'],
    'identity': os.environ['SIGNING_IDENTITY_NAME'],
    'team_id': os.environ['TEAM_ID'],
}
with open(sys.argv[1], 'w', encoding='utf-8') as file:
    json.dump(data, file, indent=2)
    file.write('\n')
PY
echo "Signed and verified LLP $VERSION (build $BUILD_NUMBER) from commit $COMMIT_SHA."
echo "Source Build Run ID: $BUILD_RUN_ID; Sign Run ID: $GITHUB_RUN_ID"

