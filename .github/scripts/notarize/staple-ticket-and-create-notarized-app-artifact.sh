#!/usr/bin/env bash
# Extracted from .github/workflows/notarize.yml
set -euo pipefail
fail() { echo "::error::$*"; exit 1; }
[[ "${SUBMISSION_ID:-}" =~ ^[A-Za-z0-9-]+$ ]] || fail "Accepted Apple submission_id is missing or invalid; refusing to staple."
[[ -d "${APP_PATH:-}" ]] || fail "Verified app path is missing before stapling."
xcrun stapler staple "$APP_PATH" || fail "Apple accepted notarization, but stapling the ticket to LLP.app failed."
xcrun stapler validate "$APP_PATH" || fail "Stapled notarization ticket validation failed."
codesign --verify --deep --strict --verbose=2 "$APP_PATH" || fail "App signature verification failed after stapling."
spctl --assess --type execute --verbose=2 "$APP_PATH" || fail "Gatekeeper assessment failed after stapling."
mkdir -p "$ARTIFACT_DIR/LLP-notarized"
ditto "$APP_PATH" "$ARTIFACT_DIR/LLP-notarized/LLP.app" || fail "Could not stage notarized app artifact."
python3 - "$ARTIFACT_DIR/notarize-metadata.json" <<'PY'
import json, os, sys
data = {
    'commit_sha': os.environ['COMMIT_SHA'],
    'version': os.environ['VERSION'],
    'build_number': os.environ['BUILD_NUMBER'],
    'build_run_id': os.environ['SOURCE_BUILD_RUN_ID'],
    'sign_run_id': os.environ['SIGN_RUN_ID'],
    'notarize_run_id': os.environ['GITHUB_RUN_ID'],
    'notary_submission_id': os.environ['SUBMISSION_ID'],
    'repository': os.environ['GITHUB_REPOSITORY'],
    'workflow': 'notarize',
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

