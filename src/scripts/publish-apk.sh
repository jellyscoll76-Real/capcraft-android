#!/usr/bin/env bash
# Commits a built APK to a branch, so it can be fetched with git.
#
#   scripts/publish-apk.sh dist/capcraft-abc1234-arm64-debug.apk [lib-list-file]
#
# Why this exists: `actions/upload-artifact` is the right way to hand a build to
# a human, but its download redirects to Azure Blob Storage. Some environments -
# a restricted CI sandbox, a locked-down network, an air-gapped mirror - reach
# github.com and cannot reach *.blob.core.windows.net. There, the artifact is
# undownloadable even though the build was fine. Git over https is far more
# widely reachable, so the same bytes are also committed to a branch.
#
# The branch is rewritten each time rather than appended to: one commit whose
# tree holds the newest APK and a BUILD-INFO.txt to check it against. That keeps
# the repository flat instead of growing by an APK on every push.
#
# Environment: GITHUB_SHA, GITHUB_REPOSITORY, GITHUB_TOKEN (contents: write).
# APK_BRANCH overrides the branch name, APK_DIR the directory inside it.
set -euo pipefail

apk=${1:?usage: publish-apk.sh <apk> [lib-list-file]}
libs=${2:-}
branch=${APK_BRANCH:-apk-artifacts}
dir=${APK_DIR:-apk}

repo=${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is not set}
sha=${GITHUB_SHA:-$(git rev-parse HEAD)}
name=$(basename "$apk")
[ -f "$apk" ] || { echo "no such APK: $apk" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# A bare repository is all that is needed: the branch is replaced wholesale, so
# there is no history to merge and nothing of the project's own checkout is used.
git init -q --bare "$work/repo.git"
# A runner's git refuses a repository in a directory owned by someone else ("dubious
# ownership"), which $RUNNER_TEMP can look like. This is a throwaway bare repo made a
# moment ago in the same command, so trusting it costs nothing.
git config --global --add safe.directory "$work/repo.git" 2>/dev/null || true

# The notes are what a downloader needs to check the file without the CI run:
# the commit, the version, the size and a checksum.
{
  echo "commit:  $sha"
  echo "apk:     $name"
  echo "bytes:   $(wc -c <"$apk")"
  echo "sha256:  $(sha256sum "$apk" | cut -d' ' -f1)"
  echo "built:   $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "run:     ${GITHUB_SERVER_URL:-https://github.com}/$repo/actions/runs/${GITHUB_RUN_ID:-}"
  if [ -n "$libs" ] && [ -s "$libs" ]; then
    echo
    echo "native libraries in this APK:"
    cat "$libs"
  fi
} >"$work/BUILD-INFO.txt"

mkdir -p "$work/$dir"
cp "$apk" "$work/$dir/$name"
cp "$work/BUILD-INFO.txt" "$work/$dir/BUILD-INFO.txt"
cd "$work"

# A worktree whose tree is exactly the branch's next content.
export GIT_DIR=$work/repo.git GIT_WORK_TREE=$work
git --git-dir="$work/repo.git" --work-tree="$work" add -f "$dir/$name" "$dir/BUILD-INFO.txt"
tree=$(git --git-dir="$work/repo.git" --work-tree="$work" write-tree)
# No parent: the branch is a slot for the newest build, not a history.
commit=$(GIT_AUTHOR_NAME="CapCraft CI" GIT_AUTHOR_EMAIL="ci@users.noreply.github.com" \
         GIT_COMMITTER_NAME="CapCraft CI" GIT_COMMITTER_EMAIL="ci@users.noreply.github.com" \
         git --git-dir="$work/repo.git" --work-tree="$work" commit-tree "$tree" \
         -m "APK $name" \
         -m "commit ${sha} - BUILD-INFO.txt has the checksum and the native libraries.")
git --git-dir="$work/repo.git" update-ref "refs/heads/$branch" "$commit"
echo "  commit $commit, tree $tree"

# `checkout` leaves the token in the remote URL, so pushing needs no credentials
# here. An explicit token is preferred when one is supplied.
remote=https://github.com/$repo.git
token=${APK_PUBLISH_TOKEN:-}
if [ -n "$token" ]; then
  remote="https://x-access-token:$token@github.com/$repo.git"
fi
# git's 'failed to push some refs' on its own says nothing. Print what git is
# configured with first: most refusals here are a credential belonging to the
# checkout, which is read-scoped and preferred over the one passed in.
# Also into the step summary: the annotation path truncates, and the job log here
# is unreadable, so the summary is the only channel that survives.
diag=${GITHUB_STEP_SUMMARY:-/dev/null}
{
echo "### push diagnostics"
echo '```'
echo "remote: $(echo "$remote" | sed -E 's#//[^@]*@#//***@#')"
echo "extraheader: $(git config --global --get-all http.extraheader 2>/dev/null | sed -E 's/(AUTHORIZATION:).*/\1 ***/' | head -2)"
echo "url.insteadOf: $(git config --global --get-regexp 'url\..*insteadof' 2>/dev/null | head -2)"
echo "token present: $([ -n "$token" ] && echo yes || echo no), length ${#token}"
} >>"$diag"

echo "--- what the remote line looks like (token redacted) ---"
echo "$remote" | sed -E 's#//[^@]*@#//***@#'
git config --global --get-all http.extraheader 2>/dev/null | sed -E 's/(AUTHORIZATION:).*/\1 ***/' || true
echo "--- refs on the server before the push ---"
git --git-dir="$work/repo.git" ls-remote "$remote" 2>&1 | head -5

if ! git --git-dir="$work/repo.git" push --force "$remote" "refs/heads/$branch:refs/heads/$branch" >"$work/push.log" 2>&1; then
  # One annotation per line: GitHub caps the message, and the reason is usually
  # the third or fourth line rather than the first.
  echo "--- push log ---"
  sed -E 's#//[^@]*@#//***@#g' "$work/push.log" | head -12 | while IFS= read -r line; do
    echo "::error title=git push::$line"
  done
  echo "push to $branch failed; the artifact upload is unaffected" >&2
  exit 1
fi
echo "$branch now holds $dir/$name"
