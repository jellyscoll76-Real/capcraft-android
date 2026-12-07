#!/usr/bin/env bash
# Runs a command and, when it fails, re-emits the tail of its output as GitHub check
# annotations before exiting with its status.
#
#   scripts/ci-annotate.sh "Gradle assembleDebug" ./gradlew assembleDebug --no-daemon
#
# Why: a GitHub Actions log lives on results-receiver.actions.githubusercontent.com, which some
# environments (including the one this project is developed in) cannot reach. Annotations are
# served by the ordinary API and every client can read them, so a red run that fails through this
# tells you *what* broke in the run summary, not only that step 12 exited 1.
#
# Outside CI (`GITHUB_ACTIONS` unset) the output is simply passed through.
set -uo pipefail

if [ "$#" -lt 2 ]; then
  echo "usage: $0 <title> <command> [args...]" >&2
  exit 2
fi
title=$1
shift

out=$(mktemp)
trap 'rm -f "$out"' EXIT

"$@" 2>&1 | tee "$out"
status=${PIPESTATUS[0]}

if [ "$status" -ne 0 ] && [ -n "${GITHUB_ACTIONS:-}" ]; then
  # One annotation, not forty. GitHub caps an annotation message at 500 characters, so forty
  # per-line annotations each get truncated to a fragment of a stack frame and the reader learns
  # nothing - which is what the first three versions of this script did. Instead, strip the stack
  # frames, keep the lines that look like a message, and join them into one annotation that fits.
  #
  # Gradle's useful lines are "What went wrong:", "> <error>", "e: file.kt:12:34 <error>" and
  # "Caused by:"; Rust's are "error[E0xxx]:" and the following line; a shell's is anything with
  # "error:" or "not found".
  matches=$(grep -v -E '^[[:space:]]*at (org\.|java\.|kotlin\.|jdk\.|com\.android\.)' "$out" \
    | grep -E -i 'what went wrong|^> |^e: |^error|^test .* FAILED|failures:|panicked|exception|expected|unresolved|cannot|not found|caused by|failed' \
    | grep -v -E '^\s*$' \
    | cut -c1-400)
  # The LAST matching lines, not the first. A test run compiles for ten minutes and prints its
  # one real failure at the end; taking the head of the list reported "Compiling thiserror" and
  # a passing test summary instead of the failure (run 47875996074). The first-install case is
  # still covered because a Gradle configuration failure also prints its cause last.
  message=$(printf '%s\n' "$matches" | tail -12 | tr '\n' ' ' | cut -c1-900)
  if [ -z "$message" ]; then
    message=$(tail -n 6 "$out" | tr '\n' ' ' | cut -c1-900)
  fi
  printf '::error title=%s::%s\n' "$title" "$message"
fi

exit "$status"
