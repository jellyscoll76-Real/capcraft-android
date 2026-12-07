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
    println!("cargo:rerun-if-env-changed=FFMPEG_GPL_TESTS");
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
            // The flag is the contract: ffmpeg-mobile.sh has already required x264 and x265
            // (and warned loudly if either was missing) when it was told to enable them, so
            // asking pkg-config a second time here can only disagree with the FFmpeg actually
            // built. `--enable-gpl` needs x264 for encode.rs's first choice on Linux.
            if std::env::var("FFMPEG_GPL_TESTS").as_deref() == Ok("1") {
                for lib in ["x264", "x265"] {
                    println!("cargo:rustc-link-lib={lib}");
                }
                println!("cargo:rustc-link-lib=dylib=stdc++");
            }
        }
        _ => {}
    }
}
