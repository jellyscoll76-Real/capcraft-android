# Dependency licence audit

**Date:** 2026-12-07 · **Baseline:** `cf85e26` · Companion to `DEPENDENCY_LICENSE_AUDIT`'s parent,
`docs/OPEN_SOURCE_EDITOR_RESEARCH.md`.

Two questions are answered here: (1) is CapCraft's **current** licence position sound, and (2)
what would each *candidate* from the research cost in licence terms?

> **Not legal advice.** These are engineering notes to take to counsel, which the project has
> already agreed to do before 1.0 (`docs/LICENSING-RVM.md`).

---

## 1. CapCraft's own position

| Fact | Evidence |
|---|---|
| The app is **AGPL-3.0-or-later** | `src/Cargo.toml:9` `license = "AGPL-3.0-or-later"`; root `LICENSE` is the AGPL-3.0 text; `NOTICE.md` says so |
| The licence text ships **in the APK** and is readable in-app | `HomeScreen.kt:1211-1218` lists `LICENSE.txt`, `NOTICE.md`, `THIRD_PARTY_NOTICES.md`, icon licences, and the GPL text; `build.gradle.kts` copies them into `licences/` |
| The app tells the user where the source is | `HomeScreen.kt:1171` "the source, as the licence asks of every copy handed on" |

**What AGPL-3.0 requires of a distributed Android app** (summary, for counsel to confirm):

1. **Source availability (§13/§6).** Anyone who receives the APK must be able to get the
   corresponding source. Shipping the notices and a source pointer satisfies this *only if* the
   pointer actually resolves from the release. **Open item: the release builds must carry a URL/env
   that points at the matching source tag.** This audit found the licence screen and the notice but
   did not find a release-time check that the pointer is present and correct.
2. **§13 network clause.** Irrelevant to an offline-capable editor with no server component, but it
   becomes relevant the moment CapCraft adds any hosted service. Worth stating in the release
   checklist.
3. **Anti-DRM / anti-tivoisation (§6).** If CapCraft ever ships on a locked-down device where users
   cannot install modified builds, that clause needs attention. Not applicable to a sideloaded or
   Play-distributed app.
4. **No additional restrictions.** AGPL-3.0 forbids adding terms that restrict the freedoms it
   grants. **This matters for redistributed model files** (see §4).

## 2. What is currently bundled

Read from `NOTICE.md`, `build.gradle.kts` and `Cargo.lock`. All Apache-2.0 / MIT / ISC / MPL-2.0 /
BSD — **all one-way compatible with AGPL-3.0**.

| Component | Licence | Notes |
|---|---|---|
| Rust dependencies (`concat-*` crates' trees) | MIT / Apache-2.0 / BSD / ISC / MPL-2.0 / Zlib, per crate | Generated into `THIRD_PARTY_NOTICES.md` by the build |
| `ffmpeg-the-third` / `ffmpeg-sys-the-third` | **WTFPL** (the bindings crate) | Permissive. Not the same as FFmpeg's own licence; see §3 |
| FFmpeg (Android build) | **LGPL-2.1-or-later** — no `--enable-gpl` in `scripts/ffmpeg-mobile.sh` | Verified: `common` flags contain no `--enable-gpl`/`--enable-nonfree`; build is `--enable-static --disable-shared --enable-pic`, LGPL components only (`--enable-zlib`, `--enable-jni --enable-mediacodec`) |
| sherpa-onnx | Apache-2.0 | Also ships ONNX Runtime and `libc++_shared.so` — see §3 |
| UniFFI | MPL-2.0 | MPL is file-level copyleft; must remain separable. It is (separate crate, dynamically nothing — it is compiled in, but MPL does not reach other files) |
| Lucide, Material Symbols, JNA, Kotlin stdlib, AndroidX/Compose | ISC / Apache-2.0 | Notices shipped |

**Gap found:** `NOTICE.md` names `libsherpa-onnx-c-api`, ONNX Runtime and `libc++_shared.so` only
implicitly ("running the speech-enhancement model"). ONNX Runtime is **MIT** and `libc++_shared.so`
is **Apache-2.0 with LLVM exceptions**; both are redistributed inside the APK and should be named
explicitly in `NOTICE.md`. Small, worth doing.

**RVM model (GPL-3.0).** Already handled: the text ships (`assets/LICENSE-GPL-3.0.txt`), the
licence screen lists it, and `docs/LICENSING-RVM.md` records that it is **downloaded, not bundled**,
with a pinned SHA-256. That position is correct: shipping GPL-3.0 *text* is fine; shipping GPL-3.0
*code* statically linked into the app would make the app GPL-3.0 (which AGPL-3.0 allows, but it
changes the app's licence and would have to be disclosed).

## 3. FFmpeg: the position that matters most

FFmpeg is the only large native component whose licence could actually bite, and the current build
is **safe**:

- `scripts/ffmpeg-mobile.sh` configures with no `--enable-gpl`, no `--enable-nonfree`, and no
  GPL-only external libraries. The resulting build is **LGPL-2.1-or-later**.
- **LGPL compliance with static linking** requires giving users the ability to relink the
  application against a modified FFmpeg. With a **statically linked** FFmpeg inside
  `libcapcraft_android.so` (which is what this build does: `--enable-static --disable-shared`),
  the LGPL §6 route that people usually rely on is to **provide the object files / a buildable
  source bundle** so recipients can relink. **Open item:** the release pipeline should publish (a)
  the exact FFmpeg configure line and source version, and (b) either a relinkable object or a
  documented, reproducible rebuild path. Today the build script is reproducible, which is the
  substance of the obligation, but it is not stated as a release step.
- Because the app is **AGPL-3.0**, which is *stronger* than the LGPL's copyleft, the practical
  conflict is small: all source is available anyway. The remaining LGPL obligation is the
  **relinkability** of the FFmpeg portion, not the disclosure of CapCraft's source.
- **Never add a GPL-only FFmpeg component** (e.g. `--enable-gpl`, `libx264`, `libvpx` in some
  configurations) to the **Android** build without accepting GPL-3.0 for the whole app. The desktop
  builds may differ; the Android one must not.

**`FFMPEG_DIR`-based builds and the `ffmpeg-the-third` bindings**: the bindings crate is WTFPL and
imposes nothing. Only FFmpeg's own licence matters.

## 4. Candidates, assessed for licence risk

| Candidate | Licence | Compatible with AGPL-3.0 app? | If statically linked into the engine? | Attribution / redistribution duty |
|---|---|---|---|---|
| **Media3 / Transformer** | Apache-2.0 | **Yes** | Yes; must ship licence + NOTICE | Include Apache-2.0 text and any `NOTICE` file |
| **OpenCV** | Apache-2.0 | **Yes** | Yes | Licence text; some modules (e.g. SIFT patent history, `xfeatures2d`) are **NOT in the main licence** — `opencv-contrib` extras can be Apache with patent clauses. Use `opencv` core/`imgproc`/`video` only, and record the exact modules |
| **OpenColorIO** | BSD-3-Clause | **Yes** | Yes | Retain copyright notice |
| **libplacebo** | **LGPL-2.1 only** | Yes, if dynamic + relinkable | **Static linking is the problem** — §6 of LGPL needs relinkability. Static libplacebo inside `libcapcraft_android.so` requires shipping objects or a rebuild path, same as FFmpeg | Licence text; relink provision |
| **libvips** | LGPL-2.1-or-later | Yes, same caveat | Same caveat; **plus** it would drag glib/GIO, each with their own licences (LGPL-2.1+) | Multiple licence texts |
| **MLT framework** | LGPL-2.1 (framework) | Yes *if* dynamic; **modules may be GPL-2** | Not realistic to link statically | Would require a full compliance bundle |
| **Kdenlive / Shotcut** | GPL-2.0+ | Yes as an app | **No** — static link makes the engine GPL-2.0, which is **incompatible with AGPL-3.0** in one direction (GPL-2.0-only cannot be combined with AGPL-3.0) | Not usable |
| **Blender** | GPL-2.0+ (some GPL-3) | Yes as an app | **No** | Not usable |
| **Natron** | GPL-2.0 | Yes as an app | **No** | Not usable |
| **GIMP** | GPL-3.0+ | Yes as an app | **No** | Not usable |
| **GEGL** | LGPL-3.0+ | Yes | Possible but heavy; LGPL-3 static still needs relink provision | Not recommended |
| **Krita** | GPL-3.0+ (some LGPL) | Yes as an app | **No** | Not usable |
| **darktable** | GPL-3.0 | Yes as an app | **No** | Not usable |
| **OpenFX** (headers) | BSD-3-Clause | Yes | N/A (header only) | Keep notice |
| **OpenTimelineIO** | Apache-2.0 | Yes | Yes (C++ lib) or reimplement the JSON in Rust | Apache-2.0 text |
| **zaitxcode/opencut** | MIT | Yes | Yes | MIT notice |
| **OpenCut-app/OpenCut** | MIT | Yes | Not Android | — |

**The GPL-2.0 vs AGPL-3.0 trap**, stated once because it is the one that will catch someone:
**GPL-2.0-only code cannot be combined with AGPL-3.0 code** (GPL-2.0's "or later" allows upgrade to
GPL-3.0, but not to AGPL-3.0; only GPL-3.0 is one-way compatible with AGPL-3.0). MLT's GPL-2
modules, Natron (GPL-2.0) and Blender's GPL-2.0 parts are therefore **not** usable in the engine
even though CapCraft is itself copyleft. Only GPL-**3**-compatible licences combine cleanly.
(This does not change the recommendation — those projects are desktop-only anyway — but it is the
reason a "we're GPL too, so it's fine" argument would be wrong.)

## 4.1 Two ONNX Runtimes in one binary, and what it means for testing

Found while repairing CI, so it is recorded here rather than only in the commit log: the
workspace links **two independent ONNX Runtime builds into a single test binary**, and both
bundle protobuf. The linker refuses it.

```
rust-lld: error: duplicate symbol:
  google::protobuf::UnescapeCEscapeSequences(char const*, char*)
```

The two paths, both read from `Cargo.toml`:

| Path | Where | What it links |
|---|---|---|
| `concat-speech` → `sherpa-onnx` (desktop Unix) | `concat-speech/Cargo.toml:50` | k2-fsa's **static** build, described in that file as "linked statically on the desktop Unixes" with "onnxruntime folded into" it |
| `concat-speech` → `concat-host` → `concat-vision/infer` → `ort` | `concat-speech/Cargo.toml:10`, `concat-host/Cargo.toml:26` | `ort` with `download-binaries`, i.e. a second, separate ONNX Runtime |

So `concat-speech` and `capcraft-android` (which depends on both directly) cannot produce a
host test binary on Linux. That is a **build-graph** problem, not a licensing one — but it has a
licensing dimension worth stating, because it is the reason a naive "just add an ONNX feature"
will fail:

- Both runtimes are **MIT**, and protobuf is **BSD-3-Clause**; nothing here is a licence
  conflict. It is a *duplicate definition* conflict.
- It does, however, mean the project cannot say "ONNX Runtime (MIT) in `NOTICE.md`" as a single
  line if two builds ship: **each bundled copy needs its own attribution and version**, and
  `ort`'s `download-binaries` fetches a different version from the one k2-fsa folded in.

**What would actually fix it** (none of it done here — it is a dependency-graph change that
needs testing on Android, iOS, macOS, Windows and Linux, not a CI patch):

1. `ort` with **`load-dynamic`** for the host, so the runtime is `dlopen`ed at first use and its
   protobuf symbols are never part of the link. `concat-vision/Cargo.toml:60` already does
   exactly this for Intel Macs (with `api-23`), so the pattern and its caveats are in the codebase.
2. Or sherpa-onnx **`shared`** on desktop Unix, as it already is on Windows/Android/iOS — the
   `.so` carries its own protobuf. `concat-speech/src/tts.rs:46` uses sherpa unconditionally, so
   this also changes how `OfflineTts` is found at runtime.
3. Or accept the split and keep the exclusion now in CI, which is what the workflow does.

Until one of those is done and verified, **the 77 tests in `capcraft-android` and the whole of
`concat-speech` do not run in CI on any platform** — the workflow excludes them explicitly and
says so in a comment, rather than hiding it.

## 4.2 The GPL encoder in the test build, and why it does not reach the APK

A consequence of §4 that came out of the CI repair and deserves to be written down before someone
finds `--enable-gpl` in a script and assumes the worst.

**The problem.** The engine's encoder selection (`concat-media/src/encode.rs`, `encoders`) lists
`libx264` first for H.264 on a desktop Linux. 29 engine tests encode a small clip and read it back
to exercise the reader pool, prefetch and probe; without an encoder they fail at
`expect("the linked FFmpeg encodes h264")`. A **pure-LGPL** FFmpeg contains no encoder at all that
desktop Linux can use: `libx264`, `h264_nvenc`, `h264_qsv` and `h264_amf` are all external.

**Why the shipped build must not gain one.** x264 is **GPL-2.0**, and per §4 GPL-2.0-only cannot be
combined with AGPL-3.0. Adding x264 to the phone build would make the app undistributable in the
form it is now licensed. The mobile build stays as it is: `scripts/ffmpeg-mobile.sh` has no
`--enable-gpl`, and the Android branch has no path to one.

**The resolution.** `FFMPEG_GPL_TESTS=1` adds `--enable-gpl --enable-libx264 --enable-libx265`
**inside the `x86_64-unknown-linux-gnu` arm only**, off by default, and CI sets it for the job that
runs the tests. Assessment:

| Question | Answer |
|---|---|
| Is the resulting binary distributed? | No. It is built in a CI job and discarded with the runner. |
| Can the phone build pick it up? | No — the flag is read in one `case` arm that Android and iOS never enter, and the Android FFmpeg is cached from a *different* invoke. A reader can check this with `grep -n FFMPEG_GPL_TESTS scripts/ffmpeg-mobile.sh`. |
| Does it change what LGPL obligations apply? | No. LGPL-2.1 §6's relink provision is about the shipped artifacts. |
| Is GPL-2.0 vs AGPL-3.0 still a live trap? | Yes, for anything that *ships*. This is the one place GPL code is compiled, and it is test-only. |

**If this ever needs to change**, the alternative is a test-only encoder without the GPL — FFmpeg's
own `mpeg4` or `mjpeg` encoder is built in and LGPL — but that means the tests would exercise a
different encoder than users do, so the current arrangement (same encoder family, discarded
binary) tests more of what actually ships.

## 5. Obligations the project should add to the release checklist

Concrete, small, and currently missing:

1. **Name ONNX Runtime (MIT) and `libc++_shared.so` (Apache-2.0 with LLVM exception)** in
   `NOTICE.md` beside sherpa-onnx.
2. **FFmpeg relink provision**: publish the configure line, version and a reproducible rebuild
   path (or object files) as a release artifact.
3. **AGPL §13 source pointer check**: assert at build time that the release carries a resolvable
   source URL for the exact tag.
4. **Model files**: keep the existing practice of *downloading* GPL-licensed models rather than
   bundling them, and record each model's licence and hash (`docs/LICENSING-RVM.md` is the model).
5. **No new dependency without a row** in this table, added in the same pull request.

## 6. What was verified vs inferred

| Claim | Basis | Confidence |
|---|---|---|
| Android FFmpeg build has no `--enable-gpl` | Read `scripts/ffmpeg-mobile.sh:53-63` | **High** |
| App is AGPL-3.0-or-later | `src/Cargo.toml:9`, `LICENSE`, `NOTICE.md` | **High** |
| Licence texts ship in the APK | `HomeScreen.kt:1211-1218` + `build.gradle.kts` copy step | **High** |
| GPL texts listed for RVM | `HomeScreen.kt:1219`, asset present | **High** |
| LGPL static-linking relink obligation | Standard reading of LGPL-2.1 §6 | **Medium** — counsel should confirm the specific route |
| GPL-2.0-only incompatible with AGPL-3.0 | FSF licence-compatibility guidance | **Medium** — counsel should confirm |
| Candidate licences | Each project's own repository / site | **High** |
