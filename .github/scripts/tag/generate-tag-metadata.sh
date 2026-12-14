
#!/usr/bin/env bash

set -euo pipefail

fail() {
    echo "::error::$*" >&2
    exit 1
}

: "${OUTPUT_DIR:?OUTPUT_DIR is required}"
: "${TAG_NAME:?TAG_NAME is required}"
: "${COMMIT_SHA:?COMMIT_SHA is required}"
: "${VERSION:?VERSION is required}"
: "${PACKAGE_RUN_ID:?PACKAGE_RUN_ID is required}"
: "${PACKAGE_ARTIFACT_NAME:?PACKAGE_ARTIFACT_NAME is required}"
: "${GITHUB_RUN_ID:?GITHUB_RUN_ID is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"

command -v jq >/dev/null 2>&1 || fail "jq is required."

mkdir -p "$OUTPUT_DIR"

metadata_file="$OUTPUT_DIR/tag-metadata.json"

jq -n \
    --arg repository "$GITHUB_REPOSITORY" \
    --arg tag_name "$TAG_NAME" \
    --arg commit_sha "$COMMIT_SHA" \
    --arg version "$VERSION" \
    --arg package_run_id "$PACKAGE_RUN_ID" \
    --arg package_artifact_name "$PACKAGE_ARTIFACT_NAME" \
    --arg tag_run_id "$GITHUB_RUN_ID" \
    --arg created_at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
        schema_version: 1,
        repository: $repository,
        tag_name: $tag_name,
        commit_sha: $commit_sha,
        version: $version,
        package_run_id: $package_run_id,
        package_artifact_name: $package_artifact_name,
        tag_run_id: $tag_run_id,
        created_at: $created_at
    }' > "$metadata_file"

echo "Generated tag metadata: $metadata_file"

cat "$metadata_file"
