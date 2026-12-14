
#!/usr/bin/env bash

set -euo pipefail

fail() {
    echo "::error::$*" >&2
    exit 1
}

: "${PACKAGE_RUN_ID:?PACKAGE_RUN_ID is required}"
: "${GH_REPO:?GH_REPO is required}"

[[ "$PACKAGE_RUN_ID" =~ ^[0-9]+$ ]] \
    || fail "Invalid package run ID: $PACKAGE_RUN_ID"

echo "Validating package workflow run: $PACKAGE_RUN_ID"

run_json="$(gh api \
    "repos/$GH_REPO/actions/runs/$PACKAGE_RUN_ID")" \
    || fail "Unable to retrieve package workflow run."

status="$(jq -r '.status' <<< "$run_json")"
conclusion="$(jq -r '.conclusion' <<< "$run_json")"
workflow_path="$(jq -r '.path' <<< "$run_json")"
repository="$(jq -r '.repository.full_name' <<< "$run_json")"

[[ "$repository" == "$GH_REPO" ]] \
    || fail "Package run belongs to another repository."

[[ "$workflow_path" == ".github/workflows/package.yml" ]] \
    || fail "Run does not belong to package.yml: $workflow_path"

[[ "$status" == "completed" ]] \
    || fail "Package workflow is not completed: $status"

[[ "$conclusion" == "success" ]] \
    || fail "Package workflow did not succeed: $conclusion"

echo "Package workflow validation succeeded."
