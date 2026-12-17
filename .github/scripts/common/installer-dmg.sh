#!/usr/bin/env bash

source "$(dirname "${BASH_SOURCE[0]}")/app-bundle.sh"

# Run a check against the app in a private read-only mount and always detach it.
with_installer_app() (
  local image="$1" check_app="$2" mount_dir mounted=false
  mount_dir="$(mktemp -d "${RUNNER_TEMP:?}/llp-dmg-mount.XXXXXX")" || exit 1

  cleanup_dmg_mount() {
    local status=$?
    trap - EXIT
    if [[ "$mounted" == true ]] && ! hdiutil detach "$mount_dir" >&2; then
      echo "::error::Could not detach the installer DMG at $mount_dir." >&2
      exit 1
    fi
    rmdir "$mount_dir" || exit 1
    exit "$status"
  }
  trap cleanup_dmg_mount EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  if ! hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount_dir" "$image" >&2; then
    echo "::error::Could not mount installer DMG: $image." >&2
    exit 1
  fi
  mounted=true
  if [[ ! -d "$mount_dir/LLP.app" || -L "$mount_dir/LLP.app" ]]; then
    echo "::error::Installer DMG must contain the LLP.app bundle at its root." >&2
    exit 1
  fi
  if [[ ! -L "$mount_dir/Applications" || "$(readlink "$mount_dir/Applications")" != /Applications ]]; then
    echo "::error::Installer DMG must include an Applications symlink to /Applications." >&2
    exit 1
  fi
  validate_app_executable "$mount_dir/LLP.app" "Mounted installer $image" || exit 1
  "$check_app" "$mount_dir/LLP.app"
)

verify_installer_signature() {
  codesign --verify --deep --strict --verbose=2 "$1" &&
    xcrun stapler validate "$1"
}
