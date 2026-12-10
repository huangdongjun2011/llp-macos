#!/usr/bin/env bash
# Shared signed-artifact downloader for Submit and Finalize workflows.
set -euo pipefail
fail() { echo "::error::$*" >&2; exit 1; }
[[ "${SIGN_RUN_ID:-}" =~ ^[0-9]+$ ]] || fail "sign_run_id must be a numeric GitHub Actions Run ID."
[[ -n "${GITHUB_REPOSITORY:-}" && -n "${GH_TOKEN:-}" ]] || fail "GitHub repository and token are required to download the signed artifact."
[[ -d "${SIGNED_ARTIFACT_DIR:-}" ]] || fail "Signed artifact download directory is missing."

artifacts_json="$WORK_DIR/sign-run-artifacts.json"
if ! gh api "repos/$GITHUB_REPOSITORY/actions/runs/$SIGN_RUN_ID/artifacts?per_page=100" > "$artifacts_json"; then
  fail "Could not list artifacts for Sign Run ID $SIGN_RUN_ID. Check Actions read permission and network access."
fi

artifact_name="$(python3 - "$artifacts_json" "$SIGN_RUN_ID" <<'PY'
import json, re, sys
path, run_id = sys.argv[1:]
with open(path, encoding='utf-8') as file:
    payload = json.load(file)
items = payload.get('artifacts')
if not isinstance(items, list):
    raise SystemExit('::error::GitHub returned an invalid artifact list for the Sign Run.')
expected = re.compile(r'llp-signed-[A-Za-z0-9._+-]+-[0-9]+\Z')
matches = [item for item in items if expected.fullmatch(str(item.get('name', ''))) and not item.get('expired', False)]
if len(matches) != 1:
    raise SystemExit(f'::error::Expected exactly one non-expired llp-signed artifact for Sign Run {run_id}; found {len(matches)}.')
artifact = matches[0]
if str(artifact.get('workflow_run', {}).get('id', '')) != run_id:
    raise SystemExit('::error::GitHub artifact provenance does not match sign_run_id.')
print(artifact['name'])
PY
)" || fail "The Sign Run did not produce one uniquely verifiable signed artifact."

gh run download "$SIGN_RUN_ID" --repo "$GITHUB_REPOSITORY" --name "$artifact_name" --dir "$SIGNED_ARTIFACT_DIR" || fail "Could not download signed artifact '$artifact_name'."
echo "Downloaded unique signed artifact '$artifact_name' from Sign Run $SIGN_RUN_ID."
