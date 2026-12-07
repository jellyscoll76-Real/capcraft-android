# Performance: what was measured, what was changed, what still needs a device

Performance is the project's next priority after reliability, and the rule for this work is the
one the audit set: **no optimisation without a baseline**. This file records the one baseline
that could be taken without a phone, the change that was justified by it, and the list of
things that cannot be answered here at all.

## 1. Save cost (measured)

**What:** `concat-host`'s `projects::save` — the write that runs 800 ms after every edit.

**How:** the same `projects.rs` compiled twice from the same harness — once from `HEAD`
(before this branch) and once from the working tree — each saving a document of 50, 200 and 500
clips for 30 iterations, on the development container (x86-64, debug build, `rustc` 1.100.1).
Source: `/tmp/bench` harness, numbers reproduced below.

| Document | Size | Before | After (first version) | After (final) |
|---|---|---|---|---|
| 50 clips | 25.8 KB | 1.39 ms | 2.09 ms (+50%) | **1.53 ms (+10%)** |
| 200 clips | 103 KB | 3.32 ms | 5.74 ms (+73%) | **3.58 ms (+7%)** |
| 500 clips | 257 KB | 7.11 ms | 12.99 ms (+83%) | **7.91 ms (+5%)** |

**What changed and why:** the change that made saves slower was the recovery copy this branch
added (`keep_last_good`): its first version re-parsed the whole document with `serde_json` on
every save to decide whether it was safe to keep. The measurements above are what sent it back.

- Reading the manifest twice and copying it (`fs::copy`) was *not* the cost — replacing both with
  a single read and `fs::write` changed nothing measurable (13.06 ms vs 12.99 ms at 500 clips).
- Removing the parse was nearly all of it: a variant that only checked the first byte saved
  5.5 ms of the 6.4 ms overhead at 500 clips (13.63 ms → 8.08 ms).
- The final version keeps a byte-level "looks like a whole document" check (`is_whole_document`)
  and lets `recover()`, which runs only when a project has already failed to open, do the real
  parse. Net cost: **5–10%**, inside the noise of the 500-clip case.

**Interpretation, honestly:** these are desktop debug-build numbers. A phone's storage is much
slower than the container's, so the *absolute* write time on a device will be larger; the
*relative* overhead of reading the document once more is likely similar or smaller (more of the
time is the filesystem). The save runs on a background dispatcher after a debounce, so even the
before-number never blocks the UI. **No device number exists for this.**

## 2. Per-frame thread spawn (changed, not measured)

`MobileSession::frame` used to spawn a fresh `std::thread` for every frame it returned — every
frame while playing — to prefetch ahead of the playhead. It now submits the same work to the
engine's existing `Prefetcher` on the `Playback` lane.

Why this is the right shape regardless of the number: the thread was created and destroyed per
frame, and its only job was to hand work to a pool that already exists. The pool also coalesces
and prioritises, which a bare `spawn` cannot.

**What is not claimed:** no frame-rate improvement is asserted. The effect is expected to be
small per frame and to matter most during playback on a thermally limited device. It must be
confirmed with the launch protocol in §4 before anyone says "faster".

## 3. Known costs, unchanged by this branch

These are recorded so they are not re-discovered:

| Cost | Where | Note |
|---|---|---|
| Preview decodes originals | `session.rs`, `proxy: false` | Frames are capped at 1080 short side for *output*, but the decode is full resolution. The prime suspect for dropped frames on 4K sources. |
| GPU readback per preview frame | WGPU → RGBA → bitmap | ~7.9 MiB per 1080×1920 frame, 3 recycled bitmaps. |
| Scrub path | 480 px, ≤15 fps, exact STILL after 150 ms | Deliberate; `SCRUB_REST_MS`. |
| Thumbnail LRU | 64 MiB | Filmstrips and waveforms. |

## 4. The device protocol (not run)

When a phone is available, in this order — the first two answer the questions §1 and §2 could
not:

1. **Baseline.** `assembleDebug`, install, open a 4K-clip project, and record `logcat` for the
   preview FPS/skip lines the engine already prints every 2 s. That is the "before".
2. **Playback, per-frame spawn.** Same project and scroll pattern on the build with §2's change;
   compare FPS and skipped-frame counts. Same device, same thermal state (start cold, wait
   between runs).
3. **Save.** Set `savelog` aside: time 30 edits with `adb shell` timestamps around the debounce,
   or simply read the save log line each write already emits.
4. **Export.** 30 s timeline at 1080p30 and 4K30, from a cold start, recorded with
   `dumpsys thermalservice` before and after.

Command reference, unchanged from the audit:

```
adb logcat -s CapCraft:V | tee baseline.log
adb shell dumpsys meminfo io.github.artcraftandroid.capcraft.debug
adb shell dumpsys thermalservice | head -40
```

Everything in §4 is **unverified** in this change.
