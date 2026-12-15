#!/usr/bin/env bash
# Extracted from .github/workflows/build.yml
set -euo pipefail
fail() { echo "::error::$*"; exit 1; }
version="$INPUT_VERSION"
if [[ -z "$version" ]]; then
  [[ -f mac/api-version ]] || fail "Missing mac/api-version; cannot determine application version."
  version="$(sed -E 's/^API //' mac/api-version | tr -d '\r\n')"
  echo "version omitted; using mac/api-version: $version"
fi
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$ ]] || fail "Invalid version '$version'; expected semantic version such as 1.2.3."
build_number="$GITHUB_RUN_NUMBER"
artifact_name="llp-macos-${version}-${build_number}"
{
  echo "sha=$SOURCE_SHA"
  echo "version=$version"
  echo "build_number=$build_number"
  echo "artifact_name=$artifact_name"
} >> "$GITHUB_OUTPUT"
echo "Version: $version"
echo "Build number: $build_number (GitHub Actions run number)"
echo "Artifact: $artifact_name"

