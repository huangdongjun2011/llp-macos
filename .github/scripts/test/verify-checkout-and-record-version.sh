#!/usr/bin/env bash
# Extracted from .github/workflows/test.yml
set -euo pipefail
fail() { echo "::error::$*"; exit 1; }
actual="$(git rev-parse HEAD)"
[[ "$actual" == "$EXPECTED_SHA" ]] || fail "Checkout SHA mismatch: requested $EXPECTED_SHA, checked out $actual."
version="$INPUT_VERSION"
if [[ -z "$version" ]]; then
  [[ -f mac/api-version ]] || fail "Missing mac/api-version; cannot identify source version."
  version="$(sed -E 's/^API //' mac/api-version | tr -d '\r\n')"
  echo "version omitted; using mac/api-version: $version"
fi
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$ ]] || fail "Invalid version '$version'."
echo "sha=$actual" >> "$GITHUB_OUTPUT"
echo "version=$version" >> "$GITHUB_OUTPUT"
echo "Testing commit: $actual"
echo "Version: $version"

