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
  clean=$(grep -v -E '^[[:space:]]*at (org\.|java\.|kotlin\.|jdk\.|com\.android\.)' "$out")

  # Two tiers, because "does this line mention a problem" is not the same as "this line IS the
  # problem". A `cargo test --workspace` prints dozens of "test result: ok" summaries around the
  # one that is not ok; the loose tier matched those and reported them as the failure (run
  # 47878603423). The strict tier only accepts lines that cannot be anything else, and the loose
  # tier is used only when the strict one finds nothing.
  strict=$(printf '%s\n' "$clean" \
    | grep -E -i 'FAILED|^failures:|^error(\[|:)|^ *panicked|what went wrong|^e: |undefined symbol|duplicate symbol|test result: FAILED|failures:$' \
    | grep -v -E '^\s*$' | cut -c1-400)
  if [ -n "$strict" ]; then
    # Drop the "test result: ok" lines before taking a suffix. A suite that has finished prints
    # dozens of them, and ten of those is a full window that says nothing: run 47895639233 ended
    # on "error: 4 targets failed" and the annotation showed only passing summaries. Keeping the
    # failures and the summary lines still leaves the count in "ok. N passed" visible if needed.
    message=$(printf '%s\n' "$strict" \
      | grep -v -E 'test result: ok' \
      | tail -10 | tr '\n' ' ' | cut -c1-900)
  else
    loose=$(printf '%s\n' "$clean" \
      | grep -E -i '^> |caused by|^test .* FAILED|exception|expected|unresolved|cannot|not found|failed' \
      | grep -v -E '^\s*$' | cut -c1-400)
    message=$(printf '%s\n' "$loose" | tail -10 | tr '\n' ' ' | cut -c1-900)
  fi
  if [ -z "$message" ]; then
    message=$(tail -n 6 "$out" | tr '\n' ' ' | cut -c1-900)
  fi
  printf '::error title=%s::%s\n' "$title" "$message"
fi

exit "$status"
