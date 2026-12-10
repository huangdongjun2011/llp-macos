#!/usr/bin/env bash
set -euo pipefail
fail() { echo "::error::$*" >&2; exit 1; }
[[ "${SUBMISSION_ID:-}" =~ ^[A-Za-z0-9-]+$ ]] || fail "submission_id is missing or invalid."
[[ "${NOTARY_PROFILE:-}" =~ ^[A-Za-z0-9._-]+$ ]] || fail "NOTARY_PROFILE is missing or invalid."
[[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]] || fail "Finalize workspace is missing."
if ! xcrun notarytool info "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" --output-format json > "$WORK_DIR/notary-info.json" 2> "$WORK_DIR/notary-info.stderr"; then
  echo "::error::Could not query Apple notarization status for submission $SUBMISSION_ID." >&2
  cat "$WORK_DIR/notary-info.stderr" >&2 || true
  exit 1
fi
status="$(python3 - "$WORK_DIR/notary-info.json" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1], encoding='utf-8'))
except Exception as exc:
    raise SystemExit(f'::error::Apple returned invalid status JSON: {exc}')
status = data.get('status')
if not isinstance(status, str) or not status.strip():
    raise SystemExit('::error::Apple status response has no status field.')
print(status)
PY
)" || fail "Could not parse Apple notarization status."
echo "status=$status" >> "$GITHUB_OUTPUT"
echo "Apple notarization status: $status"
