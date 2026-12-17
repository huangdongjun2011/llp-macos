#!/usr/bin/env bash

validate_app_executable() {
  local executable="$1/Contents/MacOS/LLP" stage="$2"
  if [[ ! -f "$executable" ]]; then
    echo "::error::$stage: Missing LLP main executable at $executable." >&2
    return 1
  fi
  if [[ ! -x "$executable" ]]; then
    echo "::error::$stage: LLP main executable lacks execute permission at $executable (mode $(stat -f '%Lp' "$executable"))." >&2
    return 1
  fi
}
