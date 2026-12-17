#!/usr/bin/env bash
# Extracted from .github/workflows/verify-release.yml
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../common/release-api.sh"
source "$(dirname "${BASH_SOURCE[0]}")/../common/installer-dmg.sh"
fail() {
  echo "::error::$*"
  echo "| Failure | $* |" >> "$GITHUB_STEP_SUMMARY"
  exit 1
}
check() { echo "| $1 | PASS |" >> "$GITHUB_STEP_SUMMARY"; echo "$1: PASS"; }
mkdir -p "$RELEASE_DIR"
echo "## LLP Release Verification" >> "$GITHUB_STEP_SUMMARY"
echo "" >> "$GITHUB_STEP_SUMMARY"
echo "| Check | Result |" >> "$GITHUB_STEP_SUMMARY"
echo "|---|---|" >> "$GITHUB_STEP_SUMMARY"
[[ -d "$PACKAGE_DIR" ]] || fail "Package artifact was not downloaded from Run ID $PACKAGE_RUN_ID."
metadata_files=()
while IFS= read -r -d '' file; do metadata_files+=("$file"); done < <(find "$PACKAGE_DIR" -type f -name package-metadata.json -print0)
[[ ${#metadata_files[@]} -eq 1 ]] || fail "Expected exactly one package-metadata.json; found ${#metadata_files[@]}."
metadata="${metadata_files[0]}"
python3 - "$metadata" "$PACKAGE_RUN_ID" "$EXPECTED_REPOSITORY" <<'PY'
import json, re, sys
path, run_id, repository = sys.argv[1:]
with open(path, encoding='utf-8') as file:
    data = json.load(file)
errors = []
if str(data.get('package_run_id', '')) != run_id: errors.append('package_run_id mismatch')
if data.get('repository') != repository or data.get('workflow') != 'package': errors.append('Package artifact provenance mismatch')
if not re.fullmatch(r'[0-9a-f]{40}', str(data.get('commit_sha', ''))): errors.append('invalid Commit SHA')
if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.-]+)?', str(data.get('version', ''))): errors.append('invalid Version')
if not str(data.get('build_number', '')).isdigit(): errors.append('invalid Build Number')
if any(data.get(key) is not True for key in ('signed', 'notarized', 'stapled')): errors.append('package not marked signed, notarized and stapled')
if not re.fullmatch(r'[0-9a-f]{64}', str(data.get('sha256', ''))): errors.append('invalid package SHA-256')
package = data.get('package', '')
if data.get('package_format') != 'dmg' or package != f"LLP-{data.get('version')}.dmg": errors.append('unexpected installer filename or format; expected a DMG')
for key in ('build_run_id', 'sign_run_id', 'notarize_run_id'):
    if not str(data.get(key, '')).isdigit(): errors.append(f'missing {key}')
if errors:
    print('::error::' + '; '.join(errors), file=sys.stderr)
    sys.exit(1)
with open(path + '.outputs', 'w', encoding='utf-8') as out:
    for key in ('commit_sha', 'version', 'build_number', 'build_run_id', 'sign_run_id', 'notarize_run_id', 'package_run_id', 'package', 'sha256'):
        out.write(f'{key}={data[key]}\n')
PY
if [[ $? -ne 0 ]]; then fail "Package metadata is incomplete, malformed, or does not match the specified Package Run."; fi
while IFS='=' read -r key value; do echo "$key=$value" >> "$GITHUB_OUTPUT"; done < "$metadata.outputs"
COMMIT_SHA="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["commit_sha"])' "$metadata")"
VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$metadata")"
BUILD_NUMBER="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["build_number"])' "$metadata")"
PACKAGE_NAME="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["package"])' "$metadata")"
EXPECTED_SHA="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sha256"])' "$metadata")"
{
  echo "commit_sha=$COMMIT_SHA"
  echo "version=$VERSION"
  echo "build_number=$BUILD_NUMBER"
  echo "package_sha256=$EXPECTED_SHA"
} >> "$GITHUB_OUTPUT"
TAG="v$VERSION"
check "Package metadata from Run ID $PACKAGE_RUN_ID"

release_json="$RUNNER_TEMP/verify-release-${GITHUB_RUN_ID}.json"
find_release "$TAG" > "$release_json" || fail "Could not query GitHub Releases for $TAG."
[[ "$(cat "$release_json")" != null ]] || fail "GitHub Release $TAG was not found."
RELEASE_URL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("html_url", ""))' "$release_json")"
RELEASE_DRAFT="$(python3 -c 'import json,sys; print(str(json.load(open(sys.argv[1])).get("draft", False)).lower())' "$release_json")"
RELEASE_TAG="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("tag_name", ""))' "$release_json")"
[[ "$RELEASE_TAG" == "$TAG" ]] || fail "Release tag mismatch: expected $TAG, got $RELEASE_TAG."
{
  echo "release_url=$RELEASE_URL"
  echo "release_tag=$TAG"
  echo "draft=$RELEASE_DRAFT"
} >> "$GITHUB_OUTPUT"
check "Release exists: $RELEASE_URL"

actual_tag_commit="$(release_tag_commit "$TAG")" || fail "Could not resolve Release tag $TAG to a commit."
[[ "$actual_tag_commit" == "$COMMIT_SHA" ]] || fail "Tag $TAG points to $actual_tag_commit, expected package commit $COMMIT_SHA."
check "Tag $TAG points to expected Commit SHA $COMMIT_SHA"

installer_assets "$release_json" "$PACKAGE_NAME" > "$RELEASE_DIR/assets.json" ||
  fail "Release must contain exactly the uploaded DMG installer and checksum assets."
check "Release contains $PACKAGE_NAME and $PACKAGE_NAME.sha256"

download_release_asset "$release_json" "$PACKAGE_NAME" "$RELEASE_DIR/$PACKAGE_NAME" || fail "Could not download the Release installer."
download_release_asset "$release_json" "$PACKAGE_NAME.sha256" "$RELEASE_DIR/$PACKAGE_NAME.sha256" || fail "Could not download the Release checksum."
[[ -s "$RELEASE_DIR/$PACKAGE_NAME" ]] || fail "Downloaded Release installer is empty or missing."
published_sha="$(shasum -a 256 "$RELEASE_DIR/$PACKAGE_NAME" | awk '{print $1}')"
[[ "$published_sha" == "$EXPECTED_SHA" ]] || fail "Published DMG SHA-256 $published_sha does not match Package metadata $EXPECTED_SHA."
sidecar_sha="$(awk 'NR==1 {print $1}' "$RELEASE_DIR/$PACKAGE_NAME.sha256")"
[[ "$sidecar_sha" == "$EXPECTED_SHA" ]] || fail "Published SHA-256 sidecar does not match Package metadata."
check "Downloaded Release DMG SHA-256 matches metadata: $published_sha"
check "Published SHA-256 sidecar matches metadata"

verify_released_app() {
  local app="$1" app_version app_build signature signer team
  check "LLP main executable has execute permission"
  app_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null)" || fail "Published app Info.plist has no CFBundleShortVersionString."
  app_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist" 2>/dev/null)" || fail "Published app Info.plist has no CFBundleVersion."
  [[ "$app_version" == "$VERSION" ]] || fail "App version $app_version does not match package metadata $VERSION."
  [[ "$app_build" == "$BUILD_NUMBER" ]] || fail "App build number $app_build does not match package metadata $BUILD_NUMBER."
  check "App version and Build Number match metadata ($app_version / $app_build)"

  verify_installer_signature "$app" || fail "Published app signature or stapled ticket verification failed."
  signature="$(codesign -dv --verbose=4 "$app" 2>&1)" || fail "Could not inspect published app signature."
  signer="$(printf '%s\n' "$signature" | sed -n 's/^Authority=//p' | sed -n '1p')"
  team="$(printf '%s\n' "$signature" | sed -n 's/^TeamIdentifier=//p' | sed -n '1p')"
  [[ "$signer" == "Developer ID Application:"* ]] || fail "Published app is not signed with a Developer ID Application certificate."
  [[ -n "$team" && "$team" != "not set" ]] || fail "Published app signature has no TeamIdentifier."
  check "codesign Developer ID signature valid ($signer; Team $team)"
  spctl --assess --type execute --verbose=4 "$app" || fail "Gatekeeper spctl assessment failed for published app."
  check "spctl Gatekeeper assessment accepted"
  check "Apple stapler ticket validates"
}
with_installer_app "$RELEASE_DIR/$PACKAGE_NAME" verify_released_app ||
  fail "Could not verify the downloaded release DMG."

# Record the exact Release and asset IDs inspected by this workflow attempt.
sidecar_digest="$(shasum -a 256 "$RELEASE_DIR/$PACKAGE_NAME.sha256" | awk '{print $1}')" ||
  fail "Could not hash the verified checksum asset."
jq -n --arg repository "$GH_REPO" --arg task_id "$TASK_ID" \
  --arg package_run_id "$PACKAGE_RUN_ID" --arg release_run_id "$RELEASE_RUN_ID" \
  --arg verify_release_run_id "$GITHUB_RUN_ID" --arg run_attempt "$GITHUB_RUN_ATTEMPT" \
  --arg version "$VERSION" --arg tag "$TAG" --arg commit_sha "$COMMIT_SHA" \
  --arg package_sha256 "$published_sha" --arg sidecar_sha256 "$sidecar_digest" \
  --slurpfile release "$release_json" --slurpfile assets "$RELEASE_DIR/assets.json" \
  '{repository: $repository, task_id: $task_id, package_run_id: $package_run_id,
    release_run_id: $release_run_id, verify_release_run_id: $verify_release_run_id,
    run_attempt: $run_attempt, version: $version, tag: $tag, commit_sha: $commit_sha,
    release_id: $release[0].id, assets: $assets[0],
    package_sha256: $package_sha256, sidecar_sha256: $sidecar_sha256}' \
  > "$RELEASE_DIR/verified-release.json" || fail "Could not write the Release verification record."


{
  echo "package_sha256=$published_sha"
} >> "$GITHUB_OUTPUT"
echo "Release URL: $RELEASE_URL"
echo "Release status: $([[ "$RELEASE_DRAFT" == true ]] && echo Draft || echo Published)"
echo "Tag: $TAG"
echo "Commit SHA: $COMMIT_SHA"
echo "Version: $VERSION"
echo "Build Number: $BUILD_NUMBER"
echo "SHA-256: $published_sha"

