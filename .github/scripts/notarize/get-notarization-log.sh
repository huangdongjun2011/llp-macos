#!/usr/bin/env bash
set -euo pipefail
fail() { echo "::error::$*" >&2; exit 1; }
[[ "${SUBMISSION_ID:-}" =~ ^[A-Za-z0-9-]+$ ]] || fail "submission_id is missing or invalid."
[[ "${NOTARY_PROFILE:-}" =~ ^[A-Za-z0-9._-]+$ ]] || fail "NOTARY_PROFILE is missing or invalid."
[[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]] || fail "Finalize workspace is missing."
if xcrun notarytool log "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" --output-format json > "$WORK_DIR/notary-log.json" 2> "$WORK_DIR/notary-log.stderr"; then
  echo "Apple notarization log for $SUBMISSION_ID:"
  cat "$WORK_DIR/notary-log.json"
else
  echo "::error::Could not retrieve Apple notarization log for $SUBMISSION_ID." >&2
  cat "$WORK_DIR/notary-log.stderr" >&2 || true
  exit 1
fi
