#!/usr/bin/env bash
# Extracted from .github/workflows/notarize.yml
set -euo pipefail
fail() { echo "::error::$*"; exit 1; }
[[ -n "${NOTARY_PROFILE:-}" ]] || fail "NOTARY_PROFILE is required to authenticate with the runner Keychain."
[[ -d "${WORK_DIR:-}" && -n "${APP_PATH:-}" && -d "$APP_PATH" ]] || fail "Notarization workspace or verified app path is missing."
submission_zip="$WORK_DIR/LLP-notarization-${GITHUB_RUN_ID}.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$submission_zip" || fail "Could not create temporary ZIP for Apple notarization."
set +e
if xcrun notarytool submit "$submission_zip" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$WORK_DIR/notary-result.json" 2> "$WORK_DIR/notary-submit.stderr"; then
  submit_status=0
else
  submit_status=$?
fi
set -e
submission_id="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("id", ""))' "$WORK_DIR/notary-result.json" 2>/dev/null || true)"
status="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("status", ""))' "$WORK_DIR/notary-result.json" 2>/dev/null || true)"
if [[ -n "$submission_id" ]]; then echo "submission_id=$submission_id" >> "$GITHUB_OUTPUT"; fi
if [[ "$submit_status" -ne 0 || "$status" != Accepted ]]; then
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
echo "Apple notarization accepted: $submission_id"

