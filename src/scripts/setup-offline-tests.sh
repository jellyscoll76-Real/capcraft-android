#!/usr/bin/env bash
# Rebuilds the "no crates.io" verification environment for CapCraft's persistence code, so the
# tests can be run on a machine (or a sandbox) that can reach GitHub and PyPI but not crates.io,
# Maven Central or dl.google.com.
#
#   scripts/setup-offline-tests.sh [prefix]      # default /tmp/capcraft-verify
#   eval "$(scripts/setup-offline-tests.sh)"     # also prints the exports to use
#
# It installs, entirely from allowlisted hosts:
#   * a Rust toolchain (rustc + cargo) from the `rustc-bin` wheel on PyPI;
#   * a Kotlin compiler from the `kotlin-compiler` npm package, with a JDK from `jdk4py`;
#   * JUnit 4.13.2 and Hamcrest, taken from a repository that commits them in-tree;
#   * serde/serde_json and their dependencies, from their git tags, at the versions
#     src/Cargo.lock pins.
#
# Then:
#   scripts/projects-tests.sh        # the Rust persistence tests
#   scripts/kotlin-tests.sh          # the app's save-state and close-rule tests
set -euo pipefail

prefix=${1:-/tmp/capcraft-verify}
workspace=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$prefix"

say() { printf '== %s\n' "$*" >&2; }

# ── JDK ───────────────────────────────────────────────────────────────────────
if [ ! -x "$prefix/py/bin/python" ]; then
  say "python environment"
  python3 -m venv "$prefix/py"
fi
if [ ! -d "$prefix/py/lib" ] || ! ls "$prefix/py"/lib/python*/site-packages/jdk4py >/dev/null 2>&1; then
  say "JDK (jdk4py)"
  "$prefix/py/bin/pip" install --quiet --upgrade jdk4py
fi
export JAVA_HOME
JAVA_HOME=$(ls -d "$prefix"/py/lib/python*/site-packages/jdk4py/java-runtime)
export PATH="$JAVA_HOME/bin:$PATH"

# ── Rust ──────────────────────────────────────────────────────────────────────
if ! ls "$prefix/py"/lib/python*/site-packages/rust/bin/rustc >/dev/null 2>&1; then
  say "Rust toolchain (rustc-bin)"
  "$prefix/py/bin/pip" install --quiet rustc-bin
fi
RUST_BIN=$(ls -d "$prefix"/py/lib/python*/site-packages/rust/bin)
RUST_LIB=$(ls -d "$prefix"/py/lib/python*/site-packages/rust/lib)
export PATH="$RUST_BIN:$PATH"
export LD_LIBRARY_PATH="$RUST_LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# ── Kotlin ────────────────────────────────────────────────────────────────────
if [ ! -x "$prefix/kt/node_modules/kotlin-compiler/bin/kotlinc" ]; then
  say "Kotlin compiler (npm kotlin-compiler)"
  mkdir -p "$prefix/kt"
  (cd "$prefix/kt" && npm install --silent kotlin-compiler >/dev/null)
fi

# ── JUnit ─────────────────────────────────────────────────────────────────────
if [ ! -f "$prefix/jars/junit-4.13.2.jar" ]; then
  say "JUnit 4.13.2 and Hamcrest (from a repository that commits them)"
  mkdir -p "$prefix/jars" "$prefix/junit-src"
  if [ ! -f "$prefix/junit-src/.done" ]; then
    curl -fsSL --retry 3 -o "$prefix/junit-src/repo.zip" \
      "https://codeload.github.com/sanaaMadili/microservices_application/zip/refs/heads/master"
    unzip -qo "$prefix/junit-src/repo.zip" \
      "microservices_application-master/.m2/repository/junit/junit/4.13.2/junit-4.13.2.jar" \
      "microservices_application-master/.m2/repository/org/hamcrest/hamcrest-core/1.3/hamcrest-core-1.3.jar" \
      -d "$prefix/junit-src"
    touch "$prefix/junit-src/.done"
  fi
  cp "$prefix/junit-src/microservices_application-master/.m2/repository/junit/junit/4.13.2/junit-4.13.2.jar" "$prefix/jars/"
  cp "$prefix/junit-src/microservices_application-master/.m2/repository/org/hamcrest/hamcrest-core/1.3/hamcrest-core-1.3.jar" "$prefix/jars/"
fi

# ── Rust crate sources ───────────────────────────────────────────────────────
if [ ! -d "$prefix/vendor/serde-1.0.229" ]; then
  say "serde, serde_json and their dependencies at the pinned versions"
  mkdir -p "$prefix/vendor"
  fetch() {
    repo=$1 tag=$2
    name=$(basename "$repo")
    [ -d "$prefix/vendor/$name-$tag" ] && return
    say "  $repo $tag"
    # Some projects tag `1.0.229`, others `v1.0.229`: try both before giving up.
    for form in "$tag" "v$tag"; do
      if curl -fsSL --retry 2 -o "$prefix/vendor/$name-$tag.zip" \
        "https://codeload.github.com/$repo/zip/refs/tags/$form"; then
        unzip -qo "$prefix/vendor/$name-$tag.zip" -d "$prefix/vendor"
        # the archive unpacks to <name>-<form>; normalise to <name>-<tag>
        if [ ! -d "$prefix/vendor/$name-$tag" ] && [ -d "$prefix/vendor/$name-$form" ]; then
          mv "$prefix/vendor/$name-$form" "$prefix/vendor/$name-$tag"
        fi
        return
      fi
    done
    echo "could not fetch $repo $tag" >&2
    return 1
  }
  fetch serde-rs/serde 1.0.229
  fetch serde-rs/json 1.0.151
  fetch dtolnay/itoa 1.0.18
  fetch dtolnay/ryu 1.0.23
  fetch BurntSushi/memchr 2.8.3
  fetch dtolnay/zmij 1.0.23
  fetch dtolnay/proc-macro2 1.0.107
  fetch dtolnay/quote 1.0.47
  fetch dtolnay/syn 3.0.4
  fetch dtolnay/unicode-ident 1.0.24
fi

# ── Exports, for the caller ──────────────────────────────────────────────────
cat <<EOF
export PATH="$RUST_BIN:$JAVA_HOME/bin:\$PATH"
export LD_LIBRARY_PATH="$RUST_LIB\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
export CAPCRAFT_VERIFY="$prefix"
export KOTLINC="$prefix/kt/node_modules/kotlin-compiler/bin/kotlinc"
export KOTLIN_STDLIB="$prefix/kt/node_modules/kotlin-compiler/lib/kotlin-stdlib.jar"
export JUNIT_CP="$prefix/jars/junit-4.13.2.jar:$prefix/jars/hamcrest-core-1.3.jar"
EOF
