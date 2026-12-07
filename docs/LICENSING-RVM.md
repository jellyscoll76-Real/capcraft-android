# Licensing: the RVM model and the app's obligations

Status: **engineering note for release review, not legal advice.** Dates and clause
references were checked against the licences as published in December 2026. Counsel should
confirm before a public release; nothing here replaces that.

## What the app is

CapCraft for Android is **AGPL-3.0-or-later** (`LICENSE`), built on the Concat engine
(Jareer Abdullah and Concat contributors, AGPL-3.0-or-later). Source is published at
`https://github.com/jellyscoll76-Real/capcraft-android`.

## The dependency in question

**Robust Video Matting** (RVM), MobileNetV3 variant — Peter Lin and authors
(`https://github.com/PeterL1n/RobustVideoMatting`) — is licensed **GPL-3.0**
(`concat-vision`'s `models.rs` records it as `GPL-3.0`; the repository's `LICENSE` is
GPL-3.0).

It is the model behind **person removal ("Remove background")** and the person mask that
body-aware effects use.

### How it reaches the user

| Step | Fact | Source |
|---|---|---|
| Bundled in the APK? | **No** | `THIRD_PARTY_NOTICES.md`: "Downloaded models … are never bundled" |
| Compiled into the app? | **No** | Same; it is ONNX weights, loaded at run time |
| Downloaded by the app? | **Yes**, on first use | `models.rs` `MODELS[ModelId::Person]` |
| Where from? | The upstream GitHub release URL, with the Concat mirror as first choice | `models.rs` `upstream`, `concat-host/src/models.rs` |
| Verified? | Yes — pinned SHA-256 (`88d4…2828`) | `models.rs` |
| Modified? | No — verbatim copy | `THIRD_PARTY_NOTICES.md` |

## The legal question, stated plainly

The app is AGPL-3.0 **source**. RVM is GPL-3.0 **weights**, fetched at run time and used
only by that user. Three readings are defensible, and the difference matters:

1. **A separate work, not conveyed by us.** The APK contains no RVM code or weights; the
   user's device downloads it directly from the model's publisher. On this reading CapCraft
   never "conveys" RVM at all, GPL-3.0 never attaches to the app, and the obligation is
   only the attribution the app already gives.
2. **An aggregate.** Even if the download is treated as part of what CapCraft provides, the
   app and the weights are independent works merely distributed together, which GPL-3.0 §5
   expressly allows.
3. **A combined work.** If a court treated the app as forming a single program with RVM,
   the **whole** would have to be GPL-3.0-compatible. AGPL-3.0 §13 permits linking with
   GPL-3.0 and vice versa, so the combined-work outcome is still distributable — under
   GPL-3.0-or-later rather than AGPL-3.0-or-later, which is a **licensing change for the
   app**, not a prohibition.

**Why the risk is low as built:** reading 1 is the strongest, and the AGPL↔GPL-3.0
compatibility in §13 means even the worst reading yields a shippable result. What is *not*
acceptable is silence: a redistribution must carry the terms, which is why
`assets/LICENSE-GPL-3.0.txt` now ships in the APK and the Licences screen lists it.

## What this release therefore must do (checklist)

- [x] Attribute RVM, its authors, its source and its licence in `THIRD_PARTY_NOTICES.md` —
      present under "The cutout models".
- [x] Ship the **GPL-3.0 text** in the app, beside the AGPL text — added
      (`assets/LICENSE-GPL-3.0.txt`, copied into `licences/`, listed in Licences).
- [x] State that the model is downloaded, not bundled, and unmodified — present.
- [x] Keep the app's own source available under AGPL-3.0-or-later — the repository.
- [x] Do not add RVM's weights to the APK, an app bundle, or any F-Droid-style binary
      source archive. **If that ever changes, the whole distribution becomes GPL-3.0
      territory and this note must be revisited first.**
- [x] The mirror (`THIRD_PARTY_NOTICES.md` "The model mirror") serves the file verbatim and
      keeps its licence file — a mirror that modified the weights would be distributing a
      derivative.
- [ ] **Counsel review before 1.0**, with the three readings above put to them, and a
      record of the answer kept with the release notes.

## The other models, for contrast

| Model | Licence | Obligation |
|---|---|---|
| IS-Net (object) | Apache-2.0 | Notice + licence text |
| SlimSAM (brush) | Apache-2.0 | Notice + licence text |
| Real-ESRGAN (enhance) | BSD-3-Clause | Notice + licence text |
| MediaPipe Selfie (built in) | Apache-2.0 | Notice + licence text; **this one is compiled in** |
| Whisper (ggml conversions) | MIT | Notice |
| Kokoro / Pocket / Chatterbox | Apache-2.0 / CC-BY-4.0 / MIT | Notice (+ attribution for CC-BY) |

None of these impose a copyleft obligation on the app. RVM is the only one that raises the
question at all.

## FFmpeg, separately

The Android build compiles FFmpeg from source **without x264**
(`src/scripts/ffmpeg-mobile.sh`, `--disable-programs`, no GPL encoders), so what the APK
links is **LGPL-2.1-or-later**, not GPL. Concat's `THIRD_PARTY_NOTICES.md` says the same.
Two obligations follow and both are met: the LGPL text is in the third-party notices, and
the FFmpeg source is named (`https://ffmpeg.org/download.html`) with the exact version
pinned (`FFMPEG_VERSION:-8.1`) so it can be rebuilt. A build that turned on a GPL encoder
would change this and must not ship without revisiting the notices.

## What is not verified here

- Whether any app store's policy treats a run-time model download as part of the app. No
  store listing exists yet, so this has not been tested.
- The upstream RVM repository's current `LICENSE` text was not re-read in this session
  beyond the identifier recorded in `models.rs`; the text now shipping is the canonical
  GPL-3.0 from SPDX (`license-list-data`, `GPL-3.0-only.txt`).
