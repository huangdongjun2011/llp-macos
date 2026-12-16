#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../common/release-api.sh"
fail() { echo "::error::$*" >&2; exit 1; }

package_name="$(basename "$PACKAGE_FILE")"
checksum_file="$PACKAGE_ROOT/$package_name.sha256"
checksum_sha="$(shasum -a 256 "$checksum_file" | awk '{print $1}')" ||
  fail "Could not hash the local checksum sidecar."
work="$(mktemp -d "$RUNNER_TEMP/llp-draft-release.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
release_json="$work/release.json"

find_release "$GH_TAG" > "$release_json" || fail "Could not query GitHub Releases."
if [[ "$(cat "$release_json")" == null ]]; then
  gh release create "$GH_TAG" --draft --verify-tag --title "LLP $VERSION" --generate-notes ||
    fail "Could not create Draft Release for $GH_TAG. Verify tag permissions and release state."
  find_release "$GH_TAG" > "$release_json" || fail "Draft Release was created but could not be read back."
fi
release_id="$(jq -er --arg tag "$GH_TAG" '
  select(.tag_name == $tag and (.draft | type == "boolean")) | .id | select(type == "number" and . > 0)
' "$release_json")" || fail "Release $GH_TAG was not found or has invalid metadata."

refresh_release() {
  gh api "repos/$GH_REPO/releases/$release_id" > "$release_json" ||
    fail "Could not read Release $release_id."
  jq -e --arg tag "$GH_TAG" --argjson id "$release_id" '
    .id == $id and .tag_name == $tag and (.draft | type == "boolean")
  ' "$release_json" >/dev/null || fail "The Release ID, tag or draft state changed unexpectedly."
}

require_draft() {
  refresh_release
  jq -e '.draft == true' "$release_json" >/dev/null ||
    fail "Release $GH_TAG is published and its assets cannot be replaced."
}

asset_matches() {
  local name="$1" expected_sha="$2" actual_sha
  jq -e --arg name "$name" 'any(.assets[]; .name == $name and .state == "uploaded")' \
    "$release_json" >/dev/null || return 1
  download_release_asset "$release_json" "$name" "$work/download" ||
    fail "Could not download Release asset $name for verification."
  actual_sha="$(shasum -a 256 "$work/download" | awk '{print $1}')" ||
    fail "Could not hash Release asset $name."
  [[ "$actual_sha" == "$expected_sha" ]]
}

ensure_draft_asset() {
  local file="$1" expected_sha="$2" name
  name="$(basename "$file")"
  refresh_release
  if asset_matches "$name" "$expected_sha"; then
    echo "Existing asset verified: $name"
    return
  fi

  require_draft
  if jq -e --arg name "$name" 'any(.assets[]; .name == $name)' "$release_json" >/dev/null; then
    delete_release_asset "$release_json" "$name" || fail "Could not remove outdated Draft Release asset $name."
    require_draft
  fi
  upload_release_asset "$release_json" "$file" || fail "Could not upload Draft Release asset $name."
  refresh_release
  asset_matches "$name" "$expected_sha" || fail "Uploaded Draft Release asset $name failed verification."
  echo "Uploaded and verified Draft Release asset: $name"
}

if jq -e '.draft == true' "$release_json" >/dev/null; then
  ensure_draft_asset "$PACKAGE_FILE" "$PACKAGE_SHA"
  ensure_draft_asset "$checksum_file" "$checksum_sha"

  # Keep old assets available until both replacement files have been verified.
  require_draft
  obsolete_ids="$(jq -r --arg package "$package_name" '
    .assets[] | select(.name != $package and .name != ($package + ".sha256")) | .id
  ' "$release_json")" || fail "Could not list obsolete Draft Release assets."
  if [[ -n "$obsolete_ids" ]]; then
    while IFS= read -r asset_id; do
      require_draft
      if jq -e --arg id "$asset_id" --arg package "$package_name" '
        any(.assets[]; (.id | tostring) == $id and .name != $package and .name != ($package + ".sha256"))
      ' "$release_json" >/dev/null; then
        delete_release_asset_by_id "$asset_id" || fail "Could not remove obsolete Draft Release asset $asset_id."
        echo "Removed obsolete Draft Release asset $asset_id."
      fi
    done <<< "$obsolete_ids"
  fi
else
  installer_assets "$release_json" "$package_name" >/dev/null &&
    asset_matches "$package_name" "$PACKAGE_SHA" &&
    asset_matches "$package_name.sha256" "$checksum_sha" ||
    fail "Published Release $GH_TAG does not match the expected DMG and checksum. Its assets cannot be replaced."
fi

refresh_release
installer_assets "$release_json" "$package_name" >/dev/null ||
  fail "Release must contain the uploaded DMG installer and checksum."
release_url="$(jq -er '.html_url | strings | select(length > 0)' "$release_json")" ||
  fail "Release URL was not returned."
echo "release_url=$release_url" >> "$GITHUB_OUTPUT"
echo "Release assets ready: $release_url"
echo "Tag: $GH_TAG"
echo "Commit: $COMMIT_SHA"
echo "Installer: $package_name (SHA-256 $PACKAGE_SHA)"
