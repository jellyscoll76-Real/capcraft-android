# Feature comparison matrix (CapCut-inspired scope)

**Status:** living document. Last updated 2026-12-08.
**Branch:** `arena/728a04ac-capcraft-android`
**Companions:** `docs/audit-2026-12-07.md` (the full static audit), `docs/PERFORMANCE_STRATEGY.md`
(the measurement protocol and the change plan), `docs/OPEN_SOURCE_EDITOR_RESEARCH.md`,
`docs/INTEGRATION_CANDIDATES.md`, `docs/DEPENDENCY_LICENSE_AUDIT.md`,
`docs/UNIFIED_RENDERING_ARCHITECTURE.md`.

---

## 0. What this document is, and what it refuses to be

The mission asks for a matrix of **existing / improved / implemented / remaining**. The temptation is
to mark a row "done" because a panel with that name opens. That is how a feature editor turns into a
demo, so this matrix uses a stricter vocabulary:

| Status | Means | Evidence required |
|---|---|---|
| **Working** | An action in the UI reaches the engine, the engine applies it, and the result survives save → load and appears in **both** preview and export. | Source path named, plus (where possible) a test |
| **Working, unmeasured** | As above, but no device/benchmark has exercised it. Correctness is source-confirmed; *quality and speed are not*. | Source path named |
| **Engine-only** | The engine can do it; **no UI reaches it**. It is not a feature a user has. | The command exists, the call site does not |
| **Partial** | Real, but narrower than its name implies (a block-match called "optical flow"). | Source path named, and the gap stated |
| **Remaining** | Not present. | — |
| **Needs a model / service** | Only possible with a downloaded model or a network provider; not shipped in the base APK. | — |

Two rules, carried from the audit:

1. **No row is "Working" on the strength of a label.** `grep` for the call site, not the string.
2. **No performance figure appears here.** Every timing lives in `PERFORMANCE_STRATEGY.md` and is
   marked measured or hypothetical. None are measured on a device yet.

**Standing caveat, stated once and never softened:** this branch has **never been installed or run
on a physical device or emulator** in this environment. There is no Android performance number, no
real-device test result, and no hands-on CapCut comparison behind anything below.

What *is* verified, and how:

- `cargo test --workspace` runs in CI. At `10b149c` it reports **151 passed, 1 failed, 2 ignored**
  for `concat-media` and **4 failing targets** in total - the same count as the pre-change baseline
  `2af377a`, so this work added no failing target. The named failure,
  `decode::tests::a_webm_alpha_layer_survives_the_decoder`, predates this work (it also failed at
  `e2fc411`). The other three targets are cut from the API's 900-character annotation limit and are
  not individually named here rather than guessed at.
- The **arm64 debug APK builds successfully** in CI at every commit since `0fdba5b`, which means the
  Rust FFI, the Kotlin ViewModel, the panels and the new `Encoders` object all compile.
- `capcraft-android` is **excluded** from `cargo test` (a known protobuf duplicate-symbol clash with
  `concat-speech`, documented in `build.yml`), so the bridge crate's own host tests - including
  anything touching `proxies` or `ParamInfo` - **do not run in CI**. The proxy change is therefore
  verified by the compiler and by the `concat-host` proxy tests it calls, not by a test of the call
  site.

---

## 1. Keyframes — the mission's highest priority

This is where the audit was most wrong, so it goes first. The audit gave "Editing feature breadth:
**A−**" citing "keyframes" and "curves". Clip-level keys do exist and work. **Effect keyframes did
not exist as a user-facing feature at all**, despite a complete engine implementation.

| Item | Before 2026-12-08 | Now | Evidence |
|---|---|---|---|
| Clip properties keyed (position, scale, rotation, opacity, anchor) | **Working** — `Command::SetClipKey`/`ClearClipKey`/`ClearClipKeys`, `ClipKey`, `KeyProperty`; the UI reaches them from `BasicPanel` (transform, editing the key under the playhead), `PreviewOverlay` (drag the picture to key it), `OtherPanels`, `GraphsPanel`, and `ClipView.keysUs` drives the affordance | Working, unchanged — **verified, not assumed** | `BasicPanel.kt:61,74`; `PreviewOverlay.kt:110`; `OtherPanels.kt:308,314`; `GraphsPanel.kt:79` |
| Audio volume/speed keyed | Working — `AnimTrack volume` on the clip | Working, unchanged | `ExportClip::volume`, `track_slice` |
| **Per-effect-instance parameter keys** | **Engine-only** — `Command::SetEffectKey` (`commands/mod.rs:502`), `ClearEffectKey` (`:519`), `ClearEffectKeys` (`:531`), `AppliedFilter.keys` (`model.rs` `BTreeMap<String, Vec<ParamKey>>`), `AppliedFilter::params_at`, `Catalogue::shader_passes_at` — **and zero UI/VM call sites** | **Implemented**: ViewModel API + a diamond beside every animatable effect knob | `EditorViewModel.setEffectKey/clearEffectKey/clearEffectKeys/effectKeys/effectValueAt/clipFraction`; `EffectLayer.KeyframeDiamond`; `Pickers.EffectAdjust` |
| `ParamInfo` carries what a keyframe control needs | **Dropped** — `animate`, `group`, `kind`, `values`, `labels` were not on the FFI record, so the app could not know a knob was animatable even in principle | **Fixed** — all five declared | `frames.rs` `ParamInfo`; `manifest.rs` `ParamType::name` |
| Blur amount keyed end to end (the mission's stated acceptance test) | Impossible — `concat.gaussian-blur`'s `radius` had no `animate = true`, and no UI to key it | **Implemented** — `animate = true` added, engine test proves a keyed radius is worth a different amount at each instant | `packages/concat.gaussian-blur/effect.toml`; `catalogue.rs` `a_keyed_blur_radius_is_worth_a_different_amount_at_each_instant` |
| Animationable parameters available to key | 12 (adjust 3, colour wheels 3, contrast, exposure, saturation, white balance 2, zoom blur) — **all engine-only** | 13 (blur radius added), all reachable | `grep "animate = true" packages/*/effect.toml` |
| Keys survive trim / split / retime | Working — `track_slice` re-expresses a gain track against a piece, pinning both ends to the whole track's value there | Working, now also for effect keys via the same model | `concat-export/src/lib.rs` `track_slice` |
| Interpolation & easing | Working — `KeyEase` cubic-bezier `[f64;4]`, four presets (Linear/In/Out/In·Out), legacy name spellings still read | Working, unchanged | `model.rs` `KeyEase` |
| Custom bezier curves | Engine + model support any legal `KeyEase`; the **keyframe panel UI offers the four presets** | Presets in new UI; a bezier drag editor remains **Remaining** | `KeyEase::PRESETS` |
| Keys in preview and export | Working — both ask `shader_passes_at`; `passes_with` honours `enabled` and the `keys` of every link | Working, unchanged | `catalogue.rs:1181` `shader_passes_at` |
| Cache invalidation on key change | A key is an engine command → new revision → flattened clip list rebuilt; the plan is keyed on that list | Working, unchanged | `session.rs` `changed()`, `flat` cache keyed on `revision` |
| Independent per-instance keys (two blurs in one chain) | Engine-only — `entry` is an index into `videoEffects`, so keys are per link | **Implemented** — the diamond passes `entry`, resolved by package id | `Pickers.EffectAdjust` `links.indexOfFirst` |
| Key navigation | none | **Implemented** — `EditorViewModel.keyTimes` gathers a clip's transform keys and every effect parameter's keys onto the timeline clock, and `jumpToKey` steps between them with wrap. 7 unit tests pin the rule, including the wrap bug the first version had. | `KeyNavigationTest` (15 tests pass with it) |
| Keyed drag on the timeline | none | **Remaining** — a key row with draggable keys | — |

**What is genuinely new for a user:** open an effect on a clip with the playhead over it, and every
animatable knob now has a diamond. Tap it to key the knob at the playhead holding the value on
screen; move the playhead, change the knob, tap again. Tap a filled diamond to remove that key. The
count of keys is what lights the diamond thereafter.

**What is not yet there:** a bezier curve editor for ease, a keyframe timeline row with draggable
keys, and keying of *transition* parameters (transitions take keys through the same `AppliedFilter`
model but have no diamond yet — `Remaining`).

---

## 2. Performance — the absolute priority

| Item | Before | Now | Status |
|---|---|---|---|
| Proxy generation | **Dead code.** `concat_host::proxy` was `pub mod` and never called. No proxy was ever written. | Generated on open / import / every edit via `capcraft_android::proxies` | **Implemented, unmeasured** |
| Proxy use in playback | `proxy: false` hardcoded (`session.rs:1169`) | `proxy: motion == Motion::Playing` | **Implemented, unmeasured** |
| Proxy use when paused | original (correct) | original, unchanged | Working |
| Proxy cache hygiene | `proxy::sweep` also uncalled → orphans accumulate | swept at open like scrub copies | **Implemented** |
| HDR proxies | `hdr` is part of the cache key; a wrong flag writes a tone-mapped proxy for HDR footage | real `color_space.is_hdr()` passed | **Implemented** |
| Cull invisible clips before decode | Already correct — `plan_frame(timeline, time)` yields only covering layers, and only those decode | unchanged | Working |
| Scrub copies | generated and used | unchanged | Working, unmeasured |
| Hardware decode/encode selection | present | unchanged | Working, unmeasured |
| GPU→CPU readback per preview frame | present (needed for the Bitmap) | unchanged | **Remaining** — largest, riskiest |
| Adaptive preview quality | none | none | **Remaining** |
| Instrumentation (FPS, P50/P95/P99, underruns) | logcat only, unread | unchanged | **Remaining** |

**Read the close of `PERFORMANCE_STRATEGY.md` before believing any of this made the app faster.** No
frame time was measured. The proxy change is strictly a *capability* until a phone runs a 4K timeline
with it and without it.

---

## 3. Timeline, transforms, transitions

| Capability | Status | Notes |
|---|---|---|
| Multitrack video / audio / image / text / subtitle / sticker / shape / overlay | Working | 5 row kinds + layer clips |
| Trim / split / merge / delete / duplicate / reposition | Working | engine commands + dock |
| Crop / resize / rotate / flip | Working | `CropPage`, `patch` |
| Freeze / reverse | Working | VM `freeze`, `reverse` |
| Markers | Working | beats marks |
| Snapping | Working | timeline |
| Undo / redo | Working (S1 save caveats in audit F-01/F-02) | gesture folding |
| Copy-paste across tracks / projects | Partial — across tracks yes; across projects **Remaining** | |
| Aspect ratios / custom dimensions | Working | `setCanvas` |
| Timeline zoom / track height | Working | |
| Waveforms / thumbnails | Working, unmeasured | `Thumbs.kt`, peaks |
| Transitions with duration + params | Working; **transition param keyframes Remaining** | |

## 4. Effects, compositing, colour

| Capability | Status | Notes |
|---|---|---|
| Blur, directional blur, glitch, distortion, colour, sharpen, glow, vignette, grain, light/lens, stylized | Working (250 packages) | |
| Intensity, stacking, ordering, enable/disable, duplicate/remove | Working | `enabled` honoured in `passes_with` |
| Presets / non-destructive | Working | `AppliedFilter` is a recipe |
| Chroma key / background removal / cutout | Working (cutout = model-backed) | licence noted in audit |
| Masks (shape/position/size/rotation/feather/invert) | Working; **mask keyframes Remaining** | |
| Layer opacity, blend modes, PiP, multi-layer | Working | |
| Preview == export | Working by construction — one compositor, one `shader_passes_at` | |
| Brightness…blacks, hue, HSL, RGB curves, colour balance, vignette | Working | `concat.adjust`, `capcraft.adjust-plus` |
| LUTs / presets / reset | Working | |
| SDR / wide colour / HLG / PQ preserved | **Unchanged** — no colour-pipeline code was touched | verify with the colour tests |

## 5. Speed, text, audio

| Capability | Status |
|---|---|
| Variable speed, presets, custom curves, ease, slow/fast, freeze sections, reverse | Working |
| Optional optical-flow interpolation | **Partial** — block match, not true optical flow (audit F-08). Rename or qualify. |
| Audio handling on retime | Working (audio timing kept; see the standing rule) |
| Text layers, font select + import, size/weight/colour/outline/shadow/background/spacing/align/position/rotation | Working |
| Animated text, presets, subtitle templates | Working |
| Word/sentence timing, editable segments, SRT import+export, styling | Working |
| Auto captions (local ASR) | Working, unmeasured; multi-language depends on models present |
| TTS (multiple voices, language, editable audio track) | Working via sherpa-onnx, unmeasured |
| Multi-track audio, volume, fades, trim/split, waveforms | Working |
| Speed/pitch, noise reduction, voice enhance, loudness normalisation | Working |
| Vocal isolation / split, EQ, audio effects | Working (audio packages) |
| Voiceover | Working |

## 6. AI tools — what is real, and what a name claims

| Tool | Reality | Status |
|---|---|---|
| Background removal / cutout | ONNX person-matte model, on device | Working, unmeasured |
| Motion tracking | engine + UI | Working, unmeasured |
| Stabilisation | present | Working, unmeasured |
| Auto reframe | present | Working, unmeasured |
| Beat detection | present | Working |
| Auto editing ("AutoCut") | **fixed excerpts, not semantic** | **Partial** — must be qualified in UI |
| ASR / captions | whisper.cpp / sherpa-onnx | Working, unmeasured |
| Noise removal / vocal isolation / enhance / relight | present | Working, unmeasured |
| Flicker reduction | present | Working, unmeasured |
| AI stickers | not present as generative; sticker system exists | **Remaining** |
| Smart search | not present | **Remaining** |
| Camera tracking | present | Working, unmeasured |
| "Optical flow" | block match | **Partial** |

No cloud endpoints are hardcoded; models are downloaded separately and are **not** in the base APK.

## 7. Media library, export, reliability

| Capability | Status |
|---|---|
| Effects/filters/transitions/text presets/stickers/shapes/animation presets/audio effects | Working (250 packages + user presets) |
| Importable LUTs | Working |
| Install/organise/search/preview/remove packs | Partial — search exists; pack install **Remaining** |
| MP4+, resolution, fps, bitrate, codec, audio, hardware encoding | Working |
| Capability-gated settings (query the device) | **Implemented 2026-12-08** — audit F-05. `engine/Encoders.kt` walks `MediaCodecList` for encoder (not decoder) capabilities and reports the largest short side, whether 60 fps is accepted at 1080, and whether the answer came from silicon. The export sheet closes the resolution stops this device cannot encode, snaps a too-large choice down, and says plainly when encoding will be software or when the device reported nothing. Unverified on hardware: the logic compiles against the SDK's own signatures, no phone has run it. |
| HDR export | **Remaining** (SDR today) |
| 4K/60 where supported | Working where the device allows; unverified |
| Progress, cancel, failure recovery, integrity check | Working |
| Preview vs export quality independent | Working (preview proxy, export original) |
| Backward compat / migrations | Working |
| Undo/redo reliability, no corrupt saves | Working in the engine; **S1 UI save-swallowing open** (audit F-01/F-02/F-03) |
| No second rendering/keyframe architecture | Held — effect keys reuse `AppliedFilter`/`SetEffectKey`; the UI is a caller, not a parallel model |
| GPL without review | None added |

---

## 8. The honest remaining list, in the order it should be tackled

1. **Measure the proxy change on a device** (the strategy's P-1 gate). Without this, the top
   performance change is unproven.
2. **Keyframe panel**: a key row, prev/next key, draggable keys, per-param runs, bezier ease editor.
3. **Keyframe transitions** and **mask** parameters (same model, more diamonds).
4. ~~**Export capability gating** (audit F-05)~~ — **done for resolution**, see §7. Frame rate
   gating and codec choice (HEVC, 10-bit, HDR) are still hardcoded and remain.
5. **UI save-error surfacing** (audit F-01/F-02/F-03) — the most serious correctness risk.
6. **Preview readback removal** / adaptive preview quality / instrumentation (strategy P-3, the
   instrumentation the mission asks for).
7. **Qualify "optical flow" and "AutoCut"** in the UI so a label does not outrun its algorithm.
8. Cross-project copy/paste; pack install; HDR export; AI stickers; smart search.

---

## 9. Builds delivered from this work

Every commit below produced a working arm64 debug APK, published in 30 MB parts on the
`apk-artifacts` branch (the fork is read-only to `git push` from CI, so the parts go up through the
contents API; see `docs/BUILD.md`).

| Commit | APK | Bytes | SHA-256 | Contents |
|---|---|---|---|---|
| `53b2736` | `capcraft-53b2736-arm64-debug.apk` | 146,288,289 | `4fe4dd8be55e6f707227f0ba00e7b5624d8b2a35f799b7ee80d8ca808608e758` | Proxies, effect keyframes, key navigation, export capability gate |
| `220093d` | `capcraft-220093d-arm64-debug.apk` | 146,288,289 | `906e39654a6a09a181fba51fb4ae920de1cc977bf08243eab048f61c6584355c` | As above, plus the effect panel no longer hiding animatable knobs |

`53b2736` was verified, not assumed: reassembled from its five parts and checked byte-identical to
the manifest's SHA-256; zip integrity OK; 136 entries; 12 dex files; `AndroidManifest.xml` present;
APK Signing Block present; one ABI (`arm64-v8a`) with the six native libraries (`libcapcraft_android.so`
83.2 MB, `libonnxruntime.so` 21.7 MB, `libsherpa-onnx-c-api.so` 4.5 MB, `libc++_shared.so`,
`libjnidispatch.so`, `libandroidx.graphics.path.so`). Package `io.github.artcraftandroid.capcraft.debug`,
version `0.0.4-beta` (code 401). `Encoders` and `KeyframeDiamond` were both found in the dex, so the
work described above is genuinely inside the artifact rather than merely in the tree.

### Test status at `220093d`

`cargo test` reports 151 passed, 1 failed, 2 ignored and "4 targets failed". That is **identical to
the baseline at `2af377a`**, which also reported 151 / 1 / 2 and 4 targets - the one named failure is
`decode::tests::a_webm_alpha_layer_survives_the_decoder`, which already failed there. The count matters
more than the absent name, because the annotation is cut at 900 characters and only ever shows the tail
of the list.

The app's own unit tests, run locally through `scripts/kotlin-tests.sh`, are `OK (20 tests)`: the eight
save-state and close/delete tests, seven for keyframe navigation, and five for which knobs the effect
panel offers. CI's `./gradlew testDebugUnitTest` is the same set with the real classpath.

**Not verified, and not claimed:** this APK has never been installed or run on a device or emulator
here. Everything in this document that would need a phone - frame rates, the proxy speed-up, memory,
thermal behaviour, whether the 4K stop is actually hidden on a given phone - remains unmeasured.
