#!/usr/bin/env bash
# Runs the app's unit tests for the code that needs no Android, no Compose and no device: the
# save-state rules and the close/delete decision. Intended for a machine (or sandbox) without
# Maven Central, where `./gradlew testDebugUnitTest` cannot resolve its classpath.
#
#   scripts/kotlin-tests.sh
#
# It compiles the two declarations under test from the app's EditorViewModel.kt as they are in
# the tree - not a copy that could drift - together with app/src/test, and runs them with JUnit.
# On a normal machine, `./gradlew testDebugUnitTest` is the same tests with the real classpath
# and is what CI runs; this is the fallback that makes the results reproducible anywhere.
#
# Needs the environment scripts/setup-offline-tests.sh builds:
#   eval "$(scripts/setup-offline-tests.sh)"
set -euo pipefail

workspace=$(cd "$(dirname "$0")/.." && pwd)
app=$workspace/crates/capcraft-android/android/app/src
: "${CAPCRAFT_VERIFY:?run: eval \"\$(scripts/setup-offline-tests.sh)\" first}"
: "${KOTLINC:=$CAPCRAFT_VERIFY/kt/node_modules/kotlin-compiler/bin/kotlinc}"
: "${KOTLIN_STDLIB:=$CAPCRAFT_VERIFY/kt/node_modules/kotlin-compiler/lib/kotlin-stdlib.jar}"
: "${JUNIT_CP:=$CAPCRAFT_VERIFY/jars/junit-4.13.2.jar:$CAPCRAFT_VERIFY/jars/hamcrest-core-1.3.jar}"

out=$CAPCRAFT_VERIFY/kotlin-out
rm -rf "$out" && mkdir -p "$out"

# The declarations under test, lifted from the file that owns them. Extraction is by matching
# the declaration keyword and its braces, so a change to the doc comments cannot break it -
# and a change to the *code* is what the tests then run against.
python3 - "$app/main/java/io/github/artcraftandroid/capcraft/ui/editor/EditorViewModel.kt" \
  > "$out/UnderTest.kt" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()

def decl(text, needle):
    i = text.index(needle)
    j = text.index('{', i)
    depth = 0
    for k in range(j, len(text)):
        if text[k] == '{':
            depth += 1
        elif text[k] == '}':
            depth -= 1
            if depth == 0:
                return text[i:k + 1]
    raise SystemExit(f"{needle} has no closing brace")

print('package io.github.artcraftandroid.capcraft.ui.editor')
print()
print("// Lifted from EditorViewModel.kt by scripts/kotlin-tests.sh; if this is stale, the")
print("// extraction broke, not the tests.")
print(decl(src, 'enum class CloseAction'))
print()
print(decl(src, 'sealed interface SaveState'))
PY

echo "== compile =="
"$KOTLINC" -nowarn -cp "$JUNIT_CP" -d "$out/classes" \
  "$out/UnderTest.kt" "$app"/test/java/io/github/artcraftandroid/capcraft/ui/editor/*.kt

echo "== run =="
java -cp "$JUNIT_CP:$out/classes:$KOTLIN_STDLIB" org.junit.runner.JUnitCore \
  io.github.artcraftandroid.capcraft.ui.editor.CloseActionTest \
  io.github.artcraftandroid.capcraft.ui.editor.SaveStateTest \
  io.github.artcraftandroid.capcraft.ui.editor.KeyNavigationTest
