#!/usr/bin/env bash
# Shared signed-artifact verifier for Submit and Finalize workflows.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../common/app-bundle.sh"
fail() { echo "::error::$*"; exit 1; }
[[ "${SIGN_RUN_ID:-}" =~ ^[0-9]+$ ]] || fail "sign_run_id must be a numeric GitHub Actions Run ID."
[[ "${EXPECTED_SIGN_RUN_ID:-}" == "$SIGN_RUN_ID" ]] || fail "Parsed sign_run_id does not match the requested signed artifact Run ID."
[[ -d "${SIGNED_ARTIFACT_DIR:-}" ]] || fail "Signed artifact download directory is missing."
metadata_files=()
while IFS= read -r -d '' file; do metadata_files+=("$file"); done < <(find "$SIGNED_ARTIFACT_DIR" -type f -name sign-metadata.json -print0)
[[ ${#metadata_files[@]} -eq 1 ]] || fail "Expected exactly one sign-metadata.json from the selected Sign Run; found ${#metadata_files[@]}."
metadata="${metadata_files[0]}"
python3 - "$metadata" "$SIGN_RUN_ID" "$EXPECTED_REPOSITORY" <<'PY'
import json, re, sys
path, run_id, repository = sys.argv[1:]
with open(path, encoding='utf-8') as file:
    data = json.load(file)
if str(data.get('sign_run_id', '')) != run_id:
    raise SystemExit('::error::Sign metadata Run ID does not match sign_run_id.')
if data.get('repository') != repository:
    raise SystemExit('::error::Sign artifact belongs to a different repository.')
if not re.fullmatch(r'[0-9a-f]{40}', str(data.get('commit_sha', ''))):
    raise SystemExit('::error::Sign metadata has an invalid Commit SHA.')
if not data.get('version') or not str(data.get('build_number', '')).isdigit():
    raise SystemExit('::error::Sign metadata is missing version/build number.')
if not str(data.get('source_build_run_id', '')).isdigit():
    raise SystemExit('::error::Sign metadata is missing the source Build Run ID.')
if not str(data.get('identity', '')).startswith('Developer ID Application:') or not data.get('team_id'):
    raise SystemExit('::error::Sign metadata does not identify a Developer ID signed app.')
artifact_name = str(data.get('artifact_name', ''))
if not re.fullmatch(r'llp-signed-[A-Za-z0-9._+-]+-[0-9]+', artifact_name):
    raise SystemExit('::error::Sign metadata has an unexpected artifact name.')
with open(path + '.outputs', 'w', encoding='utf-8') as out:
    for key in ('source_build_run_id', 'commit_sha', 'version', 'build_number', 'identity', 'team_id'):
        out.write(f'{key}={data[key]}\n')
print(f"Verified signed artifact: commit={data['commit_sha']} version={data['version']} build={data['build_number']}")
PY
while IFS='=' read -r key value; do echo "$key=$value" >> "$GITHUB_OUTPUT"; done < "$metadata.outputs"
zips=()
while IFS= read -r -d '' file; do zips+=("$file"); done < <(find "$(dirname "$metadata")" -type f -name '*-signed.zip' -print0)
[[ ${#zips[@]} -eq 1 ]] || fail "Expected exactly one signed .app ZIP alongside metadata; found ${#zips[@]}."
zip="${zips[0]}"
if [[ -n "${SUBMISSION_METADATA:-}" ]]; then
  [[ -f "$SUBMISSION_METADATA" ]] || fail "Notarization submission metadata is missing."
  expected_sha="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["source_zip_sha256"])' "$SUBMISSION_METADATA")"
  actual_sha="$(shasum -a 256 "$zip" | awk '{print $1}')"
  [[ "$actual_sha" == "$expected_sha" ]] || fail "Signed ZIP SHA-256 differs from the bytes submitted to Apple."
fi
mkdir -p "$WORK_DIR/unpacked"
ditto -x -k "$zip" "$WORK_DIR/unpacked" || fail "Could not extract the signed app ZIP."
apps=()
while IFS= read -r -d '' file; do apps+=("$file"); done < <(find "$WORK_DIR/unpacked" -type d -name '*.app' -print0)
[[ ${#apps[@]} -eq 1 ]] || fail "Expected exactly one .app bundle in the signed ZIP; found ${#apps[@]}."
app="${apps[0]}"
validate_app_executable "$app" "Restored signed app for notarization"
codesign --verify --deep --strict --verbose=2 "$app" || fail "The downloaded app signature is invalid; refusing to notarize it."
signature="$(codesign -dv --verbose=4 "$app" 2>&1)" || fail "Could not inspect the app signature."
identity="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["identity"])' "$metadata")"
team="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["team_id"])' "$metadata")"
grep -F "Authority=$identity" <<< "$signature" >/dev/null || fail "App signer does not match the recorded Developer ID Application identity."
grep -F "TeamIdentifier=$team" <<< "$signature" >/dev/null || fail "App Team ID does not match sign metadata."
echo "app=$app" >> "$GITHUB_OUTPUT"
echo "verified_zip=$zip" >> "$GITHUB_OUTPUT"
echo "Sign artifact and Developer ID signature verified."

