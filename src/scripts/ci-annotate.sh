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
  # The cause is usually a few dozen lines *above* the stack trace that ends the output, so emit
  # from the head of the tail window rather than the last line: Gradle prints
  # "What went wrong: <the error>" before it prints 100 frames of stack.
  tail -n 120 "$out" | head -60 | while IFS= read -r line; do
    printf '::error title=%s::%s\n' "$title" "$line"
  done
fi

exit "$status"
