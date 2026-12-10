#!/usr/bin/env bash
set -euo pipefail
fail() { echo "::error::$*" >&2; exit 1; }
[[ -d "${SUBMISSION_ARTIFACT_DIR:-}" ]] || fail "Submission artifact directory is missing."
files=()
while IFS= read -r -d '' file; do files+=("$file"); done < <(find "$SUBMISSION_ARTIFACT_DIR" -type f -name notary-submission.json -print0)
[[ ${#files[@]} -eq 1 ]] || fail "Expected one notary-submission.json; found ${#files[@]}."
metadata="${files[0]}"
python3 - "$metadata" "$EXPECTED_REPOSITORY" <<'PY'
import json, re, sys
path, repository = sys.argv[1:]
expected_submit_run_id = __import__('os').environ['NOTARIZE_SUBMIT_RUN_ID']
with open(path, encoding='utf-8') as file:
    data = json.load(file)
checks = {
    'submission_id': r'[A-Za-z0-9-]+',
    'sign_run_id': r'[0-9]+',
    'build_run_id': r'[0-9]+',
    'commit_sha': r'[0-9a-f]{40}',
    'build_number': r'[0-9]+',
    'team_id': r'[A-Z0-9]{10}',
    'source_zip_sha256': r'[0-9a-f]{64}',
}
for key, pattern in checks.items():
    if not re.fullmatch(pattern, str(data.get(key, ''))):
        raise SystemExit(f'::error::Submission metadata has invalid or missing {key}.')
if not data.get('version') or not data.get('identity', '').startswith('Developer ID Application:'):
    raise SystemExit('::error::Submission metadata is missing version or Developer ID identity.')
if data.get('repository') != repository or data.get('workflow') != 'notarize-submit':
    raise SystemExit('::error::Submission metadata belongs to a different repository or workflow.')
if str(data.get('notarize_submit_run_id', '')) != expected_submit_run_id:
    raise SystemExit('::error::Submission artifact run provenance does not match notarize_submit_run_id.')
if data.get('notarized') is not False or data.get('stapled') is not False:
    raise SystemExit('::error::Submission metadata has unexpected completion flags.')
with open(path + '.outputs', 'w', encoding='utf-8') as out:
    for key in ('submission_id', 'sign_run_id', 'build_run_id', 'commit_sha', 'version', 'build_number', 'identity', 'team_id', 'submitted_at', 'source_zip_sha256'):
        out.write(f'{key}={data[key]}\n')
PY
while IFS='=' read -r key value; do echo "$key=$value" >> "$GITHUB_OUTPUT"; done < "$metadata.outputs"
echo "metadata_path=$metadata" >> "$GITHUB_OUTPUT"
echo "notarize_submit_run_id=$NOTARIZE_SUBMIT_RUN_ID" >> "$GITHUB_OUTPUT"
