# Integration candidates: ranked, with feasibility and justification

Companion to `docs/OPEN_SOURCE_EDITOR_RESEARCH.md`. Every candidate is classified, scored and
said plainly to be worth doing or not.

Baseline: `cf85e26`, branch `arena/728a04ac-capcraft-android`.

---

## 1. The classification

| Class | Meaning |
|---|---|
| **RECOMMENDED FOR DIRECT INTEGRATION** | Take the dependency or code now; benefit is clear and risk is low |
| **RECOMMENDED FOR A SMALL PROOF OF CONCEPT** | Worth a time-boxed spike with a measurable pass/fail; not shippable until proven |
| **REIMPLEMENT THE ALGORITHM** | The *idea* is right; the code is not reusable (licence, platform, or coupling). Write it ourselves |
| **ARCHITECTURAL REFERENCE ONLY** | Read it for design; adopt nothing |
| **NOT RECOMMENDED** | Assessed and rejected, with the reason |

Scores are 1 (bad) to 5 (good) unless the column says otherwise. **APK impact** is *negative*
size: −1 = +1 MB per ABI.

---

## 2. The matrix

| # | Candidate | What it would give us | Android feasibility | Perf potential | Reliability potential | Feature value | Maintenance risk | Licence risk | Integration complexity | APK size impact | **Class** |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **C-0** | **Make CI observable and green** (`scripts/ci-annotate.sh`, already added) | A real APK, and failures that name their cause | 5 | — | **5** | **5** | 5 | 5 | 5 | 5 (nothing shipped) | **RECOMMENDED, BEFORE ALL** |
| **C-1** | **Effect-parameter keyframe API + UI** (own work; Kdenlive/MLT as reference) | The feature the user asked for, on top of an engine that already has it | 5 | 4 | 4 | **5** | 5 | 5 (own code) | 4 (small) | 5 (none) | **RECOMMENDED, FIRST** |
| **C-2** | **`Hold`/`Discrete`** interpolation (named easings already exist) | Stepped animation | 5 | 5 | 4 | 3 | 5 | 5 | **3** (document format) | 5 | **RECOMMENDED, after C-1** |
| **C-3** | **Turn on proxies for playback** (existing in-tree code) | Likely the largest preview-FPS gain available | 5 | **5** | 3 | 3 | 4 | 5 | 4 (policy) | 5 | **RECOMMENDED (measure first)** |
| **C-4** | **Media3 Transformer / `MediaCodec` surface path** | Zero-copy hardware decode into the renderer | 3 | 4 | 2 | 2 | 3 | 5 | **2** (second GPU/API stack) | −3 | **PROOF OF CONCEPT** |
| **C-5** | **OpenCV** (`opencv` Rust crate or C++ FFI) | Optical flow, tracking, stabilisation primitives | 4 | 3 | 2 | 3 | 3 | 5 (Apache-2.0) | 2 | −3 (~2–10 MB, module-dependent) | **PROOF OF CONCEPT** (stabilisation only) |
| **C-6** | **OpenColorIO** | Full ACES/ICC colour management | 3 | 2 | 2 | 2 | 3 | 5 (BSD-3) | 2 | −2 | **NOT RECOMMENDED (now)** |
| **C-7** | **libplacebo** | Dolby Vision, high-quality tone mapping, scalers | 2 | 3 | 1 | 2 | 2 | 3 (LGPL-2.1 only) | **1** (Vulkan ≥1.2 + glslang, meson) | **−4** (≈8.4 MB + 1.9 MB in one measured Android build) | **NOT RECOMMENDED** |
| **C-8** | **libvips** | Tiled demand-driven still processing | 2 | 3 | 2 | 2 | 2 | 4 (LGPL-2.1+) | **1** (glib/GIO chain) | **−3** (≈7.8 MB measured) | **NOT RECOMMENDED** |
| **C-9** | **MLT framework** | An entire timeline engine | 1 | — | — | — | 2 | 2 (LGPL/GPL mix) | 1 | −5 | **NOT RECOMMENDED** |
| **C-10** | **OpenFX plugin host** | Third-party effects | 1 | — | — | 2 | 2 | 4 | 1 | — | **NOT RECOMMENDED** |
| **C-11** | **Blender/GEGL tiling + region rendering** (idea) | Memory-bounded still editing; partial preview | 5 | 4 | 3 | 3 | 4 | 5 (own code) | 3 | 5 | **REIMPLEMENT** (later) |
| **C-12** | **Plan-hash render cache** (idea from Blender/Natron) | No re-render of unchanged frames | 5 | 4 | 4 | 3 | 4 | 5 | 4 | 5 | **REIMPLEMENT** (later) |
| **C-13** | **OpenTimelineIO export** | Interchange with Resolve/Premiere | 3 | 1 | 2 | 2 | 3 | 5 | 2 | −1 | **ARCHITECTURAL REFERENCE / optional later** |
| **C-14** | **Kdenlive/Shotcut/Natron/darktable** | Process ideas | 1 | — | — | — | — | — | — | — | **ARCHITECTURAL REFERENCE ONLY** |
| **C-15** | **zaitxcode/opencut** (your link) | — | 4 | 1 | 1 | 1 | 2 | 5 | — | — | **NOT RECOMMENDED** |
| **C-16** | **OpenCut-app/OpenCut** (the famous one) | Timeline model validation; Rust-core rewrite to watch | 1 (TypeScript) | — | — | 2 | 3 | 5 | — | — | **ARCHITECTURAL REFERENCE ONLY** |
| **C-17** | **Videomator** | ? | unknown | ? | ? | ? | ? | ? | ? | ? | **NOT ASSESSED** (unreachable) |

---

## 3. Each recommendation, with the argument

### C-1 — Effect-parameter keyframes: RECOMMENDED, FIRST

**Problem it solves.** A person cannot animate an effect parameter on the phone. This is a
reported user need.

**Does CapCraft already have it?** In the engine, **completely** (see `OPEN_SOURCE_EDITOR_RESEARCH`
§0.3: model, evaluation, command, re-timing, persistence, two tests). What is missing is
`uniffi`-exported methods and the panel UI.

**What would actually change** (each checked against source; two of my first guesses were wrong —
kept below rather than quietly fixed):

1. **Export the three commands.** `SetEffectKey`, `ClearEffectKey` and `ClearEffectKeys` all exist
   (`commands/mod.rs:502`, `:519`, `:531`) and are tested; none is exported over UniFFI.
2. **Add four fields to the existing `ParamInfo`** (`frames.rs:95-110`): `kind`, `group`, `animate`,
   `values`/`labels` — every one of which `manifest::Param` already declares and validates
   (`manifest.rs:213-249`). **The descriptor type does not need inventing; it needs completing.**
3. **A read view of an applied effect's current values and keys** (`EffectView`/`EffectParamView`),
   projected from `Clip::video_effects` (`model.rs:2052`) and carried on `TimelineView`.
4. `panels/*.kt`: a keyframe toggle per parameter, honouring `Param::animate`, with a ruler reusing
   `Track.value_at` and the existing four `KeyEase::PRESETS` chips.

**Two corrections to my own first draft:** (a) I wrote that the app had no parameter descriptors at
all — wrong; `packages()` already returns `ParamInfo` with key, label, min, max, default, step and
unit (`frames.rs:115-158`); (b) I wrote that `Hold` would be "an additive enum variant" — impossible,
because `KeyEase` is four numbers, a bezier (`model.rs:1170-1182`); stepped animation is therefore a
document-format decision (`UNIFIED_RENDERING_ARCHITECTURE` §4.1).

**Can it run on Android?** It is our code. Yes.

**Performance implications.** None. `params_at` is already on the hot path and already correct.

**How to prove value cheaply.** A single instrumented test at the Rust level asserting a keyed
parameter produces different `ShaderPass` values at 0 %, 50 % and 100 % of a clip — and a UI test
that the toggle produces the same document delta as Kdenlive's semantics. Both are unit-testable
without a device.

**Why first.** It closes the reported gap, it is small, and it does not touch the renderer.

### C-2 — `Hold` interpolation and named easings: RECOMMENDED

**Problem.** No way to express a stepped ("hold") animation; easing is only via raw bezier control
points.

**Evidence it is missing.** `Ease::apply` is linear-or-bezier only (`animate.rs:69-74`).

**Correction to the brief's framing, and to my own first draft.** Named easings **already exist**:
`KeyEase::LINEAR`, `::IN`, `::OUT`, `::IN_OUT` and a `PRESETS` list for the panel's chips
(`model.rs:1218-1243`). Only `Hold` is genuinely missing.

**What would change.** `Hold` cannot be "an additive enum variant" (my first draft said it could):
`KeyEase` is `[f64; 4]`, a cubic bezier, `#[serde(transparent)]` (`model.rs:1170-1182`), and a bezier
cannot express a step. Two options are laid out in `UNIFIED_RENDERING_ARCHITECTURE` §4.1:

1. a sentinel degenerate bezier — cheap, but overloads a numeric type;
2. widen `ease` to an enum (`{"bezier":[…]}` | `{"hold":true}`) with a deserializer that still reads
   a bare array and the v1 names — **recommended**, because smooth/Catmull-Rom is the likely third
   interpolation mode (MLT and Kdenlive both ship it) and would force the widening anyway.

**Risk.** Option 2 is a **document-format change**: it needs `document_version` handling and a
migration test. That is why this is not a "small" candidate, and why it ranks below C-1.

**Prove it:** a test per interpolation mode, a round-trip test in the style of
`effect_keys_ride_a_knob_and_survive_the_document`, and a load test for a pre-change document.

### C-3 — Proxies for playback: RECOMMENDED, but measure before claiming anything

**Problem.** 4K and layered timelines drop frames in preview. Audit F-06.

**The finding that makes this candidate special.** Proxies are **already generated** (`proxy.rs`)
and **already adopted** by the reader pool — and then **never requested**, because
`session.rs:1169` and `:1394` hard-code `proxy: false`. The work is a policy decision plus a
quality switch, not a subsystem.

**What would change.** `proxy: motion == Motion::Playing` (or a user setting), leaving paused
stills and export on the original — matching the design comment in `preview.rs:44-48`. Export must
stay on originals (`proxy.rs:12-14` says the export never reads proxies; that is correct and must
be preserved).

**Risks.** (a) A proxy seen at full size is a blur — the existing comment says Full quality is
"picked against" a proxy, so the policy must be: proxy while *moving*, original when *paused*.
(b) Proxy generation itself costs CPU and disk on import; that is already the current behaviour,
so this candidate does not add it.

**How to prove it.** `PERFORMANCE_STRATEGY` §4, protocol P-1. **No claim of improvement may be made
until a device measurement exists.** This is explicitly a hypothesis in the existing audit
(`audit:77`, "a hypothesis to test, not a measured defect"), and it remains one.

### C-4 — Media3 / `MediaCodec` surface path: PROOF OF CONCEPT

**Problem.** Hardware-decoded frames are copied back to the CPU
(`hardware.rs:52-56` says so directly), then uploaded to a texture. That is a per-frame copy of a
full-resolution picture.

**Why a spike and not an integration.** Adopting Media3's `Transformer` would replace layers,
shaders and transitions (research §2.1). Adopting only its *decode-into-a-surface* technique does not
require Media3 at all — it requires driving `MediaCodec` through an `ANativeWindow`/`SurfaceTexture`
and handing the resulting GPU texture to wgpu. `wgpu` has no Android `AHardwareBuffer` import path in
this project's version, so the spike must answer: *can the decoded surface be consumed by wgpu
without a CPU copy on this wgpu version, and on how many devices?*

**Success criteria (all must hold):**
1. A 4K H.264 clip decodes at ≥ the current path's rate on the same device.
2. No `copy_texture_to_buffer` of the decoded frame occurs (instrumented).
3. Correct colour and orientation on at least two devices/GPU vendors.
4. Falls back cleanly to the current path.

**If any fails: abandon the spike, record the result.** Expected outcome from the evidence
available: failure on (3) for many devices, because `AHardwareBuffer` import into wgpu's Vulkan
backend requires extensions that vary by driver.

### C-5 — OpenCV: PROOF OF CONCEPT, stabilisation only

**Problem it would solve.** `concat-vision` already does cutout inference and stabilisation
(`stabilize.rs`). The question is whether OpenCV's optical-flow/tracking building blocks are better
than the current stabiliser.

**Why only a spike.** OpenCV is Apache-2.0 (usable) and has real Android builds, but it is large
(the `opencv` crate with default modules is several MB per ABI; the exact size must be measured,
not guessed) and its `Mat`/exception model does not match Rust. Before adding it: **is the current
stabiliser actually inadequate?** Nothing in the audit says it is. The spike is therefore: compare
the existing path against an OpenCV `calcOpticalFlowPyrLK` prototype on the same clips, and only
proceed if the quality or speed difference is large enough to justify 2–10 MB and a C++ dependency.

**Do not integrate OpenCV for image *editing*.** CapCraft's effects are WGSL shaders running on the
GPU; OpenCV would run them on the CPU instead. That is a downgrade.

### C-6 to C-8 — OpenColorIO, libplacebo, libvips: NOT RECOMMENDED now

**OpenColorIO (C-6).** BSD-3, works on Android, but CapCraft's colour model is deliberately small:
four signals (`frame.rs:42-62`). OCIO solves ACES working spaces, config versioning and 3D LUT
management — a problem CapCraft does not have yet. Adding it would add a large dependency and a
second colour authority beside `Signal`. **Revisit only if** the product needs ACES interchange or
ICC-profile-accurate stills.

**libplacebo (C-7).** LGPL-2.1 **only** (no "or later" — confirmed at the project's own LICENSE
file), Vulkan ≥ 1.2, requires **glslang** and a **meson + Python/Jinja2** build, and one published
Android build measured it at **8.4 MB + 1.9 MB of SPIRV-Tools** per ABI. CapCraft's rendering is
wgpu; libplacebo is a *different* GPU abstraction with its own shader system. Using it would mean
either a second renderer or replacing wgpu. Its genuine strengths — Dolby Vision, high-quality tone
mapping, top-tier scalers — are single-feature wins against a very large cost. **Reject.**

**libvips (C-8).** LGPL-2.1+, excellent for server-side image processing, but requires glib/GIO,
which is a heavy chain on Android, and one published Android build measured **7.8 MB** per ABI. Its
central idea (demand-driven, tiled, horizontally threaded) is worth **reimplementing** for stills
(C-11), not importing.

### C-9 and C-10 — MLT, OpenFX: NOT RECOMMENDED

**MLT (C-9).** Desktop-only (no Android target, no NDK build), LGPL-2.1 framework with GPL-2
modules, and it *is* the timeline engine — adopting it means deleting `concat-project`,
`concat-render` and `concat-export`. Everything the mission forbids. Its ideas are taken in
research §3.1 and C-2.

**OpenFX (C-10).** A desktop C plugin ABI built around a host process, CPU buffers and (usually)
OpenGL. There is no Android host. The header is BSD-3, so the *interface shape* could be imitated,
but CapCraft's `ShaderPass` is already a better-matched abstraction for GPU effects on a phone.
**Reject**, but note: if a third-party effect ecosystem is ever wanted, a wgpu-native plugin ABI is
the right design and OpenFX is only a vocabulary reference.

### C-11, C-12 — Tiling and plan-hash caching: REIMPLEMENT, later

**C-11 (tiling/region rendering).** A 48 MP still at RGBA8 is 192 MB — a real OOM risk on a phone.
The fix (process only the visible/downscaled region, tile the rest) is an idea, not a library, and
`concat-render`'s `FramePlan` already knows the output rectangle. Rank after the keyframing work.

**C-12 (plan-hash cache).** `FramePlan` fully determines a frame; hashing it and reusing a texture is
straightforward and directly addresses "efficient cache invalidation when keyframes or effects
change". It must come *after* real frame-time measurement, so its benefit can be demonstrated.

### C-13 — OpenTimelineIO: ARCHITECTURAL REFERENCE, optional later

Apache-2.0, C++/Python, no first-party Rust binding. Worth an export adapter later if interchange is
requested; not worth a C++ shim today. Must not become the project format (research §6.2).

### C-0 — Make the build observable and green: RECOMMENDED, BEFORE EVERYTHING

**Problem.** There is no APK, and the reason cannot be read: CI logs are hosted where this
environment cannot reach them, and the API only reports exit codes.

**What was done.** `src/scripts/ci-annotate.sh`, wired into the two failing CI steps, re-emits the
tail of a failure as a check annotation (readable through the API). Verified locally in all three
modes — success, failure outside CI, failure inside CI — with exit codes preserved.

**What is still needed.** Read the next run's annotation, fix the configuration error it names, and
repeat until an artifact exists. **Nothing else in this document should be started before that**,
because every performance claim in `PERFORMANCE_STRATEGY` needs a build to test.

### C-15, C-16 — the two OpenCuts

**C-15 (`zaitxcode/opencut`)** — the linked project. 6 stars, early-stage GLES2/bitmap editor, MIT.
Its architecture is weaker than CapCraft's in every dimension that matters (GPU API, compositing
model, keyframe model, format support). **Nothing to take.** Listed so the record shows it was read.

**C-16 (`OpenCut-app/OpenCut`)** — the 100k-star project the name usually means. TypeScript/React;
no Android implementation; announced a Rust-core rewrite. **Reference only**; watch the rewrite.

---

## 4. Implementation order (do not start until this research is reviewed)

| Order | Work | Why now | Gate before the next step |
|---|---|---|---|
| **0** | **Make CI green and produce a real APK** (C-0) | No APK exists (`OPEN_SOURCE_EDITOR_RESEARCH` §0.2). Nothing else can be verified without it | A downloadable `arm64` debug APK artifact exists and installs |
| **1** | **C-1 effect keyframes (API + UI)** | The reported user need; smallest correct change | Rust test: a keyed parameter changes the rendered pass over time. UI test: toggling produces the expected document delta |
| **2** | **C-2 Hold + named easings** | Completes keyframing; tiny | Round-trip and interpolation tests |
| **3** | **C-3 proxies, measured** | Largest likely perf win, already coded | Device numbers before/after; keep or revert on evidence |
| **4** | **C-11/C-12 tiling and plan cache** | Only if step 3 does not reach the frame-time target | Frame-time and memory measurements |
| **5** | **C-4 / C-5 spikes** | Optional; each must pass its stated criteria or be abandoned | Spike report with numbers |
| **never** | C-6…C-10, C-13(now), C-15 | Rejected above, with reasons | — |

---

## 5. What would change my mind

Stated so these judgements are falsifiable:

- **C-3** would be dropped if a device shows proxies do not improve playback FPS on real phone
  projects (they may not, if decode is bottlenecked by I/O rather than resolution).
- **C-4** would graduate to a real integration if wgpu-on-Android can import `AHardwareBuffer`
  reliably across vendors.
- **C-5** would graduate if the existing stabiliser measurably underperforms OpenCV on the same
  clips.
- **C-6** would return if the product needs ACES/ICC interchange.
- **C-15/C-16** would matter only if either project's architecture changed substantially.

---

## 6. What was actually verified for this document

| Claim | How it was checked | Confidence |
|---|---|---|
| CI failed; no APK artifact | GitHub API: run conclusion, per-step conclusions, artifacts `total_count: 0` | **High** |
| The APK job fails at Gradle configuration, not in Rust | 41 s / 39 s for a step that would need a cold multi-crate Rust build; rust-cache restored a miss | **High** |
| A second configuration error remains, unidentified | Run 2 failed identically after the `SingleArtifact.APK` fix | **High** |
| `SingleArtifact.APK` is a directory | Google's AGP API reference + `android/gradle-recipes` example | **High** |
| Effect keyframes exist in the engine | Read `model.rs`, `catalogue.rs`, `export/lib.rs`, two tests | **High** |
| Effect keyframes absent from the app | `grep SetEffectKey` → no hit in `capcraft-android/src` | **High** |
| Proxies unused on Android | `session.rs:1169`, `:1394` read directly | **High** |
| Licence facts | Read each project's site/repository | **High** |
| Library sizes (libplacebo ≈8.4 MB, libvips ≈7.8 MB, OpenCV "several MB") | One published Android build for the first two; OpenCV **not measured** | **Medium** (libplacebo/libvips), **Low** (OpenCV) |
| Performance of anything on Android | Not measured | **None** |
