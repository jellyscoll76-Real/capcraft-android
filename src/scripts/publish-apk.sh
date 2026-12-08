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

cp "$apk" "$work/$name"
cd "$work"

# A worktree whose tree is exactly the branch's next content.
export GIT_DIR=$work/repo.git GIT_WORK_TREE=$work
git --git-dir="$work/repo.git" --work-tree="$work" add -f "$name" BUILD-INFO.txt
tree=$(git --git-dir="$work/repo.git" --work-tree="$work" write-tree)
# No parent: the branch is a slot for the newest build, not a history.
commit=$(GIT_AUTHOR_NAME="CapCraft CI" GIT_AUTHOR_EMAIL="ci@users.noreply.github.com" \
         GIT_COMMITTER_NAME="CapCraft CI" GIT_COMMITTER_EMAIL="ci@users.noreply.github.com" \
         git --git-dir="$work/repo.git" --work-tree="$work" commit-tree "$tree" -m \
         "APK $name
commit ${sha} - BUILD-INFO.txt has the checksum and the native libraries.")
git --git-dir="$work/repo.git" update-ref "refs/heads/$branch" "$commit"
echo "  commit $commit, tree $tree"

# `checkout` leaves the token in the remote URL, so pushing needs no credentials
# here. An explicit token is preferred when one is supplied.
remote=https://github.com/$repo.git
if [ -n "${GITHUB_TOKEN:-}" ]; then
  remote="https://x-access-token:$GITHUB_TOKEN@github.com/$repo.git"
fi
git --git-dir="$work/repo.git" push -q --force "$remote" "refs/heads/$branch:refs/heads/$branch"
echo "$branch now holds $dir/$name" 2>/dev/null || echo "$branch now holds $name"
