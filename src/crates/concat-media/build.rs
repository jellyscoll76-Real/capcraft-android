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
            if std::env::var("FFMPEG_GPL_TESTS").as_deref() == Ok("1") {
                for lib in ["x264", "x265"] {
                    let found = std::process::Command::new("pkg-config")
                        .args(["--exists", lib])
                        .status()
                        .map(|s| s.success())
                        .unwrap_or(false);
                    if found {
                        println!("cargo:rustc-link-lib={lib}");
                    }
                }
                println!("cargo:rustc-link-lib=dylib=stdc++");
            }
        }
        _ => {}
    }
}
