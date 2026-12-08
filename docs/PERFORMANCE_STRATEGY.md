# Performance strategy: priorities, targets and a protocol that produces numbers

**Status:** strategy + protocol. **No Android performance number exists yet.** Everything below is
ordered by expected value per unit of risk, and every claim about a gain is explicitly a
*hypothesis* until §4 has been run on a device.

Companion to `docs/PERFORMANCE.md` (the one measurement that could be taken without a phone: the
save cost) and `docs/audit-2026-12-07.md` (F-06 and the other findings).

---

## 1. The honest starting point

| What we know | Evidence |
|---|---|
| The engine caches, pools, prefetches and reuses GPU buffers already | `prefetch.rs`, `gpu.rs:706-798`, `session.rs:1141-1162` |
| Hardware decode **and** encode are already selected on Android | `hardware.rs:168-173` (`h264/hevc/av1_mediacodec`), `hardware.rs:33-36` |
| Proxies were **never generated at all** — `proxy::ensure` had no caller | `proxy.rs:1-19`; `session.rs:1169`, `:1394` (`proxy: false`); grep for `proxy::ensure` found only the module and its tests |
| Every preview frame is read GPU→CPU to become a bitmap | `gpu.rs:2104-2132`, `:3592` |
| Preview decodes **originals**, compositing at ≤1080 short side | audit F-06, `session.rs:1169` |
| Save cost was measured and reduced 50–83 % overhead → 5–10 % | `docs/PERFORMANCE.md` §1 |
| **No frame-time, memory, thermal or export-speed number exists** | this document |

The last row is the one that governs everything: **we cannot prioritise by evidence we do not have.**
So the strategy is: (a) state the hypotheses, (b) give a protocol that will settle them in one
afternoon with one phone, (c) name the changes most likely to win, in order, and (d) refuse to claim
any of them until (b) has run.

## 2. Hypotheses, ranked by expected value

| # | Hypothesis | Change to the product | Expected effect | Cost | Risk |
|---|---|---|---|---|---|
| **P-1** | Playback reads original resolution where a proxy exists, and the decode dominates frame time | Use `Reading::Proxy` while `Motion::Playing`; original when paused | **Largest single preview win on 4K** — likely 2–5× fewer dropped frames | **One policy expression** + a setting | A proxy looks soft; must not apply when paused |
| **P-2** | Preview composites and decodes larger than it displays | Cap preview decode to the preview size (the monitor already knows its `width`/`height`) | Large on 4K, moderate on 1080p | Small | Quality when paused; same policy as P-1 |
| **P-3** | Per-frame GPU→CPU readback is a bottleneck at 30/60 fps | A preview path that keeps the frame on the GPU (surface/`ImageReader`) instead of a bitmap | Potentially large; removes an 8 MB copy per frame | **Large** — a new Android preview surface, outside the engine | High — new integration surface, device variance |
| **P-4** | Scrubbing re-renders frames that did not change | Plan-hash frame cache (C-12) | Smooth scrubbing, no change on playback | Medium | Cache memory; correctness of the hash |
| **P-5** | Effects run at output resolution even when off-screen or small | Region/tile rendering, effect LOD (C-11) | Moderate on layered projects | Medium | Visual equivalence must be proven |
| **P-6** | Large stills are materialised at full size | Scaled decode for preview/export; tiling only for 1:1 (architecture §7) | Prevents OOM on 48 MP stills | Small–medium | None if output never exceeds source |

**P-1 and P-2 are the same insight** ("the preview should not pay for resolution it does not show")
and are the only two that are both cheap and in-tree. P-3 is the one that could change the product's
feel but is the riskiest; it must not be started before P-1 is measured.

## 3. What must **not** be done before measurement

- Do **not** add `libplacebo`, OpenCV or libvips "for performance" (see `INTEGRATION_CANDIDATES`
  C-6…C-8). Each adds megabytes and a second GPU or CPU path for a gain that has not been shown to
  be needed.
- Do **not** rewrite the compositor in GLES or Media3. The renderer is not the measured bottleneck;
  the *inputs* to it are (resolution, readback).
- Do **not** build the plan-hash cache before scrub timings say scrubbing is slow.
- Do **not** optimise `params_at`'s linear scan. It is O(keys) per parameter per frame with a small
  constant; it will not be measurable until everything else is.

## 4. The measurement protocol (run this first, one phone is enough)

### 4.0 Equipment and setup

- One Android phone (arm64, API ≥ 26), **not** an emulator.
- The debug APK from CI (when CI is green — see `INTEGRATION_CANDIDATES` §4 step 0).
- Three fixed projects, committed as fixtures so runs are comparable:
  1. **`1080-single`** — one 1080p/30 clip, 30 s.
  2. **`4k-single`** — one 4K/30 clip, 30 s.
  3. **`layered`** — three 1080p clips on separate tracks with two effects and one transition, 30 s.
- Phone **cold** at each run (screen off 2 min); same charger state; `adb shell dumpsys
  thermalservice` recorded before and after.

### 4.1 The measurements, and how to take each

| Metric | How | Where the number comes from |
|---|---|---|
| **Frame time / FPS** | Play each fixture for 30 s, `adb logcat -s CapCraft:V` | The engine's existing 2-second playback log lines; if they do not include FPS, add a counter (small, testable) |
| **Dropped frames** | Same log | Count of skipped frames per 30 s |
| **Scrub latency** | Drag the playhead across 10 s, 3 times | Time from touch to last frame, from the existing scrub logs (`SCRUB_REST_MS` is 150 ms) |
| **Memory** | `adb shell dumpsys meminfo <pkg>` during playback | PSS total, and native heap |
| **CPU** | `adb shell top -H -p <pid>` 5 s sample | Total %, and per-thread |
| **Export time** | Export each fixture at 1080p30 | Wall clock, plus the export's own progress log |
| **Thermals** | `dumpsys thermalservice` before/after 5 min of playback | Status and any throttling |
| **Save cost** | already measured (`docs/PERFORMANCE.md`) | — |

Log skeleton (to be filled by the run; **empty until then**):

| Fixture | FPS | Dropped / 30 s | Scrub ms | PSS MB | CPU % | Export s | Thermal |
|---|---|---|---|---|---|---|---|
| 1080-single | — | — | — | — | — | — | — |
| 4k-single | — | — | — | — | — | — | — |
| layered | — | — | — | — | — | — | — |

**This table is the deliverable of the protocol.** Until it has numbers, every section below is
planning.

### 4.2 Targets (proposed, to be ratified against the first run)

These are *targets*, not predictions. The first run sets the baseline; the targets are where a
good build should land, and they are deliberately modest so hitting them is meaningful.

| Metric | Baseline | Target | Why this number |
|---|---|---|---|
| `1080-single` playback | TBD | **≥ 29.5 fps**, 0 dropped | A single 1080p clip must play perfectly; anything less is a defect |
| `4k-single` playback | TBD | **≥ 28 fps** | Proxy or capped decode should get close to the 1080 case |
| `layered` playback | TBD | **≥ 24 fps** | Three layers with effects is the realistic worst case for phone editing |
| Scrub response | TBD | **≤ 120 ms** to the first frame | Below the ~150 ms the scrub already targets |
| PSS during `4k-single` playback | TBD | **≤ 600 MB** | Leaves headroom on a 4 GB phone |
| Export `1080-single` at 1080p30 | TBD | **≥ 2× realtime** | Hardware encode should beat this easily |
| Thermal | TBD | **no throttle in 5 min** | Editing sessions are short; sustained throttle is acceptable only in export |

## 5. Change plan, in order, each gated on a measurement

### P-1 — Proxies while playing — **implemented 2026-12-08, pending device measurement**

**Correction to the original diagnosis.** This document said "proxies are generated and never
requested". That was wrong in the more damaging direction: **`concat_host::proxy::ensure` had no
caller anywhere in the tree.** `proxy.rs` was declared `pub mod proxy;` and was otherwise dead code.
No proxy was ever written, so the reader pool never had one to adopt, so `proxy: false` was not a
policy choice between the proxy and the original — there was only ever the original. The
subsystem's own doc comment ("playback and the filmstrips read it instead of the original") and its
test `a_written_proxy_is_read_for_a_moving_picture_only` described an intent nothing implemented.

**The change, in two halves — both were needed.**

1. **Generate.** New `capcraft_android::proxies` mirrors the existing `scrubs` module: `see_to()`
   walks `scrubs::videos()` (so proxies and scrub copies can never disagree about which files are
   footage, and both skip `placeholder` items) and calls `concat_host::proxy::ensure` for each, with
   the probed geometry, colour range and the real HDR flag. Called from three sites, all after the
   edit has landed: `MobileSession::open`, `State::changed` (every edit) and the import path. A
   `HashSet` guards each file to one ask, and `ensure` is itself free to repeat.
2. **Read.** `session.rs frame()` now sets `proxy: motion == Motion::Playing`.

**Why this is safe even while the copy is still being written.** `ReaderPool::path_for` substitutes a
proxy only when one has been *adopted*, and a proxy whose file has gone is forgotten with the
original serving the frame (its test `a_dead_proxy_falls_back_to_the_original`). So asking for a
proxy that does not exist yet reads the original — the change cannot produce a black frame, a missing
frame, or a stale one. It degrades to exactly today's behaviour until the copy lands.

**Quality is not reduced where it is looked at.** Paused frames, stills and export keep
`proxy: false`. The frame a user stops on, inspects, or delivers is always the original. Only motion
reads the stand-in, which is what `FrameSpec::proxy`'s own doc describes.

**Cache hygiene.** `proxy::sweep` was also dead code. New `proxies::sweep` runs at open beside
`scrubs::sweep`, removing copies for media that has left the project or a file that changed on disk
(the path is keyed on size and mtime). Without it, deleting a clip would have orphaned its proxy in
`project/cache/proxy` for the life of the project.

**Still unmeasured.** No device or emulator was available, so the gate below is **not** satisfied —
only made testable. `proxy: true` costs nothing when no proxy exists; whether it *helps* depends on
whether 4K decode is resolution-bound on the phone in hand. That is the experiment, and it has not
run.

**Why it should work.** The proxy is already generated at long-side/2 (`proxy.rs:43`) and adopted by
the reader pool; the decode cost of a 4K frame is dominated by resolution. The code already
anticipates this behaviour ("a larger-than-HD file gets one… playback and the filmstrips read it
instead of the original", `proxy.rs:6-13`) — the mobile session simply does not ask.

**Gate.** `4k-single` FPS improves by ≥ 20 %, and no visible quality complaint when paused.
**If it does not improve, revert and record why** — that would mean decode is I/O- or codec-bound,
not resolution-bound, which is itself a valuable finding.

### P-2 — Cap preview decode to preview size

**Change.** The monitor already receives `width`/`height` of the target; ensure the decoder is asked
for no more than that (the decoders take a scale factor today for previews — verify before changing).

**Gate.** Composed with P-1, `4k-single` reaches the target; `1080-single` does not regress.

### P-4 — Plan-hash frame cache (only if scrubbing misses its target)

**Change.** Cache the last N composed frames by plan hash (`UNIFIED_RENDERING_ARCHITECTURE` §5).

**Gate.** Scrub latency ≤ 120 ms; cache memory bounded and measured.

### P-3 — Remove the preview readback (largest, riskiest, last)

**Change.** A preview surface that keeps pixels on the GPU. This is outside the engine (an Android
view) and the most invasive change in this document.

**Gate.** Before any implementation: a spike proving a frame can reach an `AndroidView`'s surface
from wgpu on at least two GPU vendors with no CPU copy. **Expected to be the riskiest item on this
list**; if the spike fails, the readback stays and P-1/P-2 carry the performance work.

## 6. Low-memory and low-end devices

The brief asks for fallback behaviour. Current and proposed:

| Condition | Behaviour today | Proposed |
|---|---|---|
| Device has no hardware decoder for a codec | Software decode, silent (`hardware.rs:40-43`) | keep |
| MediaCodec sessions exhausted | Software decode beyond `MEDIACODEC_READERS` (`hardware.rs:37`) | keep; report the count in the protocol |
| Texture pool over budget | LRU eviction (`gpu.rs:666-678`) | keep |
| Proxy cannot be generated | Logged, original read (`proxy.rs:143`) | keep |
| **Very large still** | Materialised at full size — **OOM risk** | P-6 scaled decode |
| **Low RAM device** | Nothing specific | A `machine.rs` policy: smaller texture budget, fewer prefetch frames |

`machine.rs` and `memory.rs` already exist for this; the proposal is only to use them to pick a
quality tier, which is a small change.

## 7. How each claim in this document can be falsified

| Claim | Falsified by |
|---|---|
| P-1 helps | No FPS gain on `4k-single` |
| P-2 helps | No FPS gain beyond P-1, or a quality complaint at pause |
| P-3 matters | Preview already reaches target FPS with P-1+P-2 |
| P-6 is needed | No OOM/ANR on 48 MP stills in practice |
| The renderer is not the bottleneck | Profiling shows GPU time dominating frame time on `layered` |

## 8. Relationship to the audit's findings

- **F-06** ("preview decodes originals") → **P-1 + P-2**, here, with a protocol.
- **The readback** (audit §"GPU buffer reuse" table) → **P-3**, last.
- **Proxy generation cost on import** — not addressed here; it is the price of P-1 and already
  exists in the design.
- Everything else in the audit's performance list is `PROOF OF CONCEPT` or rejected in
  `INTEGRATION_CANDIDATES`.

## 9. What is verified in this document

Nothing in §4 or §5 is verified. The file references in §1 were read. **The save-cost table in
`docs/PERFORMANCE.md` §1 is the only measured performance result the project has**, and it is a
desktop measurement.
