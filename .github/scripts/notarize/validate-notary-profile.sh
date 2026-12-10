#!/usr/bin/env bash
set -euo pipefail
fail() { echo "::error::$*" >&2; exit 1; }
[[ "${NOTARY_PROFILE:-}" =~ ^[A-Za-z0-9._-]+$ ]] || fail "NOTARY_PROFILE must name a local Keychain profile."
[[ -n "${APPLE_NOTARY_PROFILE:-}" && "$NOTARY_PROFILE" == "$APPLE_NOTARY_PROFILE" ]] || fail "Requested profile does not match the runner's configured APPLE_NOTARY_PROFILE."
[[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]] || fail "Notarization workspace is missing."
if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" --output-format json > "$WORK_DIR/notary-history.json" 2> "$WORK_DIR/notary-auth.stderr"; then
  echo "::error::Could not validate local notarization profile '$NOTARY_PROFILE'. Check the runner user's Keychain profile." >&2
  cat "$WORK_DIR/notary-auth.stderr" >&2 || true
  exit 1
fi
echo "Validated local Keychain Notary Profile '$NOTARY_PROFILE'."
