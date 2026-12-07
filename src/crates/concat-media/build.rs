//! What FFmpeg's static archives need from a phone.
//!
//! On the desktop FFmpeg arrives as shared libraries that carry their own
//! dependencies. A phone links the archives that
//! `scripts/ffmpeg-mobile.sh` builds, and an archive brings nothing with
//! it: the platform libraries its code calls into - zlib, the hardware
//! codec bridges, and on Android the JNI shim - have to be named here.
//! The list is the `Libs:` line of the pkg-config files that build writes.

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    // Without these two, a restored `target/` (Swatinem/rust-cache) keeps the script's output
    // from an earlier run, and links that were correct then are used now. A link that is right
    // only when nothing is cached is a bug: run 47885942301 was still missing -lx264 after the
    // flag was added, with libavcodec.a carrying libx264.o.
    println!("cargo:rerun-if-env-changed=FFMPEG_DIR");
    let os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    match os.as_str() {
        // MediaCodec through the NDK, the camera device, and the JNI it all
        // rides on. libatomic backs the lock-free counters FFmpeg uses on
        // AArch64.
        "android" => {
            for lib in ["z", "m", "atomic", "android", "mediandk", "camera2ndk"] {
                println!("cargo:rustc-link-lib={lib}");
            }
        }
        // VideoToolbox and AudioToolbox, the hardware codecs, the
        // frameworks they hand buffers through, and Security for the TLS
        // behind https.
        "ios" => {
            for lib in ["z", "m"] {
                println!("cargo:rustc-link-lib={lib}");
            }
            for framework in [
                "VideoToolbox",
                "AudioToolbox",
                "CoreMedia",
                "CoreVideo",
                "CoreFoundation",
                "Foundation",
                "Security",
            ] {
                println!("cargo:rustc-link-lib=framework={framework}");
            }
        }
        // A Linux test binary links the static archives ffmpeg-mobile.sh builds for the host
        // when no distro FFmpeg is installed. Those archives carry nothing with them, and the
        // PNG decoder goes through zlib, so the linker has to be told: run 47869534437 failed
        // on `undefined symbol: inflateInit_` / `uncompress` for exactly this reason.
        // `FFMPEG_DIR` being set is what says the archives are ours; without it the desktop
        // FFmpeg is shared and brings its own dependencies.
        "linux" if std::env::var_os("FFMPEG_DIR").is_some() => {
            for lib in ["z", "m"] {
                println!("cargo:rustc-link-lib={lib}");
            }
            // A test build adds x264/x265 (see FFMPEG_GPL_TESTS in ffmpeg-mobile.sh). Both are
            // C++, and their static archives leave the C++ runtime to the linker, so a link
            // that included them needs libstdc++. Asked for only when they are actually in the
            // build, by the same pkg-config with which the script decided to enable them.
            // Deliberately no x264/x265 here. Those belong to the test build only
            // (FFMPEG_GPL_TESTS in ffmpeg-mobile.sh), and naming them from this crate cannot
            // work anyway: a `rustc-link-lib` from a build script is ordered with the crate's
            // own libraries, which come BEFORE those of the dependency that emits
            // `-lavcodec`, and a static libavcodec.a needs its x264 symbols resolved after it.
            // Run 47889728465 failed with x264_encoder_headers still undefined for exactly
            // that reason. CI appends them as link args instead, which land at the end of the
            // linker line. This keeps a GPL library out of the engine's own build script.
        }
        _ => {}
    }
}
