package io.github.artcraftandroid.capcraft.engine

import android.media.MediaCodecInfo
import android.media.MediaCodecList

/**
 * What this device can actually encode, read from its own codec list rather
 * than assumed.
 *
 * The export sheet used to offer a fixed ladder up to 4K and 60 fps whether the
 * phone could encode it or not, so a device without a 4K encoder took the
 * choice and fell back to software - slower than real time, sometimes for
 * hours, with nothing said. This asks `MediaCodecList` instead, and the sheet
 * greys out what would not work.
 *
 * A capability is claimed only when an **encoder** for the mime advertises the
 * size and rate: a decoder is not evidence, and a software encoder that merely
 * exists is reported as software so the sheet can warn rather than hide it -
 * "4K is supported" is true of a phone that takes a week to write it, and that
 * is not what someone picking 4K wants to hear.
 */
object Encoders {
    /** One profile of one encoder: what it takes and whether it has silicon behind it. */
    data class Reach(
        /** Whether a 2160-short-side frame at `reach(fps)` is accepted. */
        val uhd: Boolean,
        /** Whether a 1440-short-side frame at `reach(fps)` is accepted. */
        val twoK: Boolean,
        /** Whether a 1080-short-side frame at `reach(fps)` is accepted. */
        val fullHd: Boolean,
        /** Whether 60 fps is accepted at 1080. */
        val highFrameRate: Boolean,
        /**
         * The answer came from a hardware encoder: true where there is one,
         * false where only a software encoder advertises the format, null when
         * no encoder could be read at all. The caller must treat null as
         * "unknown", never as "fine".
         */
        val hardware: Boolean?,
        /** The largest short side a hardware encoder accepts at 30 fps, or 0. */
        val maxShortSide: Int,
    )

    /**
     * Reads the device's encoders. Cheap enough for the main thread once per
     * process: `MediaCodecList` is a cached registry and this only walks it.
     *
     * [fps] is the rate a size must be able to carry, so the answer is about
     * the export being offered rather than a theoretical maximum.
     */
    fun reach(mime: String = MediaCodecInfo.MimeType.H264, fps: Int = 30): Reach {
        val sizes = listOf(2160, 1440, 1080)
        var best: Reach? = null
        var sawHardware = false
        var sawSoftware = false
        var largestHardwareSeen = 0
        val list = try {
            MediaCodecList(MediaCodecList.REGULAR_CODECS)
        } catch (error: Exception) {
            // A device that refuses to list its codecs tells us nothing; say so
            // rather than guess a ladder the encoder may not honour.
            return unknown()
        }
        for (info in list.codecInfos) {
            if (!info.isEncoder) continue
            if (info.supportedTypes.none { it.equals(mime, ignoreCase = true) }) continue
            val caps = try {
                info.getCapabilitiesForType(mime)
            } catch (error: Exception) {
                continue
            } catch (error: IllegalArgumentException) {
                continue
            }
            // minSdk is 29, so `isHardwareAccelerated` is always there; no
            // name-matching fallback is needed and none is written, because a
            // guessed one would be a wrong answer dressed as a right one.
            val hardware = info.isHardwareAccelerated
            if (hardware) sawHardware = true else sawSoftware = true

            val video = caps.videoCapabilities ?: continue
            fun takes(short: Int): Boolean {
                // The frame is portrait or landscape depending on the project, so
                // ask both ways: a codec may cap the long side, and a 1080x1920
                // export is the same workload as 1920x1080.
                val long = short * 16 / 9
                return (video.isSizeSupported(long, short) && video.getSupportedFrameRatesFor(long, short)
                    .let { it.upper.toInt() >= fps }) ||
                    (video.isSizeSupported(short, long) && video.getSupportedFrameRatesFor(short, long)
                        .let { it.upper.toInt() >= fps })
            }
            val reaches = sizes.map(::takes)
            val candidate = Reach(
                uhd = reaches[0],
                twoK = reaches[1],
                fullHd = reaches[2],
                // 60 at 1080 is the useful question; a codec that caps at 30
                // says so here rather than by failing at export time.
                highFrameRate = takesAt(fps = 60, video = video, short = 1080),
                hardware = hardware,
                maxShortSide = if (hardware) sizes.filter(::takes).maxOrNull() ?: 0 else 0,
            )
            if (hardware) largestHardwareSeen = maxOf(largestHardwareSeen, candidate.maxShortSide)
            // Prefer a hardware encoder's answer: a software one that advertises
            // 4K would otherwise promise what the phone cannot do in reasonable
            // time, which is the failure this exists to prevent.
            best = when {
                best == null -> candidate
                hardware && best.hardware != true -> candidate
                else -> best
            }
        }
        val found = best ?: return unknown()
        // `best` is a hardware encoder's profile when the device has one, so its
        // own flag is the honest answer; the loop only widens the reach below
        // when a hardware encoder accepts a size the chosen one did not.
        return found.copy(
            hardware = if (sawHardware) true else if (sawSoftware) false else null,
            maxShortSide = largestHardwareSeen,
        )
    }

    /** Whether a [short]-sized frame at [fps] is accepted by [video]. */
    // `VideoCapabilities` is nested in `MediaCodecInfo`: `android.media`
    // declares no top-level class of that name, and the unqualified spelling
    // is what failed the Gradle build (run 48024873913).
    private fun takesAt(fps: Int, video: MediaCodecInfo.VideoCapabilities, short: Int): Boolean {
        val long = short * 16 / 9
        return (video.isSizeSupported(long, short) && video.getSupportedFrameRatesFor(long, short).upper >= fps) ||
            (video.isSizeSupported(short, long) && video.getSupportedFrameRatesFor(short, long).upper >= fps)
    }

    /**
     * Nothing could be read. Every size is reported as unreachable and
     * [Reach.hardware] is null, so the caller says "unknown" rather than
     * pretending the device is fine or that it is not.
     */
    fun unknown() = Reach(
        uhd = false,
        twoK = false,
        fullHd = false,
        highFrameRate = false,
        hardware = null,
        maxShortSide = 0,
    )
}
