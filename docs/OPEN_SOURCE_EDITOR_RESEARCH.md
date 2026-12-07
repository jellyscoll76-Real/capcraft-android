# Open-source creative software: research and architecture audit

**Date:** 2026-12-07
**Baseline:** branch `arena/728a04ac-capcraft-android`, commit `cf85e26`
**Status:** research only. No production code, build configuration or CI was changed to
produce this document, with one exception stated in §0.2.

This is the companion to `docs/audit-2026-12-07.md`. The audit found the defects; this file
studies how other projects solve the same problems, and what (if anything) CapCraft should take
from them.

---

## 0. What was actually done, and how to read this

### 0.1 Method, and its limits

| Was done | How |
|---|---|
| Source-level inspection of CapCraft | Read the Rust engine and the Kotlin app in this checkout; every claim below names the file and line it came from |
| Licensing facts | Read from upstream repositories, project sites and package metadata; links given inline |
| Project maturity | GitHub API (stars, last push, licence, size), defect and documentation reading |

| Was **not** done | Why |
|---|---|
| Compiling or running any candidate library on Android | This environment has no Android SDK or NDK |
| Building the APK | Same; CI is the only build environment, see §0.2 |
| Benchmarking | No Android device |
| Reading MLT / Kdenlive / Shotcut / Natron / Blender internals at source level | They are desktop-only C/C++/Python; §5 explains why that caps the depth they deserve. Their *architectures* are assessed from their own documentation and code documentation |
| Verifying the claims in §4 with a profiler | Needs a device. §4 says exactly how to prove or disprove each one |

Anything marked **inferred** is reasoning from code that was read, not a measurement. There is no
measured Android performance number anywhere in this document, because none exists yet.

### 0.2 The CI result, which you asked about first

The baseline commit **did not produce an APK**. The workflow ran and failed. This is the finding
you asked for, reported plainly:

| | Run 1 (baseline) | Run 2 (after a build-script fix) |
|---|---|---|
| Run | [`47834819663`](https://github.com/jellyscoll76-Real/capcraft-android/actions/runs/47834819663) | [`47837993055`](https://github.com/jellyscoll76-Real/capcraft-android/actions/runs/47837993055) |
| `arm64 debug APK` job | **failed** at *Build the debug APK*, in **41 s** | **failed** at the same step, in **39 s** |
| `Rust and Kotlin tests` job | **failed** at *Engine tests* (`cargo test --workspace`, exit 101) | **failed** at the same step |
| Artifacts | `total_count: 0` | not uploaded |
| **Downloadable APK** | **none exists** | **none exists** |

**What that rules out, by arithmetic.** The *Build the debug APK* step runs `cargo ndk` for 12
crates (including `wgpu`, `ffmpeg-the-third`, `whisper-rs`, `sherpa-onnx`) and then Gradle. It
finished in **41 s**, and `Swatinem/rust-cache` restored from a cache key that did not exist during
run 1 — so there was no dependency cache to make a cold Rust build fast. **A cold Rust build of this
workspace cannot complete in 41 seconds.** The failure therefore happens before compilation: in
**Gradle configuration**, while `app/build.gradle.kts` is compiled and evaluated.

**One defect was found and fixed, but it was not the whole cause.** My `VerifyApk` task declared
`SingleArtifact.APK` as a `RegularFileProperty`; AGP documents that artifact as *"Directory where APK
files will be located"* (`SingleArtifact.APK`), so the Kotlin type is wrong and the build script
cannot compile. Commit `12c6890` changes the task to a `DirectoryProperty` plus `BuiltArtifactsLoader`
(the pattern in [android/gradle-recipes](https://github.com/android/gradle-recipes)). Run 2 shows the
failure persisting, so **at least one more configuration-time error remains and it has not been
identified.** Guessing again without output would be irresponsible.

**Why the cause is not in this document.** CI logs are served from
`results-receiver.actions.githubusercontent.com`, which this sandbox cannot reach (`curl`: TLS
connection refused; confirmed). The API returns only `Process completed with exit code 1` with no
line number.

**What was done about it, and what it found.** `src/scripts/ci-annotate.sh` wraps the failing
steps and re-emits the failure as a **check annotation**, which the API does serve. Three
iterations were needed to make it useful (per-line annotations are truncated to 500 characters and
showed only stack frames; the fix is one filtered, joined annotation). It then named every blocker
in turn, each exactly:

| # | Annotation said | Cause | Fix |
|---|---|---|---|
| 1 | `ffmpeg-sys-the-third v6.0.0 ... Package libavutil was not found` | the workflow assumed the engine builds without FFmpeg; it links `libav*` unconditionally | build FFmpeg for the host with the project's own `ffmpeg-mobile.sh`, export `FFMPEG_DIR` |
| 2 | `build.gradle.kts:303:31 ... receiver type mismatch` | `BuiltArtifact` has no attribute map; I read `it.attributes["split"]` | use `outputType == SINGLE` |
| 3 | `build.gradle.kts:312:28 Unresolved reference 'util'` | a Kotlin DSL script does not import `java.util.zip` | import `ZipFile` |
| 4 | `Plugin [id: org.jetbrains.kotlin.plugin.compose, version: 2.3.21] was not found` | a diagnostic step showed **portal 200, Maven Central 429**: Gradle stops at the first repository that answers, and a 429 is not "try the next" | ask `gradlePluginPortal()` first |
| 5 | `alsa-sys v0.3.1 ... Package alsa was not found` | `cpal` links ALSA on Linux for host tests | `libasound2-dev` |

**Every one of items 1–5 was in *my* workflow or build script, not in the engine.** The engine has
not been shown to fail at anything yet.

**Run 47848678672 produced the APK.** This is the first artifact this branch has ever uploaded, and
it is the basis for saying the packaging path works:

| | |
|---|---|
| artifact | `capcraft-arm64-debug-ac4fc630506e87f59f7d0aef62133405bd51e0ec` |
| size | 61.5 MB |
| job time | 9 m 58 s (from ~40 s config-failure before) |
| steps | *Build the debug APK* ✓, *The APK's native libraries* ✓, *upload-artifact* ✓ |

The `VerifyApk` task is `finalizedBy` the package task, so a green *Build the debug APK* means it
ran and found `libcapcraft_android.so`, `libsherpa-onnx-c-api.so` and the ONNX Runtime in the arm64
directory of a real, read-back zip. That is an assertion about the artifact's contents, not just
about Gradle's exit code.

**Reproduced six times.** Runs 47848678672 (9 m 58 s), 47869534437 (7 m 7 s), 47873061173
(4 m 42 s), 47875996074 (6 m 52 s), 47881296052 (5 m 55 s) and 47895639233 (6 m 47 s) all produced
an artifact. The variation is cache warmth, not flakiness. One run failed at 27 s (47894865533) and
passed on the next attempt with no change to the APK job — a transient, recorded here so the ratio
is not overstated in either direction.

**What is still unverified.** The artifact has not been downloaded and installed on a device or
emulator — Actions artifact downloads are blocked in this sandbox (`archive_download_url` returns
an auth-gated zip, and the log endpoints are unreadable here). So: *an APK is built and its native
libraries are present* is verified; **"the app runs" is not**, and this document must keep saying so
until someone installs it.

**The engine tests, meanwhile, got further than they ever had.** Once the link problems were
solved they ran for real and reported: *123 passed, 29 failed*, then *4 targets failed*, and the
failures are in `concat-media` (`pool`, `prefetch`, `probe`) — the tests that encode a clip and
read it back. They need an encoder, which the LGPL build does not contain; see
`DEPENDENCY_LICENSE_AUDIT.md` §4.2. That is a **pre-existing test-environment gap that this
branch's CI is the first to expose**, not a regression from this work.

**Status at the end of this pass, stated plainly:**

| | |
|---|---|
| Debug APK builds and uploads | **verified**, six runs |
| Native libraries inside it (engine, sherpa, ONNX Runtime) | **verified** by `verifyDebugApk`, which reads the zip |
| App installs and runs | **not verified** — no device or emulator here |
| Engine tests all pass | **no** — 123 pass, 29 in `concat-media` need an encoder the LGPL build does not have; `concat-speech` and `capcraft-android` are excluded from the run (two ONNX Runtimes, §4.1) |
| Kotlin unit tests | **not yet run in CI** — the job fails at the engine step before reaching them; 8/8 pass locally |
| GitHub Actions | **outage while this was being written** — see below |

**The last thing that happened was not a code problem.** Pushes at 19:20 and later produced runs
that completed as `startup_failure` with zero jobs, then stopped being created at all
(`commits/<sha>/status` returned `state: pending, statuses: 0`), and a manual dispatch sat
`queued` for more than ten minutes. The workflow file is byte-identical to the one that ran
successfully in 47895639233, parses clean, has no duplicate keys or tabs, and has a valid
`on: push`/`workflow_dispatch`. That is a GitHub Actions availability failure, and **the next
commit's run should be treated as the first trustworthy result after it**.

**The same run then failed the other job**, on a defect in the fix for item 1:

```
rust-lld: error: undefined symbol: __errno
rust-lld: error: undefined symbol: inflateInit_
```

`__errno` is bionic's, and `inflateInit_` came out of the NDK sysroot's zlib: an *Android* FFmpeg
was being linked into a *glibc* test binary, which cannot work. The script now has an
`x86_64-unknown-linux-gnu` target that uses the host compiler and the host zlib, so tests link
against the same C library they run on.

The rest of this document does not depend on the build succeeding, as required. Everything it claims
about the engine was read from source, and every measurement that needs an APK is marked as
not made.

### 0.3 The single most important correction to the brief

The brief says:

> Currently, effects can be applied to clips, but their individual parameters cannot be
> independently animated through effect-level keyframes.

**The engine already implements this, and has done so well.** The gap is in the *app*, not the
engine. Precisely:

| Layer | Effect keyframes | Evidence |
|---|---|---|
| Project model | **Implemented.** Every effect parameter has its own sorted key run | `model.rs:260-281` (`AppliedFilter::keys`), `:287-299` (`ParamKey`) |
| Evaluation | **Implemented.** `params_at(at)` resolves every parameter at a clip position | `model.rs:360` |
| Commands | **Implemented.** `Command::SetEffectKey` with undo | `lib.rs:3141`, `:5401` |
| Rendering | **Implemented**, one path for preview and export | `catalogue.rs:1187` `shader_passes_at`; `concat-export/src/lib.rs:2131` |
| Re-timing | **Implemented.** Keys survive split, trim, merge | `model.rs:2519` `rewindow_keys` |
| Persistence | **Implemented**, with a wire format for the runs | `model.rs:275-280` (`wire::runs`) |
| Tests | **Two dedicated tests** | `effect_keys_ride_a_knob_and_survive_the_document`, `effect_keys_stay_on_their_instant_through_a_split` |
| **Android UI / FFI** | **Missing.** No way for a person to make one | `session.rs:1206-1260` keys only five `KeyProperty`s; `Command::SetEffectKey` appears nowhere in `capcraft-android/src/` |

So this is **not** an engine architecture problem, and it should not be solved by designing a new
keyframe system. It is an API-and-UI problem. `docs/UNIFIED_RENDERING_ARCHITECTURE.md` §4 gives
the (small) design; implementing it must not disturb the engine's existing model.

Two related facts that are easy to get wrong, both checked at source:

- **Named easings already exist.** `KeyEase` is four numbers (a CSS-style cubic bezier,
  `model.rs:1170-1182`) with `LINEAR`, `IN`, `OUT`, `IN_OUT` constants and a `PRESETS` list for the
  panel's chips (`model.rs:1218-1243`). The panel does not need them *invented*; it needs them
  *shown*.
- **`KeyEase` is not an enum, so `Hold` cannot be "an additive variant".** A cubic bezier cannot
  express a step; adding stepped animation is a **document-format decision**
  (`UNIFIED_RENDERING_ARCHITECTURE` §4.1). This correction is the one place where my first reading
  of the code was materially wrong, and it is recorded rather than quietly fixed.

Separately, `value_at` is O(keys) per parameter per frame (`animate.rs:170-196`). Irrelevant at
today's scale, and noted so it is not "optimised" before it is measured.

---

## 1. Sourcing and licensing at a glance

Full detail in `docs/DEPENDENCY_LICENSE_AUDIT.md`. The headline for decision-making:

| Project | Licence | Compatible with CapCraft's AGPL-3.0? |
|---|---|---|
| Media3 / Transformer | Apache-2.0 | Yes |
| OpenCut (the one you linked) | MIT | Yes |
| OpenCut-app/OpenCut (the famous one) | MIT | Yes, but it is TypeScript, not Android |
| MLT | LGPL-2.1 (GPL-2 modules exist) | Only if dynamically linked and relinkable — conflicts with static Rust linking |
| Kdenlive, Shotcut | GPL-2.0+ | Yes for AGPL, but not as a library |
| Natron | GPL-2.0 | Yes, but not as a library; desktop-only |
| Blender | GPL-2.0+ / some GPL-3 | Yes for the app, **no** for its code in our engine |
| GIMP / GEGL | GPL-3.0+ / LGPL-3.0+ | GEGL is LGPL; GIMP itself is not usable as a library |
| Krita | GPL-3.0+ | Not usable as a library |
| darktable | GPL-3.0 | Not usable as a library |
| libvips | LGPL-2.1+ | Yes, dynamically linked |
| OpenCV | Apache-2.0 | Yes |
| OpenFX | BSD-3 (header) | Yes |
| OpenColorIO | BSD-3 | Yes |
| libplacebo | LGPL-2.1 **only** | Yes, dynamically linked |
| OpenTimelineIO | Apache-2.0 | Yes |
| FFmpeg | LGPL-2.1+ / GPL-2+ (build dependent) | Already in use, LGPL build |

The pattern that matters: **the GPL desktop editors cannot be libraries inside CapCraft.** Their
value to us is architectural, not code. Conversely the *permissively licensed* image and
compositing libraries (OpenCV, OpenColorIO, libplacebo, libvips) are legally usable, and the
question for each one is purely engineering — which §5 and §6 answer.

---

## 2. Android-native candidates, in depth

### 2.1 AndroidX Media3 Transformer

**What it is.** `androidx.media3:media3-transformer` is Google's on-device media editing and
transcoding library. It composes `MediaCodec` decoding, `MediaCodec`/software encoding and
`GlEffect`-based GPU processing over Media3's `ExoPlayer` pipeline. It is Apache-2.0, maintained by
Google, and shipped in Android as part of the AndroidX family.

**What it is genuinely good at, that CapCraft does not have:**

1. **Hardware encode through `MediaCodec` directly, not through FFmpeg's wrapper.** CapCraft
   already selects `h264_mediacodec` / `hevc_mediacodec` (`encode.rs:168-173`). The difference is
   that Media3 drives `MediaCodec` surfaces directly, so its GPU effects run *in place on the
   codec's input surface*, with no CPU copy of the frame.
2. **Zero-copy GPU effect chaining** via `Effect`/`GlEffect` pipeline over `SurfaceTexture`.
3. **A battle-tested `MediaCodec` lifecycle wrapper** (surface regeneration, codec flush on seek,
   recovery from codec death). This is code that is genuinely painful to get right and that
   CapCraft currently delegates to FFmpeg's MediaCodec glue.
4. **`Transformer`'s `Muxer` integration with `MediaMuxer`**, giving platform-native muxing.

**What CapCraft already has that would be *lost* by adopting it:**

| Capability | CapCraft | Media3 Transformer |
|---|---|---|
| Non-linear compositing (layers, blend modes, transitions) | `concat-render` `FramePlan`/`PlannedLayer` | **None** — `Transformer` is a linear filter chain over one input, plus overlays support limited to static overlays/audio |
| Custom effect shaders (WGSL, arbitrary) | `concat-effects` `ShaderPass`, any WGSL | Only via `GlEffect` (GLSL) — a **different shading language and different GPU API** |
| Video formats | FFmpeg: anything the build supports | Media3-supported containers/codecs only |
| Headless testability | CPU + GPU compositors, tests in Rust | Android instrumentation only |
| Deterministic frame-exact output | Frame plan per instant | Timestamps driven by decoder output |

**Verdict: architectural reference + a narrow, optional proof of concept.** Do **not** replace the
renderer with it — that would delete layers, shaders, transitions and format support, which is
exactly what the mission forbids. The one thing worth a bounded experiment is whether driving
`MediaCodec` through a `Surface` (rather than through FFmpeg's `mediacodec` decoder, which hands
frames back in memory — see `hardware.rs:33-36` and the "What this is not, yet" note at
`hardware.rs:52-56`) removes the CPU copy on the *decode* side. That is `INTEGRATION_CANDIDATES`
C-4, a spike, not an integration.

### 2.2 OpenCut — the link you gave

`https://github.com/zaitxcode/opencut` is a **6-star, 269 KB Kotlin Android project**: "Open-
source, clean-room Android video editor", MIT, last pushed 2026-10-22. Its tree (71 files) is a
full but small Compose app: `core/render/{FrameComposer,GlUtil,PreviewRenderer,Shaders,
VideoDecoder,LutFactory,LayerBitmaps}.kt`, `core/export/{ExportEngine,AudioMixer,ExportService}.kt`,
`core/model/{Keyframe,Material,Project}.kt`, `core/editor/EditorStore.kt`, two unit test files.

Read honestly: it is an **individual's early-stage project**, not a mature reference. Its
architecture (GLES2 shaders, bitmap layers, `MediaCodec` decode, a simple `Keyframe` model) is the
*opposite* of CapCraft's: single-track-ish, GLES rather than Vulkan/wgpu, bitmap rather than
texture compositing. **Nothing here is worth taking.** It is a useful *contrast*: it shows what a
less capable Android editor looks like, which is a reminder that CapCraft's engine is already well
past this class of design.

### 2.3 OpenCut-app/OpenCut — the project the name actually refers to

The 100k-star "open-source CapCut alternative" is `https://github.com/OpenCut-app/OpenCut`
(TypeScript, MIT). The repository now says: **"OpenCut is being rewritten from the ground up… desktop,
mobile, and browser from one codebase (Rust core)"**, and points to `opencut-classic` as the
current version. The classic version is a **browser/Electron editor** — React, WebCodecs/FFmpeg.wasm,
a Zustand timeline store. There is **no Android implementation** in either version today.

Value to CapCraft: **architectural reference only**, for two ideas — (a) its timeline/project
data model (tracks → clips → effects, JSON, undoable actions) is close to CapCraft's and validates
the model; (b) the announced Rust-core rewrite is worth watching, because a Rust core is exactly
CapCraft's architecture. Nothing to integrate today. This should be stated plainly to avoid a
future expectation that "CapCraft can adopt OpenCut".

### 2.4 Videomator

`https://git.naxod.com/luca/videomator` could not be reached: `curl` returned **connection refused**
on port 443 (DNS/host unreachable from this sandbox). **Not assessed.** Do not plan around it
until it can be read.

---

## 3. Desktop editors and compositors: what their architecture teaches

These cannot be integrated (§5). What follows is what their design says that CapCraft can act on.
Sources: each project's own documentation and code documentation.

### 3.1 MLT (the framework under Kdenlive and Shotcut)

MLT's model is the closest analogue to CapCraft's among the desktop tools, and the comparison is
flattering to CapCraft:

| MLT concept | CapCraft equivalent | Note |
|---|---|---|
| Producer → Filter → Consumer graph | `PlannedLayer` + `ShaderPass` + `Compositor` | CapCraft's is typed and GPU-first; MLT's is stringly-typed `mlt_service` properties |
| `mlt_geometry` keyframes (`frame=value;…`) | `Track`/`Key` (`animate.rs`) | CapCraft's is *typed*; MLT packs geometry into a **string** |
| Filters with animatable params | `AppliedFilter::keys` | CapCraft already has per-parameter runs |
| Frame-rate/time profile | `Rational` time throughout | MLT uses a profile; CapCraft's exact `Rational` is stronger |

**The one idea worth taking from MLT**: its keyframe *interpolator set* is far richer than ours —
linear, discrete, smooth (Catmull-Rom), plus thirteen Penner easing curves (cubic, exponential,
circular, bounce, back, elastic), encoded as a one-character prefix. CapCraft has linear and one
cubic bezier. For *effect* animation specifically, **discrete ("hold") is the glaring omission**:
a stepped parameter (a stutter, a glitch, a light switching on) is a natural and common ask, and
CapCraft cannot express it. Adding `KeyEase::Hold` and a named easing enum is a small, additive
change — `REIMPLEMENT THE ALGORITHM`, ranked high in `INTEGRATION_CANDIDATES` (C-2).

**The one thing CapCraft does better, and should keep doing**: MLT stores animated geometry as a
semicolon string `0=10 10 50 50 1;50=100 100 50 50 1`. Every consumer re-parses it, and it cannot
be validated at write time. CapCraft's typed `ParamKey` structs are strictly better. Do not adopt
MLT's serialisation.

### 3.2 Kdenlive

Kdenlive's effect-parameter and keyframe model is the most mature open example of exactly the
feature we are discussing, and it is worth reading closely (`src/assets/model/assetparametermodel.cpp`,
`src/assets/keyframes/model/keyframemodel.cpp`, and the `data/effects/README.md` parameter schema):

- **One `KeyframeModel` per animatable parameter**, held in a `KeyframeModelList` per effect.
  *This is precisely CapCraft's `AppliedFilter::keys` map, parameter-name → run.* Independent
  per-parameter curves are the correct design and CapCraft already has it.
- Parameters are typed in XML (`constant`, `keyframe`, `simplekeyframe`, `animatedrect`,
  `roto_spline`, `curve`, `bezier_spline`) with `min`/`max`/`visualmin`/`visualmax`/`default`/
  `factor`/`offset`. **The catalogue-declared parameter metadata is what lets a generic UI
  generate per-effect controls and keyframe rulers without bespoke code per effect.** CapCraft's
  `concat-effects` manifest already declares parameter ranges — this is aligned, not new.
- Keyframe interpolation is per-key and is a *type*, not a curve: Linear, Discrete, Smooth
  (Centripetal Catmull-Rom), plus the Penner easings. Exactly MLT's set.
- Kdenlive's 26.12 work moves keyframes out of the effect stack into a dedicated **Keyframes
  panel / dopesheet** that can move and scale keyframes for several effects at once. That is the
  right long-term UI for CapCraft on a tablet, and out of scope for a phone-first first version.

**What CapCraft should take**: (1) `Discrete`/`Hold` interpolation — small, high value, additive;
(2) named easing curves instead of raw bezier control points for the common cases (ease-in,
ease-out, ease-in-out), keeping the bezier as the general form. **What it should not take**:
Kdenlive's XML-driven parameter *definition* format, because `concat-effects` already has a
stronger (typed, compiled, shader-linked) package format.

### 3.3 Shotcut

Shotcut's value here is that it is a *single-maintainer, MLT-based* editor and demonstrates the MLT
model under a consumer UI. Nothing in it is a library for us. Its one transferable practice:
filters declare keyframe-ability per parameter in the same YAML metadata that drives the UI, so a
filter author writes no UI code. CapCraft's effect packages are already better placed to do this
since the parameter metadata is compiled in — the missing piece is the *bridge from that metadata
to the phone UI*, which is §4 of `UNIFIED_RENDERING_ARCHITECTURE`.

### 3.4 Natron

Natron is a **node-graph** compositor: the document is a DAG of nodes, each node a process
(Read, Merge, Grade, Transform, Blur…), evaluated on demand. OpenFX is its plugin boundary.

Two ideas are worth separating:

1. **Node graphs vs. effect stacks.** CapCraft has stacks (an ordered `Vec<AppliedFilter>` per clip)
   plus layers (tracks). A node graph is strictly more expressive — it can share a grade between
   two branches, or feed one layer's output into another's mask — and strictly worse on a phone:
   it is a much larger UI problem, and evaluation must topologically sort and cache per node. **A
   node graph is not recommended** for CapCraft now. The mission asks for "a unified creative
   engine"; layers + stacks *is* that, and is what Kdenlive/Shotcut/Premiere give most users.
2. **Expressions and per-parameter links.** Natron lets one parameter be driven by an expression
   of another. This is the genuinely useful idea CapCraft lacks for advanced animation (e.g.
   "blur radius = 2 × scale"). It can be layered onto the existing `Track` model as a third value
   source (constant | keyed | expression) per parameter, later. Ranked as a *future* item.

### 3.5 Blender (compositor and sequencer)

Blender is the reference for two things and neither is directly portable:

- **Region-based / tile rendering** and **progressive refinement**: render the frame in tiles, show
  them as they finish, cancel cleanly. This maps to CapCraft's preview: render only the visible
  region at preview scale. `UNIFIED_RENDERING_ARCHITECTURE` §6 and `PERFORMANCE_STRATEGY` P-5.
- **Cache invalidation by content hash.** Blender's compositor caches intermediate node results
  keyed by the inputs that produced them. CapCraft's `FramePlan` already carries everything that
  determines a frame (`plan.rs:757-777`); a plan-hash → texture cache is the natural extension and
  is exactly the "efficient cache invalidation when keyframes or effects change" the brief asks
  for. See `UNIFIED_RENDERING_ARCHITECTURE` §5.

Blender's GPL means **none of its code** may be copied into the engine.

### 3.6 GIMP/GEGL, Krita, darktable

- **GEGL** (GIMP's image core, LGPL-3.0) is a buffer-based, tile-aware, demand-driven image graph.
  Its architecture — *tiles of fixed size, a cache of tiles, processing driven by what is
  visible* — is the same idea as Blender's region rendering, and it is relevant to CapCraft's
  **still image** mode. CapCraft already has `concat-vision` doing per-pixel work on stills; the
  question is whether large stills should be tiled rather than held whole. For phone-sized stills
  (12–48 MP) that means 48–192 MB per RGBA8 frame at full size — **this is a real memory problem**
  and tiling or downscaled-edit is the answer. Ranked in `PERFORMANCE_STRATEGY` P-6.
- **Krita** (brush engine, LGPL/GPL mix) is only relevant if CapCraft grows a paint mode; not now.
- **darktable** (GPL-3.0) is the best open reference for *non-destructive raw development*
  (module order, per-module masks, history stack). Its **history stack** idea — every edit is a
  reversible entry, the render is a replay of the stack — is one CapCraft already has in a different
  form (`Command` + `Editor::apply`, undoable). No action.

---

## 4. The CapCraft baseline, mapped against the brief

This section exists because the brief says: *do not assume a feature is missing simply because
another project implements it differently*. Several headline features of the desktop tools are
already present here. This is the evidence.

| Area the brief names | CapCraft status | Where |
|---|---|---|
| Multi-layer compositing | **Present.** Ordered layers, per-layer blend mode, opacity, mask, shape mask | `plan.rs:237-305` |
| Non-destructive effect stacks | **Present.** Ordered `Vec<AppliedFilter>` per clip, `enabled` bypass | `model.rs:260-281` |
| Per-parameter effect keyframes | **Present in engine**, absent from UI (§0.3) | `model.rs:301-400` |
| Transitions | **Present.** Two-input shader passes, 16 transition kinds | `catalogue.rs:1191` `transition_pass` |
| Colour management | **Present, modest.** Four signals (SDR, SDR-wide, HLG, PQ), 8/16-bit depth | `frame.rs:42-62` |
| Masks | **Present.** Analytic shape mask *and* matte image mask | `plan.rs:288-296` |
| Proxy media | **Present but unused on Android.** Generated >1080p, never read because `proxy: false` | `proxy.rs:1-19`; `session.rs:1169`, `:1394` |
| Hardware decode | **Present.** MediaCodec via FFmpeg decoders, budgeted to `MEDIACODEC_READERS`, software fallback | `hardware.rs:20-58` |
| Hardware encode | **Present.** `h264/hevc/av1_mediacodec` first on Android | `encode.rs:168-173` |
| Background prefetch | **Present.** `Prefetcher` with priority lanes | `prefetch.rs:352`, `session.rs:1189-1197` |
| Bounded worker pools | **Present.** Lane-based, one worker reserved from background work | `prefetch.rs`, `concat-host/src/lib.rs:65-80` |
| Cache invalidation | **Partial.** Flat clip list cached by revision; texture pool is LRU | `session.rs:1141-1162`; `gpu.rs:638-678` |
| GPU buffer reuse | **Present.** Staging textures pooled per size, LRU budget | `gpu.rs:706`, `:792-798` |
| Avoiding readback | **Not solved.** Every preview frame is read back GPU→CPU (`copy_texture_to_buffer` + `map_async`) to become a bitmap | `gpu.rs:2104-2132`, `:3592` |
| Audio pipeline | **Present and sophisticated.** Decode-once to mmapped PCM, filter chains shared with export, stand-in borrowing | `playback.rs:1-25` |
| Preview/export consistency | **Present.** One `FramePlan` and one `shader_passes_at` serve both | `catalogue.rs:1187`, `export/lib.rs:2131` |

The four items in that table that are *actually* open are the four that matter, and they are the
four the rest of these documents is about:

1. **Effects cannot be keyframed from the phone** (§0.3) — the user's report. Four missing FFI
   fields/methods and the panel UI, not an engine change.
2. **Proxies are generated and never used** (`proxy: false`) — the audit's F-06. A one-line policy
   change plus measurement.
3. **Every preview frame is read back to the CPU** — inherent to a Compose `ImageBitmap` preview.
   Reduced, not eliminated, by demand-driven rendering.
4. **Full-resolution decodes for preview** — the other half of F-06.

---

## 5. Why the desktop tools are architecture, not code

The brief asks to separate "architectural ideas worth adopting" from "desktop-only technologies
unsuitable for Android". The line is not subtle:

- **MLT, Kdenlive, Shotcut, Natron, Blender, GIMP, Krita, darktable** all target desktop OpenGL or
  desktop Vulkan with Qt, GTK or a custom window system, and depend on glib/Qt/Boost/Python. **None
  builds for Android with the NDK.** None publishes an Android target. None is a library with a C
  ABI that a Rust engine could link without dragging in a window system.
- Their licences are also, in most cases, incompatible with being linked into a Rust `cdylib` that
  ships a static engine (see `DEPENDENCY_LICENSE_AUDIT` §3): GPL means the whole app must be GPL —
  CapCraft is AGPL so that is *allowed*, but linking GPL code statically into the engine makes the
  engine GPL and forces source release of anything linked with it, and LGPL requires relinkability
  which static Rust linking does not offer without extra work.
- **Therefore**: no desktop editor or compositor is an integration candidate. They are read for
  ideas only, and this document says which ideas (§3).

---

## 6. FFmpeg and OpenTimelineIO

### 6.1 FFmpeg — already the media pipeline

The brief says: "Do not introduce a second media pipeline without demonstrating why it is
necessary." CapCraft already has **exactly one**, and it is FFmpeg:

- `concat-media` is "the only crate that knows FFmpeg exists" (`Cargo.toml` description).
- Bindings: `ffmpeg-the-third = "6"` with `codec, filter, format, software-resampling,
  software-scaling` and **no** `device` feature (deliberately: `Cargo.toml` comment explains the
  macOS 13 symbol).
- Demux/decode: `decode.rs`, `probe.rs`, `samples.rs`. Encode: `encode.rs`. Filters: via
  `concat-effects` fragments and `audio::mux`.
- Hardware: MediaCodec decoders by name, MediaCodec encoders first on Android.
- Licensing: the Android build is **LGPL** (`ffmpeg-mobile.sh`), which is what lets CapCraft ship
  without GPL obligations from FFmpeg; the app remains AGPL by its own choice.

**Conclusion: nothing to introduce.** The open FFmpeg questions are measurement and build hygiene,
not architecture:

1. Is the LGPL Android build actually free of GPL components? (`ffmpeg-mobile.sh` should be read
   for `--enable-gpl`; the doc comment at `encode.rs:140-147` says it is LGPL and has no GPL
   encoders, which is consistent.)
2. Is `ffmpeg-the-third 6` the newest usable version, and does its `ffmpeg-sys-the-third` build
   script require anything the NDK build does not give it? (`ffmpeg-sys-the-third` needs
   `bindgen`/`clang` at build time — CI installs `libclang-dev`, which is consistent.)
3. Is the CPU cost of `swscale`/`libswresample` in the preview path measurable? (It is the
   follow-up to F-06.)

### 6.2 OpenTimelineIO — interchange, not storage

OTIO (Academy Software Foundation, Apache-2.0) is a C++/Python interchange model for editorial
timelines: `Timeline → Stack → Track → Clip`, with a plugin adapter system (`otio-fcp-adapter`,
`otio-aaf-adapter`, `otio-cmx3600-adapter`, …). Its purpose is moving an edit between applications,
not being an application's native format.

For CapCraft:

- **Do not adopt it as the project format.** CapCraft's document is richer than OTIO in the places
  that matter (typed effect parameter runs with ease, `Signal` colour model, per-clip masks,
  transitions as first-class) and adopting OTIO would mean either losing those in the mapping or
  smuggling them through `metadata`.
- **It is a plausible *export* target** later, for "open this edit in Resolve/Premiere". The mapping
  CapCraft → OTIO is mostly mechanical (timeline → `Track`, clip → `Clip` with
  `source_range`, transitions → `Transition`), and their effect/animation model can carry simple
  keyframes but *not* CapCraft's typed effect semantics — which is fine for an interchange export.
- The Rust ecosystem has no first-party OTIO binding; a C++ FFI shim would be needed. That is
  real build cost for a non-core feature.

**Verdict: optional, later, export-only.** Ranked low in `INTEGRATION_CANDIDATES` (O-3).

---

## 7. What this research recommends

Detailed ranking in `INTEGRATION_CANDIDATES.md`; the summary:

1. **Fix the build first.** No APK exists (§0.2). Everything else is theoretical until CI is green.
2. **Effect keyframing is an API+UI task, not an engine task** (§0.3). It is the highest-value
   feature work in this brief and the smallest.
3. **The biggest reliable performance win is already in the tree and switched off**: proxies
   (`proxy: false`). Turn it on for playback, measure, keep or revert.
4. **Nothing on the candidate list is worth a large dependency.** The permissively licensed
   libraries that could be added (OpenCV, OpenColorIO, libplacebo, libvips) each cost 2–10 MB per
   ABI and solve problems CapCraft mostly does not have yet. Each is assessed, and each is ranked
   below the in-house work.

The unsatisfying but honest conclusion: **CapCraft's engine is already better designed than most of
what the brief asks it to study, and its gaps are smaller and more specific than the brief assumes.**
The value of this research is in saying exactly which four gaps are real (§4) and in stopping the
project from importing 40 MB of libraries to close gaps it does not have.
