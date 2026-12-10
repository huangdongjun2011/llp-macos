#!/usr/bin/env bash
# Submit without waiting for Apple's review and persist immutable source metadata.
set -euo pipefail
fail() { echo "::error::$*"; exit 1; }
[[ "${NOTARY_PROFILE:-}" =~ ^[A-Za-z0-9._-]+$ ]] || fail "NOTARY_PROFILE must name a local Keychain profile."
[[ -d "${WORK_DIR:-}" && -n "${APP_PATH:-}" && -d "$APP_PATH" ]] || fail "Notarization workspace or verified app path is missing."
[[ -d "${ARTIFACT_DIR:-}" ]] || fail "Submission artifact directory is missing."
submission_zip="$WORK_DIR/LLP-notarization-${GITHUB_RUN_ID}.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$submission_zip" || fail "Could not create temporary ZIP for Apple notarization."
zip_sha256="$(shasum -a 256 "$submission_zip" | awk '{print $1}')"
set +e
if xcrun notarytool submit "$submission_zip" --keychain-profile "$NOTARY_PROFILE" --output-format json > "$WORK_DIR/notary-result.json" 2> "$WORK_DIR/notary-submit.stderr"; then
  submit_status=0
else
  submit_status=$?
fi
set -e
submission_id="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("id", ""))' "$WORK_DIR/notary-result.json" 2>/dev/null || true)"
status="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("status", ""))' "$WORK_DIR/notary-result.json" 2>/dev/null || true)"
if [[ -n "$submission_id" ]]; then echo "submission_id=$submission_id" >> "$GITHUB_OUTPUT"; fi
if [[ "$submit_status" -ne 0 || ! "$submission_id" =~ ^[A-Za-z0-9-]+$ ]]; then
  if [[ "$submit_status" -ne 0 ]]; then
    if grep -Eiq 'network|timed out|connection|could not connect|offline' "$WORK_DIR/notary-submit.stderr"; then
      echo "::error::Apple notarization submission failed because of a network error (exit=$submit_status)."
    elif grep -Eiq 'auth|credential|profile|unauthorized|not authorized' "$WORK_DIR/notary-submit.stderr"; then
      echo "::error::Apple notarization authentication failed for Keychain profile '$NOTARY_PROFILE'."
    else
      echo "::error::Apple notarization submission command failed (exit=$submit_status)."
    fi
  else
    echo "::error::Apple rejected notarization or returned a non-Accepted status '$status'."
  fi
  echo "Submission ID: ${submission_id:-unavailable}."
  if [[ -n "$submission_id" ]]; then
    xcrun notarytool log "$submission_id" --keychain-profile "$NOTARY_PROFILE" --output-format json > "$WORK_DIR/notary-log.json" 2> "$WORK_DIR/notary-log.stderr" || true
    if [[ -s "$WORK_DIR/notary-log.json" ]]; then
      echo "Apple notarization log follows:"
      cat "$WORK_DIR/notary-log.json"
    else
      echo "Apple notarization log could not be retrieved."
      sed -E 's/(authorization|password|secret|token)[^[:space:]]*/[REDACTED]/Ig' "$WORK_DIR/notary-submit.stderr" >&2 || true
    fi
  else
    : > "$WORK_DIR/notary-log.json"
    if grep -Eiq 'network|timed out|connection|could not connect|offline' "$WORK_DIR/notary-submit.stderr"; then
      echo "Apple notarization could not provide a submission ID because the request failed before reaching Apple." >&2
    fi
    sed -E 's/(authorization|password|secret|token)[^[:space:]]*/[REDACTED]/Ig' "$WORK_DIR/notary-submit.stderr" >&2 || true
  fi
  exit 1
fi
export SUBMISSION_ID="$submission_id" SOURCE_ZIP_SHA256="$zip_sha256"
python3 - "$ARTIFACT_DIR/notary-submission.json" <<'PY'
import json, os, sys
data = {
    'submission_id': os.environ['SUBMISSION_ID'],
    'sign_run_id': os.environ['SIGN_RUN_ID'],
    'notarize_submit_run_id': os.environ['GITHUB_RUN_ID'],
    'build_run_id': os.environ['SOURCE_BUILD_RUN_ID'],
    'commit_sha': os.environ['COMMIT_SHA'],
    'version': os.environ['VERSION'],
    'build_number': os.environ['BUILD_NUMBER'],
    'identity': os.environ['IDENTITY'],
    'team_id': os.environ['TEAM_ID'],
    'repository': os.environ['GITHUB_REPOSITORY'],
    'workflow': 'notarize-submit',
    'submitted_at': __import__('datetime').datetime.now(__import__('datetime').timezone.utc).isoformat(),
    'source_zip_sha256': os.environ['SOURCE_ZIP_SHA256'],
    'notarized': False,
    'stapled': False,
}
with open(sys.argv[1], 'w', encoding='utf-8') as file:
    json.dump(data, file, indent=2)
    file.write('\n')
PY
echo "Apple received notarization submission $submission_id. Review may still be in progress."

