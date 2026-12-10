#!/usr/bin/env bash
# Extracted from .github/workflows/package.yml
set -euo pipefail
[[ "${NOTARIZE_FINALIZE_RUN_ID:-}" =~ ^[0-9]+$ ]] || { echo "::error::notarize_finalize_run_id must be a numeric GitHub Actions Run ID."; exit 1; }
echo "Preparing package from Finalize Run ID $NOTARIZE_FINALIZE_RUN_ID."

