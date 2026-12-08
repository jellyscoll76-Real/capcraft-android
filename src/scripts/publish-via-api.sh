#!/usr/bin/env bash
# Commits files to a branch using the GitHub contents API, which works where a
# `git push` from a workflow is refused.
#
#   scripts/publish-via-api.sh <dir-with-files> <branch> <commit-message>
#
# Why this and not git: this repository is a fork, and a fork's workflow token is
# read-only however `permissions:` is set, so CI's push is rejected by a
# pre-receive hook. A token supplied by whoever runs the publish step has the
# rights the workflow token does not. The API also lets an oversized file travel
# as several blobs (scripts/split_apk.py), which `git push` from a workflow
# cannot be told to do.
set -euo pipefail

dir=${1:?usage: publish-via-api.sh <dir> <branch> <message>}
branch=${2:?usage: publish-via-api.sh <dir> <branch> <message>}
message=${3:?usage: publish-via-api.sh <dir> <branch> <message>}

repo=${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is not set}
# Bodies go through a file: a 40 MB base64 string on a command line is a bad idea,
# and curl reads a file body without buffering it twice.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
token=${APK_PUBLISH_TOKEN:-}
[ -n "$token" ] || { echo "no APK_PUBLISH_TOKEN" >&2; exit 1; }
api=https://api.github.com/repos/$repo

# ${3:+--data-binary "$3"} does not word-split, so the JSON arrived as one
# quoted argument and curl sent nothing. An explicit branch avoids the trap.
call() {
  if [ -n "${3:-}" ]; then
    printf '%s' "$3" >"$tmp/body.json"
    curl -sS --fail-with-body -X "$1" -H "Authorization: Bearer $token" \
      -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" \
      -H "Content-Type: application/json" --data-binary @"$tmp/body.json" "$api$2"
  else
    curl -sS --fail-with-body -X "$1" -H "Authorization: Bearer $token" \
      -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" "$api$2"
  fi
}

# Every file in the directory becomes a blob, keeping the directory name as the
# path prefix inside the branch.
entries=""
for f in "$dir"/*; do
  [ -f "$f" ] || continue
  name=$(basename "$f")
  # `encoding: base64` means the API DECODES this content into the blob, so every
  # part - raw bytes or text - is base64 in the request and stored exactly as it
  # is on disk.
  body=$(python3 -c 'import base64,json,sys; print(json.dumps({"encoding":"base64","content":base64.b64encode(open(sys.argv[1],"rb").read()).decode()}))' "$f")
  out=$(call POST /git/blobs "$body") || { echo "blob request failed for $name: $(printf '%.300s' "$out")" >&2; exit 1; }
  sha=$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("sha",""))' 2>/dev/null) || sha=""
  [ -n "$sha" ] || { echo "blob failed for $name: $(printf '%.300s' "$out")" >&2; exit 1; }
  echo "  $name -> $sha ($(wc -c <"$f") bytes)"
  entries="$entries{\"path\":\"$(basename "$dir")/$name\",\"mode\":\"100644\",\"type\":\"blob\",\"sha\":\"$sha\"},"
done

tree=$(call POST /git/trees "{\"tree\":[${entries%,}]}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["sha"])')
echo "  tree $tree"

commit=$(call POST /git/commits "$(python3 -c '
import json,sys
print(json.dumps({"message": sys.argv[1], "tree": sys.argv[2], "parents": []}))' \
  "$message" "$tree")" | python3 -c 'import json,sys; print(json.load(sys.stdin)["sha"])')
echo "  commit $commit"

# 404 here is "no such ref yet", which is not an error worth failing on.
if call GET "/git/ref/heads/$branch" 2>/dev/null | grep -q '"ref"'; then
  call PATCH "/git/refs/heads/$branch" "{\"sha\":\"$commit\",\"force\":true}" >/dev/null
else
  call POST /git/refs "{\"ref\":\"refs/heads/$branch\",\"sha\":\"$commit\"}" >/dev/null
fi
echo "$branch now holds $(basename "$dir")/"
