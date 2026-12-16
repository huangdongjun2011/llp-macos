#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../common/release-api.sh"
fail() { echo "::error::$*" >&2; exit 1; }

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] ||
  fail "Invalid release version."
[[ "$COMMIT_SHA" =~ ^[0-9a-f]{40}$ ]] || fail "Invalid commit_sha."
for run_id in "$PACKAGE_RUN_ID" "$RELEASE_RUN_ID" "$VERIFY_RELEASE_RUN_ID"; do
  [[ "$run_id" =~ ^[1-9][0-9]*$ ]] || fail "Upstream run IDs must be positive integers."
done

tag="v$VERSION"
package="LLP-$VERSION.dmg"
work="$(mktemp -d "$RUNNER_TEMP/llp-publish.XXXXXX")"
trap 'rm -rf "$work"' EXIT
receipt="$work/verified-release.json"
release="$work/release.json"

successful_attempt() {
  local task="$1" run_id="$2"
  gh api "repos/$GH_REPO/actions/runs/$run_id" |
    jq -er --arg task ".github/workflows/$task.yml" '
      select(.event == "workflow_dispatch" and .status == "completed" and .conclusion == "success")
      | select((.path | split("@")[0]) == $task)
      | .run_attempt | select(type == "number" and . > 0)
    '
}

successful_attempt release "$RELEASE_RUN_ID" >/dev/null ||
  fail "release run $RELEASE_RUN_ID is missing or did not succeed."
attempt="$(successful_attempt verify-release "$VERIFY_RELEASE_RUN_ID")" ||
  fail "verify-release run $VERIFY_RELEASE_RUN_ID is missing or did not succeed."
artifact="llp-verified-release-$attempt"
gh run download "$VERIFY_RELEASE_RUN_ID" --name "$artifact" --dir "$work" ||
  fail "Verification record $artifact is unavailable for run $VERIFY_RELEASE_RUN_ID."

release_id="$(jq -er --arg repository "$GH_REPO" --arg task "$TASK_ID" \
  --arg package_run "$PACKAGE_RUN_ID" --arg release_run "$RELEASE_RUN_ID" \
  --arg verify_run "$VERIFY_RELEASE_RUN_ID" --arg attempt "$attempt" \
  --arg version "$VERSION" --arg tag "$tag" --arg commit "$COMMIT_SHA" '
    select(.repository == $repository and .task_id == $task and .package_run_id == $package_run
           and .release_run_id == $release_run and .verify_release_run_id == $verify_run
           and .run_attempt == $attempt and .version == $version and .tag == $tag and .commit_sha == $commit)
    | select((.package_sha256 | test("^[0-9a-f]{64}$")) and (.sidecar_sha256 | test("^[0-9a-f]{64}$")))
    | .release_id | select(type == "number" and . > 0)
  ' "$receipt")" || fail "Verification record does not match the requested release chain, version or commit."

check_release() {
  local assets
  jq -e --arg tag "$tag" --argjson id "$release_id" '
    .id == $id and .tag_name == $tag and (.draft | type == "boolean")
  ' "$release" >/dev/null || fail "Release ID, tag or draft state differs from the verified Release."
  assets="$(installer_assets "$release" "$package")" ||
    fail "Release must contain the uploaded installer and checksum assets."
  jq -e --argjson assets "$assets" '.assets == $assets' "$receipt" >/dev/null ||
    fail "Release assets differ from the assets inspected by verify-release."
}

find_release "$tag" > "$release" || fail "Could not look up Release for $tag."
[[ "$(cat "$release")" != null ]] || fail "Release for $tag was not found."
check_release

for asset in "$package" "$package.sha256"; do
  download_release_asset "$release" "$asset" "$work/$asset" || fail "Could not download asset $asset."
done
check_hash() {
  local asset="$1" key="$2" actual
  actual="$(sha256sum "$work/$asset" | cut -d ' ' -f 1)" || fail "Could not hash $asset."
  [[ "$actual" == "$(jq -r --arg key "$key" '.[$key]' "$receipt")" ]] ||
    fail "Asset $asset SHA-256 differs from verify-release."
}
check_hash "$package" package_sha256
check_hash "$package.sha256" sidecar_sha256

actual_commit="$(release_tag_commit "$tag")" || fail "Could not resolve existing tag $tag."
[[ "$actual_commit" == "$COMMIT_SHA" ]] || fail "Tag $tag points to $actual_commit, expected $COMMIT_SHA."
[[ "$(successful_attempt verify-release "$VERIFY_RELEASE_RUN_ID")" == "$attempt" ]] ||
  fail "verify-release run $VERIFY_RELEASE_RUN_ID changed during publication checks."

endpoint="repos/$GH_REPO/releases/$release_id"
gh api "$endpoint" > "$release" || fail "Could not re-read verified Release $release_id."
check_release
if [[ "$(jq -r .draft "$release")" == true ]]; then
  gh api --method PATCH "$endpoint" -F draft=false >/dev/null ||
    fail "Could not publish verified Draft Release $release_id."
  gh api "$endpoint" > "$release" || fail "Could not confirm publication of Release $release_id."
  check_release
fi
url="$(jq -er 'select(.draft == false and .published_at != null) | .html_url | strings | select(length > 0)' "$release")" ||
  fail "Release $release_id is not confirmed published."
echo "release_url=$url" >> "$GITHUB_OUTPUT"
echo "Published Release URL: $url"
printf '## Published LLP Release\n\n- %s\n' "$url" >> "$GITHUB_STEP_SUMMARY"
