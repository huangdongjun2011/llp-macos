#!/usr/bin/env bash
# Finalize an Accepted submission and prepare the Package-compatible artifact.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../common/app-bundle.sh"
fail() { echo "::error::$*"; exit 1; }
[[ "${SUBMISSION_ID:-}" =~ ^[A-Za-z0-9-]+$ ]] || fail "Accepted Apple submission_id is missing or invalid; refusing to staple."
[[ "${NOTARY_STATUS:-}" == Accepted ]] || fail "Apple status is not Accepted; refusing to staple."
[[ -d "${APP_PATH:-}" ]] || fail "Verified app path is missing before stapling."
if ! xcrun stapler validate "$APP_PATH" >/dev/null 2>&1; then
  xcrun stapler staple "$APP_PATH" || fail "Apple accepted notarization, but stapling the ticket to LLP.app failed."
fi
xcrun stapler validate "$APP_PATH" || fail "Stapled notarization ticket validation failed."
codesign --verify --deep --strict --verbose=2 "$APP_PATH" || fail "App signature verification failed after stapling."
spctl --assess --type execute --verbose=2 "$APP_PATH" || fail "Gatekeeper assessment failed after stapling."
validate_app_executable "$APP_PATH" "Stapled notarized app"
mkdir -p "$ARTIFACT_DIR"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ARTIFACT_DIR/LLP-notarized.zip" ||
  fail "Could not create the notarized app ZIP."
python3 - "$ARTIFACT_DIR/notarize-metadata.json" <<'PY'
import json, os, sys
data = {
    'commit_sha': os.environ['COMMIT_SHA'],
    'version': os.environ['VERSION'],
    'build_number': os.environ['BUILD_NUMBER'],
    'build_run_id': os.environ['SOURCE_BUILD_RUN_ID'],
    'sign_run_id': os.environ['SIGN_RUN_ID'],
    'notarize_run_id': os.environ['GITHUB_RUN_ID'],
    'notarize_finalize_run_id': os.environ['GITHUB_RUN_ID'],
    'notarize_submit_run_id': os.environ['NOTARIZE_SUBMIT_RUN_ID'],
    'notary_submission_id': os.environ['SUBMISSION_ID'],
    'notary_status': os.environ['NOTARY_STATUS'],
    'submitted_at': os.environ['SUBMITTED_AT'],
    'repository': os.environ['GITHUB_REPOSITORY'],
    'workflow': 'notarize-finalize',
    'identity': os.environ['IDENTITY'],
    'team_id': os.environ['TEAM_ID'],
    'notarized': True,
    'stapled': True,
}
with open(sys.argv[1], 'w', encoding='utf-8') as file:
    json.dump(data, file, indent=2)
    file.write('\n')
PY
echo "Apple accepted and stapled LLP $VERSION (build $BUILD_NUMBER), commit $COMMIT_SHA."

