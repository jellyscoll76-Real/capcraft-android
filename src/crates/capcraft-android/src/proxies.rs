// SPDX-License-Identifier: AGPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 CapCraft contributors

//! Each video's proxy, read while the picture is moving: a quarter-size copy
//! written in the background into the project's cache, adopted into the reader
//! pool when it lands.
//!
//! `concat_host::proxy` had been written, tested and never called. Nothing asked
//! for a proxy, so none was ever made, so the reader pool had none to adopt and
//! playback decoded the original at full size for every frame - which is the
//! single largest avoidable cost in the preview pipeline for footage larger than
//! HD. This module is the caller.
//!
//! The pattern is `scrubs`'s, deliberately: the same `seen` set so a project of
//! fifty clips asks once per file rather than once per open, and the same
//! `videos()` walk so the two cannot disagree about which files count as footage.

use std::collections::HashSet;
use std::path::Path;

use concat_host::session::Session;

use crate::scrubs;

/// Queues a proxy for every video not in `seen`, then adds it there. A proxy
/// already written is adopted at once, and one being written is not queued
/// twice - `proxy::ensure` owns both of those guarantees.
pub(crate) fn see_to(session: &Session, seen: &mut HashSet<String>) {
    let project = std::path::Path::new(session.path());
    for (id, video) in scrubs::videos(session) {
        if seen.insert(id) {
            concat_host::proxy::ensure(
                project,
                &video.path,
                video.width,
                video.height,
                video.range,
                video.hdr,
            );
        }
    }
}

/// Removes the proxies of media no longer in the project, or of a file that has
/// changed on disk since its copy was written. Nothing else clears them: the
/// cache folder as a whole goes only when the user asks for it, so a proxy of a
/// clip deleted months ago would otherwise sit there for the life of the project.
pub(crate) fn sweep(session: &Session) {
    let project = Path::new(session.path());
    let keep: HashSet<_> = scrubs::videos(session)
        .iter()
        .filter_map(|(_, video)| {
            concat_host::proxy::path_for(project, &video.path, video.range, video.hdr)
        })
        .collect();
    let swept = concat_host::proxy::sweep(project, &keep);
    if swept > 0 {
        log::info!("{swept} stale proxies swept from {}", project.display());
    }
}
