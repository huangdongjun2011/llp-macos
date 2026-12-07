#!/usr/bin/env bash
# Extracted from .github/workflows/sign.yml
set -euo pipefail
fail() { echo "::error::$*"; exit 1; }

[[ "$SIGNING_IDENTITY" == "Developer ID Application:"* ]] || fail "Configured signing identity must be a Developer ID Application identity."
identity_list="$(security find-identity -v -p codesigning)" || fail "Could not inspect signing identities in the runner user's Keychain."

identity_hash=""
matches=0
while IFS= read -r line; do
  if [[ "$line" =~ ^[[:space:]]*[0-9]+\)[[:space:]]+([[:xdigit:]]{40})[[:space:]]+\"(.*)\"$ ]]; then
    if [[ "${BASH_REMATCH[2]}" == "$SIGNING_IDENTITY" ]]; then
      identity_hash="${BASH_REMATCH[1]}"
      ((matches += 1))
    fi
  fi
done <<< "$identity_list"
[[ "$matches" -eq 1 ]] || fail "Runner Keychain must contain exactly one usable Developer ID Application identity matching APPLE_DEVELOPER_ID_APPLICATION_IDENTITY."

echo "signing_identity=$identity_hash" >> "$GITHUB_OUTPUT"
echo "Found the configured Developer ID Application identity in the runner user's Keychain."
