# Building, testing and verifying CapCraft for Android

This is the practical companion to the README's short build section. It records what each
step checks, what can be verified without a phone, and what still needs one.

## The short version

```
cd src
scripts/ffmpeg-mobile.sh aarch64-linux-android     # once; ~15–30 min
scripts/sherpa-mobile.sh aarch64-linux-android     # once; ~1 min
eval "$(scripts/mobile-env.sh aarch64-linux-android)"
cd crates/capcraft-android/android
./gradlew assembleDebug -Pcapcraft.abis=arm64-v8a
```

The APK lands at `app/build/outputs/apk/debug/app-debug.apk`, and the same build ends by
running **`verifyDebugApk`**, which refuses an APK that is missing the engine library or the
sherpa-onnx runtime for the ABI it was built for.

CI (`.github/workflows/build.yml`) does this on every push and uploads the APK as
`capcraft-arm64-debug-<sha>`.

## What each check is for

| Check | Catches | Runs where |
|---|---|---|
| `verifyDebugApk` / `verifyReleaseApk` | an APK that installs and then fails at the first speech tap (no `libsherpa-onnx-c-api.so`, no `libc++_shared.so`, no engine) | every `assemble*` |
| `CargoNdkBuild`'s `check`s | a missing or wrong-ABI sherpa directory (previously skipped silently) | every `assemble*` |
| `testDebugUnitTest` | the save-state and close/delete rules (`CloseAction`, `SaveState`) | `./gradlew testDebugUnitTest`, CI |
| `cargo test --workspace` | the engine: save ordering, last-good copy, recovery, export | CI |
| `scripts/projects-tests.sh` | `projects.rs`'s persistence tests, without crates.io | CI, or any machine |
| `scripts/kotlin-tests.sh` | the same Kotlin tests as `testDebugUnitTest`, without Maven | any machine |
| `apksigner verify` | a release signed with the debug key | `release.yml` |

## Native libraries: what "present" means

The engine's JNI library is `lib/arm64-v8a/libcapcraft_android.so`. Around it the app needs
the sherpa-onnx runtime, which `scripts/sherpa-mobile.sh` writes to
`src/vendor/sherpa-onnx/jniLibs/arm64-v8a/` and `scripts/mobile-env.sh` names through
`SHERPA_ONNX_LIB_DIR`:

- `libsherpa-onnx-c-api.so` (the C API the engine loads)
- `libonnxruntime.so` (the inference runtime)
- `libc++_shared.so` (copied from the NDK by the fetch script)

`CargoNdkBuild` copies them beside the engine library for **the ABI the directory is named
for** and fails the build if the directory is missing, if its name is not one of
`capcraft.abis`, or if the C API is absent. `verifyDebugApk` then reads the finished APK and
checks the paths again, because that is the only place the truth is final.

**Page size:** every native library is linked with `-Wl,-z,max-page-size=16384`. This is set
in `mobile-env.sh` through `RUSTFLAGS` *and* in `CargoNdkBuild` through
`CARGO_ENCODED_RUSTFLAGS` — the second variable overrides the first, so the flag has to be
present in both or a 16 KB-page phone refuses to load the library (v0.2.8 shipped exactly
that bug).

## Tests

**The app's Kotlin tests** need no device and no engine:

```
./gradlew testDebugUnitTest
```

They cover the two rules that matter for data safety: a failed save is never followed by
deleting the project, and a project left empty moves to the Trash rather than being deleted.

**The engine's Rust tests** need a full checkout with crates.io available:

```
cd src && cargo test --workspace
```

Tests that need a real encoder skip themselves when FFmpeg is not linked.

**`scripts/projects-tests.sh`** compiles `concat-host/src/projects.rs` on its own against
serde and serde_json fetched from git tags, and runs its tests — for machines (like the one
this was written on) that can reach GitHub but not crates.io. It covers save ordering, the
last-good copy, recovering a damaged project, and restoring a recovery.

**`scripts/kotlin-tests.sh`** does the same for the app's Kotlin tests: it lifts
`CloseAction` and `SaveState` out of `EditorViewModel.kt` as they are in the tree, compiles
them with `app/src/test`, and runs JUnit. Use it where Gradle cannot resolve Maven Central.
On a working machine, `./gradlew testDebugUnitTest` is the same tests with the real classpath.

### Without a network at all

`scripts/setup-offline-tests.sh [prefix]` builds the whole verification environment — a JDK,
`rustc`/`cargo`, `kotlinc`, JUnit, and the vendored serde stack — under `prefix` (default
`/tmp/capcraft-verify`), and prints the `export`s to use it:

```
eval "$(scripts/setup-offline-tests.sh /tmp/capcraft-verify)"
scripts/projects-tests.sh
scripts/kotlin-tests.sh
```

It downloads from PyPI, npm and GitHub, so it needs those but not crates.io, Maven Central or
an Android SDK. It is how the numbers in `docs/PERFORMANCE.md` were produced. `prefix` is
safe to keep: a later run reuses what is already there.

`projects-tests.sh` puts its scratch crate under `target/projects-tests`, which git ignores
(it declares its own empty `[workspace]` so cargo will run it there); pass a directory to put
it elsewhere.

## What has *not* been verified

This is the honest list, as of this change:

- **No APK has been built in this environment.** The sandbox has no Android SDK, no NDK, no
  JDK, and no route to Maven Central, `dl.google.com`, `crates.io` or
  `static.rust-lang.org`. The Gradle and Gradle-plugin changes in this branch have therefore
  **not been compiled** — they are written against the versions in
  `gradle/libs.versions.toml` and need a CI run to confirm.
- **No device run.** Installation, first launch, save-state display, the close-on-failure
  sheet, export publication and rollback are all unexercised on hardware.
- **The Rust persistence tests were run** (17/17) under a real `rustc` 1.100.1, against the
  exact serde versions in `Cargo.lock`, via `scripts/projects-tests.sh`.
- **The Kotlin unit tests were run** (8/8) under `kotlinc` 2.5.0 with JUnit 4.13.2, on the
  extracted `CloseAction`/`SaveState` declarations. The files themselves were also parsed:
  no syntax errors in any edited Kotlin file.
- **The sherpa-onnx archive layout** (`jniLibs/<abi>/*.so` at the archive root) could not be
  re-confirmed: the release asset redirects to `objects.githubusercontent.com`, which this
  environment cannot reach. The existing fetch script already assumed this layout, and its
  output path is what `verifyDebugApk` checks in CI.

## Troubleshooting

**"No sherpa-onnx runtime at …"** — run `scripts/sherpa-mobile.sh aarch64-linux-android`,
then re-`eval` `mobile-env.sh`. The build now stops here instead of shipping an APK without
speech.

**"cargo built no libcapcraft_android.so for x86_64"** — you asked for ABIs the phone runtime
does not cover (sherpa publishes `arm64-v8a` and `x86_64`; a two-ABI build needs both
directories). Build one ABI at a time until multi-ABI staging is exercised.

**"SHERPA_ONNX_LIB_DIR points at ABI 'x86_64', not one of …"** — the environment still names
the previous target's directory; re-`eval` `mobile-env.sh` for the target you are building.

**Gradle configuration cache errors after editing `build.gradle.kts`** — the file registers
tasks in `onVariants`, which is configuration-cache compatible, but a stale cache from a
different AGP version should be cleared once: `./gradlew --stop && rm -rf .gradle/configuration-cache`.
