#!/usr/bin/env bash
# Extracted from .github/workflows/release.yml
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../common/release-api.sh"
fail() { echo "::error::$*"; exit 1; }
package_name="$(basename "$PACKAGE_FILE")"
checksum_file="$PACKAGE_ROOT/$package_name.sha256"
release_json="$RUNNER_TEMP/release-${GITHUB_RUN_ID}.json"
find_release "$GH_TAG" > "$release_json" || fail "Could not query GitHub Releases."
if [[ "$(cat "$release_json")" != null ]]; then
  existing_tag="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("tag_name", ""))' "$release_json")"
  [[ "$existing_tag" == "$GH_TAG" ]] || fail "Existing Release tag does not match requested tag."
  is_draft="$(python3 -c 'import json,sys; print(str(json.load(open(sys.argv[1])).get("draft", False)).lower())' "$release_json")"
  jq -e --arg package "$package_name" '
    all(.assets[]; .name == $package or .name == ($package + ".sha256"))
  ' "$release_json" >/dev/null ||
    fail "Release $GH_TAG has assets other than the expected DMG and checksum. Resolve the existing assets before retrying."
  echo "Found existing release; checking its assets for a safe retry."
else
  gh release create "$GH_TAG" --draft --verify-tag --title "LLP $VERSION" --generate-notes || fail "Could not create Draft Release for $GH_TAG. Verify tag permissions and release state."
  find_release "$GH_TAG" > "$release_json" || fail "Draft Release was created but could not be read back."
  [[ "$(cat "$release_json")" != null ]] || fail "Draft Release was not found after creation."
  is_draft=true
fi

upload_missing_asset() {
  local file="$1" name existing_name existing_sha local_sha
  name="$(basename "$file")"
  existing_name="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(next((a.get("name", "") for a in d.get("assets",[]) if a.get("name")==sys.argv[2]), ""))' "$release_json" "$name")"
  if [[ -n "$existing_name" ]]; then
    local asset_dir
    asset_dir="$(mktemp -d "$RUNNER_TEMP/llp-existing-assets.XXXXXX")"
    download_release_asset "$release_json" "$name" "$asset_dir/$name" || fail "Could not verify existing Release asset $name."
    existing_sha="$(shasum -a 256 "$asset_dir/$name" | awk '{print $1}')"
    local_sha="$(shasum -a 256 "$file" | awk '{print $1}')"
    if [[ "$existing_sha" == "$local_sha" ]]; then
      echo "Existing asset verified unchanged: $name"
    else
      [[ "$is_draft" == true ]] || fail "Published Release already contains $name with different content; refusing to overwrite it."
      delete_release_asset "$release_json" "$name" || fail "Could not remove outdated Draft Release asset $name."
      upload_release_asset "$release_json" "$file" || fail "Could not replace Draft Release asset $name."
      echo "Replaced outdated Draft Release asset: $name"
    fi
  else
    [[ "$is_draft" == true ]] || fail "Published Release is missing asset $name; refusing to modify a public release during retry."
    upload_release_asset "$release_json" "$file" || fail "Could not upload Release asset $name."
    echo "Uploaded Release asset: $name"
  fi
}
upload_missing_asset "$PACKAGE_FILE"
upload_missing_asset "$checksum_file"

find_release "$GH_TAG" > "$release_json" || fail "Release final verification failed."
installer_assets "$release_json" "$package_name" >/dev/null ||
  fail "Release must contain the uploaded DMG installer and checksum."
release_url="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["html_url"])' "$release_json")"
[[ -n "$release_url" ]] || fail "Release URL was not returned."
echo "release_url=$release_url" >> "$GITHUB_OUTPUT"
echo "Draft Release ready: $release_url"
echo "Tag: $GH_TAG"
echo "Commit: $COMMIT_SHA"
echo "Installer: $(basename "$PACKAGE_FILE") (SHA-256 $PACKAGE_SHA)"

