# A unified image/video rendering architecture

**Status:** proposal. Nothing here is implemented. It is written against the engine as it is at
`cf85e26`, and it deliberately **extends** rather than replaces it — the mission forbids replacing
the renderer, and the audit found no reason to.

---

## 1. What the brief asks for, and what already exists

The brief wants one architecture that supports multiple layers, video and image sources, text and
overlays, non-destructive effect stacks, independent per-parameter keyframes, masks, colour
adjustment, transitions, preview and final render — with **an image usable as a still source in the
same composition**, and **the same effect definitions working on images and video**.

The good news, established in `OPEN_SOURCE_EDITOR_RESEARCH` §4: **this architecture already exists.**
The engine is already source-agnostic and layer-based:

- `FramePlan` (`plan.rs:757`) is "the frame at an instant": a canvas colour, an ordered list of
  `PlannedLayer`s, treatments, an output signal. Nothing in it says "video".
- `PlannedLayer` (`plan.rs:237-305`) holds `media: PathBuf` **plus** an optional `source: Option<Arc<Frame>>`
  (`plan.rs:268`). A decoded video frame and a still photograph are the *same* thing at that point:
  an `Arc<Frame>`. A title is a layer whose `source` was painted by `concat-text`.
- Effects are `ShaderPass`es over layers (`plan.rs:284`), described by the catalogue from parameter
  maps — `params_at(at) -> BTreeMap<String, f64>` (`catalogue.rs:626`) — so any package that draws a
  picture works on any layer regardless of where its pixels came from.
- Masks exist twice, both per-layer: a matte image (`plan.rs:288`) and an analytic shape
  (`plan.rs:292`).
- Preview and export share **one** frame-plan and **one** effect evaluation path
  (`catalogue.rs:1187`; `export/lib.rs:2131`).

So the answer to "design a unified creative engine" is: **it is already unified along the axis that
matters — sources and effects.** What is not yet unified is the *editing surface*: stills and video
are edited through different app flows, and effect parameters cannot be keyed from the phone. This
document therefore specifies three narrow things — an effect-parameter model that reaches the UI,
a still-image path through the same plan, and the caching/invalidation that keeps both fast — and
refuses to propose a new renderer.

---

## 2. The layer model, as it stands (do not rebuild it)

```
FramePlan
├── canvas: [u8;4]              what shows where nothing covers
├── output: Signal              SDR | SdrWide | Hlg | Pq
├── treatments: [PlannedTreatment]   whole-frame looks (grade, LUT)
└── layers: [PlannedLayer]      bottom-most first
     ├── clip, track, clip_start, clip_length
     ├── media: PathBuf            ← OR ─┐
     ├── source: Option<Arc<Frame>>      │  either a file to decode
     ├── source_time, speed, paced      │  or pixels already in hand
     ├── warp, crop, flip_h, flip_v     │
     ├── transform: Transform           │  placement, resolution-independent
     ├── effects: [ShaderPass]          │  the non-destructive stack, resolved per frame
     ├── mask: Option<Arc<Frame>>       │  matte
     ├── shape: Option<ShapeMask>       │  analytic mask
     ├── transitions: [Transition]      │  what the cuts do at this frame
     ├── blend: Blend, opacity: f32     │  how it meets what is beneath
     └── overscan: f32                  │  for titles painted larger than the frame
```

Two properties are worth stating because they are what make "unified" cheap:

1. **`source` wins over `media`.** A layer with a `Frame` needs no decoder. Stills, freeze frames,
   titles, stickers, shapes and painted overlays are all this case already (`PlannedLayer::picture`,
   `plan.rs:311`). **An imported still photo is a one-frame video with `source_time` fixed** — not a
   new kind of layer. This is the single design decision that makes the brief's "image as a still
   visual source" already true.
2. **`effects` is already resolved from keyed parameters.** `shader_passes_at(effects, at, …)`
   (`catalogue.rs:1187`) calls `params_at(at)` per applied filter. So "the same effect works on an
   image and on a video frame" is already true at the shader level; it is only the *UI* that does
   not admit it.

## 3. Effect parameters: most of the model already exists

I first assumed the app could not render per-effect controls because parameters are an untyped
`BTreeMap<String, f64>` (`model.rs:267`). **That assumption was wrong, and checking it changed the
design.** The engine already has a fully typed parameter declaration and already exposes it:

- **`manifest::Param`** (`concat-effects/src/manifest.rs:213-249`) declares, per parameter:
  `key`, `label`, **`group`** (the panel subhead), **`kind`** (`Float`, `Int`, `Bool`, `Enum`,
  `Color`, `Point`, colour-wheel), **`min`**, **`max`**, **`default`**, **`step`**, **`unit`**,
  `values`/`labels` for enums — **and `animate: bool`, "whether the control can carry keyframes"**.
  Manifests are validated on load (duplicate keys, `min > max`, default out of range, missing label).
- **`ParamInfo`** (`capcraft-android/src/frames.rs:95-110`) already carries `key`, `label`, `min`,
  `max`, `default`, `step`, `unit` **across UniFFI**, generated by `packages(kind)`
  (`frames.rs:115`) for effects, filters, audio, transitions and generators.

So **the brief's requirement — "a reusable architecture that allows future compatible effects to
support keyframes without each effect requiring a separate animation implementation" — is already
the engine's design.** `Param::animate` is Kdenlive's `keyframe` vs `constant` distinction, already
declared per parameter, already validated, already in the package manifest. No effect crate
implements animation; one generic model does.

### 3.1 The four things actually missing

| Missing | Where | Size |
|---|---|---|
| `Param::animate` is **not** forwarded by `ParamInfo` | `frames.rs:95-110` | one field |
| `Param::kind`, `group`, `values`/`labels` are **not** forwarded | same | four fields |
| **The current values and keys of an applied effect are not readable** over FFI — only the package's *declaration* is | `session.rs` `TimelineView` | one record + one view field |
| `SetEffectKey` / `ClearEffectKey` / `ClearEffectKeys` are **not exported** | `session.rs` | three thin wrappers |

Nothing else. The descriptor type, the ranges, the defaults, the animatability and the validation
all exist and are tested.

### 3.2 The shape of the addition

Extend the existing records rather than invent new ones:

```rust
// frames.rs — extend what is already there
pub struct ParamInfo {
    // ... key, label, min, max, default, step, unit (present today)
    pub kind: String,     // "float" | "int" | "bool" | "enum" | "color" | "point" | ...
    pub group: String,
    pub animate: bool,    // the manifest's own flag
    pub values: Vec<f64>, // enum only
    pub labels: Vec<String>,
}
```

and a read view of an *applied* effect, for the panel:

```rust
pub struct EffectParamView { key: String, value: f64, keys: Vec<KeyView> }
pub struct KeyView { at: f64, ease: KeyEase, value: f64 }
pub struct EffectView  { entry: usize, id: String, enabled: bool, params: Vec<EffectParamView> }
```

`EffectView` is a projection of `Clip::video_effects` (`model.rs:2052`), which the engine already
has; it needs a place on `TimelineView`. **This is plumbing, not architecture.**

## 4. Effect keyframing: the exact gap and the exact fix

`OPEN_SOURCE_EDITOR_RESEARCH` §0.3 established that the engine is complete and the app is not.
Restating the contract so implementation has no ambiguity:

| Requirement from the brief | Status | Mechanism |
|---|---|---|
| Independent curves per effect instance | **Done** | `AppliedFilter::keys` is per instance |
| Independent curves per parameter | **Done** | `BTreeMap<String, Vec<ParamKey>>` |
| Intensity, radius, strength, opacity, position… | **Done** — any named param | `params_at` |
| Linear and eased interpolation | **Done** — linear + cubic bezier, **plus named presets** | `Ease::apply`; `KeyEase::{LINEAR,IN,OUT,IN_OUT}`, `PRESETS` (`model.rs:1218-1243`) |
| **Stepped/hold** | **Missing** | see §4.1 — not an enum variant, because `KeyEase` is four numbers |
| Clip-relative vs timeline-relative | **Clip-relative, by design** | `at` is a fraction of the clip |
| Correct when moved/trimmed/split/extended | **Done** | `rewindow_keys` (`model.rs:2492`) |
| Saving and restoring | **Done** | `wire::runs` (`model.rs:275`) |
| Consistent preview and export | **Done** | one `shader_passes_at` |
| Cache invalidation on keyframe change | **Done** | the `revision` bump invalidates the flat cache (`session.rs:1141`); texture pool is LRU |
| Compatibility with clip-level keys | **Done** — separate stores, same `Track`/`Key` shapes | `Clip::keys` vs `AppliedFilter::keys` |

**The only implementation work is: one FFI method to set a key, one to clear it, and the descriptor
list to render it.** The brief's warning — "do not simply copy the clip transform animation system
and assume it solves effect animation" — is well taken, and the answer is that we should not copy
it: the engine already applies the *same* `Track` type to a *different* storage map, which is the
right factoring. The one thing the clip-level system does that effect keys do not is the **"key every
property at once" button** (`session.rs:1206`). For effects, per-parameter keys are the correct unit;
a "key all parameters of this effect" affordance is a UI nicety, not a model change.

### 4.1 A worked example (to make the contract concrete)

Document fragment for a clip with a keyed vignette:

```json
"videoEffects": [{
  "id": "concat.vignette",
  "params": { "strength": 0.4, "radius": 60 },
  "keys": {
    "strength": [
      { "at": 0.0, "value": 0.0, "ease": [0.0, 0.0, 1.0, 1.0] },
      { "at": 0.5, "value": 0.8, "ease": [0.42, 0.0, 0.58, 1.0] },
      { "at": 1.0, "value": 0.2, "ease": [0.42, 0.0, 0.58, 1.0] }
    ]
  }
}]
```

`ease` is **four numbers** — a CSS-`cubic-bezier(x1,y1,x2,y2)` — which is how a document has stored
it since the curve editor (`model.rs:1170-1182`). Named spellings `"linear"`, `"in"`, `"out"`,
`"inOut"` are still *read* for older documents (`from_name`, `model.rs:1235-1241`) but are no longer
written. `KeyEase::PRESETS` already gives the panel its four chips
(Linear · In · Out · In · Out).

At `at = 0.25`, `strength` resolves to about `0.3` (eased between 0.0 and 0.8); at `0.75` it eases
down toward `0.2`. `radius` is untouched and stays `60`. **All of that works today.**

### 4.1 `Hold` is a real design decision, not a one-line enum addition

My first draft said "add `Ease::Hold`, an additive enum variant". **That is impossible as stated
and the plan must say so.** `KeyEase` is `[f64; 4]` (a bezier) with `#[serde(transparent)]`, and
`Ease::apply` is linear-or-bezier (`animate.rs:69-74`). A cubic bezier **cannot** express a step.

Two honest options, for review before any code is written:

1. **A sentinel curve** that `Target::value_at` recognises as "hold" (e.g. a degenerate bezier the
   editor can never produce). Cheapest; but it puts a semantic overload into a numeric type, and a
   hand-edited document could produce a step by accident.
2. **Widen the wire type** to an enum — `{"bezier":[a,b,c,d]}` or `{"hold":true}` — with a
   deserializer that still reads a bare array and the old names. Honest and extensible (it would
   also allow a future *smooth/Catmull-Rom* mode, which MLT has and we do not). Costs a document
   format change, which needs the `document_version` treatment and a migration test.

**Recommendation: option 2**, done once, in its own change with its own round-trip test — because a
third interpolation mode is likely (MLT and Kdenlive both ship smooth-spline), and a sentinel would
have to be replaced later anyway. This is a *document format* decision and needs sign-off before
implementation.

## 5. Caching and invalidation (the part that keeps it fast)

The architecture already has two caches; the proposal is to add a third and make its key explicit.

| Cache | Key | Invalidation | Status |
|---|---|---|---|
| Flat clip list | document `revision` | revision bump on any edit | present (`session.rs:1141`) |
| GPU texture pool | frame identity | LRU to a memory budget | present (`gpu.rs:638-678`) |
| **Rendered frame** | **hash of the `FramePlan`** | plan-hash differs | **proposed (C-12)** |

`FramePlan` is the complete input to a frame: time, size, canvas, every layer's source identity,
transform, resolved effect passes, mask, transitions, blend, opacity. Two plans that hash equal
produce identical pixels — so a hash of the plan is a sound cache key. This is the same idea as
Blender's compositor cache and Natron's per-node cache, reduced to what a phone needs: **one frame
back, not a graph of intermediates**.

**Why this matters specifically for keyframes**, which the brief calls out: a keyframe drag changes
only `params`/`keys`, which changes the resolved `ShaderPass` values inside the plan, which changes
the hash — so a dragged keyframe invalidates exactly the frames whose evaluation changed, and
nothing else. The revision-based cache is too coarse for this (any edit invalidates the flat list);
the plan-hash cache is the right granularity once scrubbing performance is the bottleneck. **Do not
build it before the measurement shows it is needed** (`PERFORMANCE_STRATEGY` §3).

## 6. Stills through the same plan (image mode as a special case of video)

A still photo becomes a layer with:

- `media` = the file (so it can be decoded at whatever resolution the target needs), or `source` =
  an `Arc<Frame>` when the app already has pixels;
- `source_time` = a fixed instant, `speed` = 0, `paced` = false, so every frame reads the same picture;
- `clip_length` = however long the still is on the timeline (a photo shown for 4 s is a 4 s clip);
- `effects`, `mask`, `shape`, `transform`, `blend` identical to a video layer's.

**That is the entire integration.** No separate still renderer, no separate effect path, no
`ImagePlan`. The editing UI may differ (cropping a photo is a different gesture from trimming a
clip), but the *document and the renderer do not*.

The one thing that genuinely differs is **memory at high resolution**: a 48 MP photo is 192 MB as
RGBA8. That is what §7 is for, and it is why the brief's "image as a still source" is cheap and
"high-resolution image processing" is not.

## 7. High-resolution stills: tiling, the one place a new mechanism is needed

`concat-render` composites at the output resolution (preview ≤1080 short side; export at the
project's size). A 48 MP still on a phone must **never** be materialised at full size to be
previewed. The proposal, taken from the GEGL/libvips idea (demand-driven, tiled) and Blender's
region rendering:

1. **Preview**: decode the still to the preview's size (the decoder can scale), composite normally.
   Already possible; the policy question is only "which copy does the monitor read", the same one
   the proxy work answers for video.
2. **Export**: if the output size is below the source's, the same scaled decode applies. Only an
   export *at or above* the source resolution needs the whole picture — and then it is bounded by
   the output size, which the user chose.
3. **If and when a genuinely full-resolution edit is needed** (a crop of a 48 MP photo at 1:1), tile
   the *decode and effect evaluation* into `FramePlan`-sized regions and composite per tile.
   `FramePlan` already names an output rectangle implicitly by its `width`/`height`; a tiled render
   is a loop over sub-rectangles with the same plan. **No new architecture; a loop around the
   existing one.**

This is deliberately listed as future work: for phone-sized stills today, (1) and (2) are sufficient,
and (3) is only needed when a user zooms to 1:1 on a very large image.

## 8. Transitions and composites: already correct

- Transitions are `TransitionPass`es resolved by `transition_pass`
  (`catalogue.rs:1191`) and applied per layer at the cuts (`plan.rs:298`), with the compositor's
  `combine` (`compositor.rs:34-44`) doing the two-input blend. Sixteen kinds are in the catalogue.
- There is **no node graph**, and §3 of the research argues there should not be one. Layers plus
  per-layer effect stacks cover the brief's list. A node graph would be a large UI and evaluation
  cost for an expressiveness gain that phone editing does not need.

## 9. What this document explicitly does **not** propose

- No new renderer, no replacement of wgpu, no move to OpenGL/Media3 surfaces.
- No node graph.
- No second keyframe system — the `Track`/`Key`/`ParamKey` model stays the only one.
- No new native dependency.

## 9.1 Open questions for review

1. **`Hold` representation** (§4.1): sentinel bezier, or widen `ease` to an enum with a migration.
   Recommendation: widen, but it is a document-format decision, so it is explicitly *not decided
   here*.
2. **Whether `Param::animate` should hide non-animatable parameters from the keyframe UI**, or merely
   grey them. Kdenlive greys and disables; recommend the same.
3. **Whether effect keys should be settable on audio filters too** (`filters`, `model.rs:2049`) —
   the model already stores them there (`rewindow_keys` iterates `filters.chain(video_effects)`,
   `model.rs:2519`), so this is a UI scoping question, not a model one.

## 10. Acceptance criteria for the proposal, when it is implemented

1. A keyed effect parameter produces different `ShaderPass` values at 0 %, 50 % and 100 % of a clip,
   proven by a Rust test on the export path (not only the model).
2. A still image and a video frame with the same effect stack produce the same effect output for the
   same parameter values, proven by a test that renders both through `FramePlan`.
3. A document with effect keys round-trips through save/load unchanged (already true; a test guards
   it) and through split/trim (already true; a test guards it).
4. **If** `Hold` is approved (§4.1, option 2): a held segment steps rather than interpolates, and a
   document written before the change loads unchanged (bare-array and named easings both).
5. No frame-time regression in the existing render benchmarks when no parameter is keyed.
