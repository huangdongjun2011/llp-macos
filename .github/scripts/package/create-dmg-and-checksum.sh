#!/usr/bin/env bash
# Extracted from .github/workflows/package.yml
set -euo pipefail
fail() { echo "::error::$*"; exit 1; }
source "$(dirname "${BASH_SOURCE[0]}")/../common/installer-dmg.sh"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] ||
  fail "Invalid installer version."
mkdir -p "$OUTPUT_DIR"
package_name="LLP-${VERSION}.dmg"
package_path="$OUTPUT_DIR/$package_name"

staging="$(mktemp -d "${RUNNER_TEMP}/llp-dmg-source.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT
# Preserve extended attributes and resource forks carrying the stapled ticket.
ditto --rsrc --extattr --acl "$APP_PATH" "$staging/LLP.app" ||
  fail "Could not copy the signed and stapled app into the DMG staging directory."
ln -s /Applications "$staging/Applications"
hdiutil create -srcfolder "$staging" -volname "LLP $VERSION" -fs HFS+ -format UDZO "$package_path" ||
  fail "Could not create the installer DMG."
[[ -s "$package_path" ]] || fail "hdiutil produced an empty installer DMG."
with_installer_app "$package_path" verify_installer_signature ||
  fail "The finished DMG layout, app signature, or stapled ticket failed verification."
(cd "$OUTPUT_DIR" && shasum -a 256 "$package_name") > "$package_path.sha256" ||
  fail "Could not create package SHA-256 file."
package_sha="$(awk '{print $1}' "$package_path.sha256")"
cat > "$OUTPUT_DIR/package-metadata.json" <<JSON
{
  "package_run_id": "$GITHUB_RUN_ID",
  "repository": "$GITHUB_REPOSITORY",
  "workflow": "package",
  "commit_sha": "$COMMIT_SHA",
  "version": "$VERSION",
  "build_number": "$BUILD_NUMBER",
  "build_run_id": "$BUILD_RUN_ID",
  "sign_run_id": "$SIGN_RUN_ID",
  "notarize_run_id": "$NOTARIZE_FINALIZE_RUN_ID",
  "notarize_finalize_run_id": "$NOTARIZE_FINALIZE_RUN_ID",
  "notarize_submit_run_id": "$NOTARIZE_SUBMIT_RUN_ID",
  "signed": true,
  "notarized": true,
  "stapled": true,
  "package_format": "dmg",
  "package": "$package_name",
  "sha256": "$package_sha"
}
JSON
echo "package_name=$package_name" >> "$GITHUB_OUTPUT"
echo "package_sha=$package_sha" >> "$GITHUB_OUTPUT"
echo "Created $package_name (SHA-256 $package_sha)."
echo "Source Build Run ID: $BUILD_RUN_ID; Sign Run ID: $SIGN_RUN_ID; Notarize Submit Run ID: $NOTARIZE_SUBMIT_RUN_ID; Finalize Run ID: $NOTARIZE_FINALIZE_RUN_ID; Package Run ID: $GITHUB_RUN_ID"

