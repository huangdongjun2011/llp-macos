#!/usr/bin/env bash
# Draft releases may not be returned by the release-by-tag endpoint.
find_release() {
  local tag="$1" id
  id="$(gh api --paginate --slurp "repos/$GH_REPO/releases?per_page=100" |
    python3 -c '
import json, sys
pages = json.load(sys.stdin)
matches = [r for page in pages for r in page if r.get("tag_name") == sys.argv[1]]
if len(matches) > 1:
    raise SystemExit("Multiple releases match tag " + sys.argv[1])
print(matches[0]["id"] if matches else "")
' "$tag")" || return 1
  if [[ -z "$id" ]]; then
    echo null
  else
    gh api "repos/$GH_REPO/releases/$id"
  fi
}

download_release_asset() {
  local release_json="$1" name="$2" destination="$3" asset_id
  asset_id="$(python3 -c '
import json, sys
assets = [a for a in json.load(open(sys.argv[1]))["assets"] if a["name"] == sys.argv[2]]
if len(assets) != 1:
    raise SystemExit("Expected exactly one asset named " + sys.argv[2])
print(assets[0]["id"])
' "$release_json" "$name")" || return 1
  gh api "repos/$GH_REPO/releases/assets/$asset_id" -H 'Accept: application/octet-stream' > "$destination"
}

upload_release_asset() {
  local release_json="$1" file="$2" url
  url="$(python3 -c '
import json, os, sys
from urllib.parse import quote
url = json.load(open(sys.argv[1]))["upload_url"].split("{", 1)[0]
print(url + "?name=" + quote(os.path.basename(sys.argv[2]), safe=""))
' "$release_json" "$file")" || return 1
  gh api --method POST "$url" --input "$file" -H 'Content-Type: application/octet-stream' >/dev/null
}

delete_release_asset() {
  local release_json="$1" name="$2" asset_id
  asset_id="$(python3 -c '
import json, sys
assets = [a for a in json.load(open(sys.argv[1]))["assets"] if a["name"] == sys.argv[2]]
if len(assets) != 1:
    raise SystemExit("Expected exactly one asset named " + sys.argv[2])
print(assets[0]["id"])
' "$release_json" "$name")" || return 1
  delete_release_asset_by_id "$asset_id"
}

delete_release_asset_by_id() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]] || return 1
  gh api --method DELETE "repos/$GH_REPO/releases/assets/$1" >/dev/null
}

# Resolve both lightweight and annotated tags using a fresh work directory.
release_tag_commit() (
  local tag="$1" repo
  repo="$(mktemp -d "${RUNNER_TEMP}/llp-tag.XXXXXX")" || exit 1
  trap 'rm -rf "$repo"' EXIT
  git -C "$repo" init --quiet >&2 &&
    git -C "$repo" remote add origin "https://github.com/$GH_REPO.git" &&
    git -C "$repo" -c credential.helper= -c 'credential.helper=!gh auth git-credential' \
      fetch --quiet --no-tags origin "refs/tags/$tag:refs/tags/$tag" &&
    git -C "$repo" rev-parse --verify "refs/tags/$tag^{commit}"
)

installer_assets() {
  local release_json="$1" package="$2"
  jq -ce --arg package "$package" '
    .assets | sort_by(.name)
    | select(map(.name) == [$package, ($package + ".sha256")])
    | select(all(.[]; .state == "uploaded" and (.id | type == "number")
                    and (.size | type == "number" and . > 0)))
    | map({id, name, size})
  ' "$release_json"
}
