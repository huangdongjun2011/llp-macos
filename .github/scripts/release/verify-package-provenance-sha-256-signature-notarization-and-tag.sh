#!/usr/bin/env bash
# Extracted from .github/workflows/release.yml
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../common/installer-dmg.sh"
fail() { echo "::error::$*"; exit 1; }
metadata="$PACKAGE_ROOT/package-metadata.json"
[[ -f "$metadata" ]] || fail "Package artifact is missing package-metadata.json. Refusing to publish without provenance metadata."
python3 - "$metadata" "$PACKAGE_RUN_ID" "$VERSION" "$GITHUB_REPOSITORY" <<'PY'
import json, re, sys
path, run_id, version, repository = sys.argv[1:]
with open(path, encoding='utf-8') as file:
    data = json.load(file)
if str(data.get('package_run_id', data.get('run_id', ''))) != run_id:
    raise SystemExit('::error::Package metadata Run ID does not match package_run_id.')
if data.get('repository') != repository or data.get('workflow') != 'package':
    raise SystemExit('::error::Package artifact belongs to another repository.')
if data.get('version') != version:
    raise SystemExit('::error::Requested version does not match Package artifact metadata.')
if not re.fullmatch(r'[0-9a-f]{40}', str(data.get('commit_sha', ''))):
    raise SystemExit('::error::Package metadata has an invalid Commit SHA.')
if not str(data.get('build_number', '')).isdigit():
    raise SystemExit('::error::Package metadata has an invalid Build Number.')
if any(data.get(key) is not True for key in ('signed', 'notarized', 'stapled')):
    raise SystemExit('::error::Package metadata does not confirm successful signing, notarization and stapling.')
package = data.get('package')
digest = data.get('sha256')
if data.get('package_format') != 'dmg' or package != f'LLP-{version}.dmg':
    raise SystemExit('::error::Package metadata must name the expected LLP DMG installer.')
if not re.fullmatch(r'[0-9a-f]{64}', str(digest or '')):
    raise SystemExit('::error::Package metadata has an invalid SHA-256.')
with open(path + '.outputs', 'w', encoding='utf-8') as out:
    for key in ('commit_sha', 'version', 'build_number', 'package', 'sha256'):
        out.write(f'{key}={data[key]}\n')
print(f"Package metadata verified: commit={data['commit_sha']} version={version} build={data['build_number']}")
PY
while IFS='=' read -r key value; do echo "$key=$value" >> "$GITHUB_OUTPUT"; done < "$metadata.outputs"

package="$PACKAGE_ROOT/$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["package"])' "$metadata")"
[[ -f "$package" ]] || fail "Package artifact file named in package-metadata.json is missing."
actual_sha="$(shasum -a 256 "$package" | awk '{print $1}')"
expected_sha="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sha256"])' "$metadata")"
[[ "$actual_sha" == "$expected_sha" ]] || fail "Package SHA-256 mismatch; the artifact may be incomplete or altered."
[[ -f "$package.sha256" ]] || fail "Package SHA-256 sidecar is missing."
sidecar_sha="$(awk 'NR==1 {print $1}' "$package.sha256")"
[[ "$sidecar_sha" == "$expected_sha" ]] || fail "SHA-256 sidecar does not match Package metadata."

verify_draft_app() {
  local app="$1" signature
  verify_installer_signature "$app" || fail "The app in the DMG has an invalid signature or stapled ticket."
  signature="$(codesign -dv --verbose=4 "$app" 2>&1)" || fail "Could not inspect app signature."
  [[ "$signature" == *'Authority=Developer ID Application:'* ]] || fail "App lacks a Developer ID signature."
  spctl --assess --type execute --verbose=4 "$app" || fail "Gatekeeper rejected the app in the DMG."
}
with_installer_app "$package" verify_draft_app || fail "Could not verify the installer DMG."
echo "package_path=$package" >> "$GITHUB_OUTPUT"
echo "Verified signed and notarized installer: $(basename "$package") ($actual_sha)"

# The Release workflow is the first stage that creates or checks the tag.
expected_commit="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["commit_sha"])' "$metadata")"
tag_workspace="$RUNNER_TEMP/llp-release-tag-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}"
mkdir -p "$tag_workspace"
(
  cd "$tag_workspace"
  COMMIT_SHA="$expected_commit" VERSION="$VERSION" PACKAGE_RUN_ID="$PACKAGE_RUN_ID" \
    bash "$GITHUB_WORKSPACE/.workflow-scripts/.github/scripts/tag/confirm-commit-exists-and-create-or-verify-annotated-tag.sh"
)

release_repo="$tag_workspace/release-repo"
git init "$release_repo"
git -C "$release_repo" remote add origin "https://github.com/$GITHUB_REPOSITORY.git"
git -C "$release_repo" fetch --no-tags origin "refs/tags/$GH_TAG:refs/tags/$GH_TAG" || fail "Required tag $GH_TAG does not exist or could not be fetched."
tag_commit="$(git -C "$release_repo" rev-parse "$GH_TAG^{commit}")"
[[ "$tag_commit" == "$expected_commit" ]] || fail "Tag $GH_TAG points to $tag_commit, but package metadata is for $expected_commit."
echo "tag_commit=$tag_commit" >> "$GITHUB_OUTPUT"
echo "Verified existing tag $GH_TAG -> $tag_commit"

