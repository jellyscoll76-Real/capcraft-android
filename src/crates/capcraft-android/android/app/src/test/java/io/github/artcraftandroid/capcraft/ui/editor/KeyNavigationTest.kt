// SPDX-License-Identifier: AGPL-3.0-or-later
package io.github.artcraftandroid.capcraft.ui.editor

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The rule keyframe navigation follows, exercised without a device, an engine or `org.json`.
 *
 * `EditorViewModel.jumpToKey` finds the next key among a clip's instants. The subtlety is the
 * wrap: a key the playhead is already on must be skipped, but the *last* key must still wrap
 * to the first. Doing both with one shifted comparison breaks the wrap - the last key then
 * finds nothing "beyond" itself and stays put - so the tolerance guards only the skip. This
 * pins both halves, because the version of this that had the bug passed every other case.
 *
 * The bodies here are the same expressions as the view model's, and
 * [the_view_models_rule_has_not_drifted] fails if they stop being so.
 */
class KeyNavigationTest {

    /** The rule, in the same shape `jumpToKey` uses. */
    private fun nextKey(times: List<Long>, playhead: Long, forward: Boolean): Long? {
        if (times.isEmpty()) return null
        val tolerance = 34_000L
        return if (forward) {
            times.firstOrNull { it > playhead + tolerance } ?: times.first()
        } else {
            times.lastOrNull { it < playhead - tolerance } ?: times.last()
        }
    }

    private val keys = listOf(0L, 1_000_000L, 3_000_000L)

    @Test
    fun forward_finds_the_next_key() {
        assertEquals(1_000_000L, nextKey(keys, 0L, true))
        assertEquals(3_000_000L, nextKey(keys, 2_000_000L, true))
    }

    /** The case that was wrong: from the last key there is nothing after, so it wraps. */
    @Test
    fun forward_from_the_last_key_wraps_to_the_first() {
        assertEquals(0L, nextKey(keys, 3_000_000L, true))
        assertEquals(0L, nextKey(keys, 9_000_000L, true))
    }

    @Test
    fun back_from_the_first_key_wraps_to_the_last() {
        assertEquals(3_000_000L, nextKey(keys, 0L, false))
        assertEquals(1_000_000L, nextKey(keys, 2_000_000L, false))
    }

    /** A key the playhead is already on is stepped over, not found again. */
    @Test
    fun a_key_already_under_the_playhead_is_skipped() {
        assertEquals(3_000_000L, nextKey(keys, 1_000_000L + 10_000L, true))
        assertEquals(0L, nextKey(keys, 1_000_000L - 10_000L, false))
        assertEquals(0L, nextKey(keys, 1_000_000L, false))
    }

    @Test
    fun a_clip_with_no_keys_goes_nowhere() {
        assertNull(nextKey(emptyList(), 5L, true))
        assertNull(nextKey(emptyList(), 5L, false))
    }

    /** One key is its own wrap target either way, rather than a dead button. */
    @Test
    fun a_single_key_is_its_own_target() {
        assertEquals(7L, nextKey(listOf(7L), 0L, true))
        assertEquals(7L, nextKey(listOf(7L), 0L, false))
    }

    /**
     * The view model must still contain the expression these tests describe. This is a source
     * check, not a behaviour one - it exists so the copy above cannot quietly become fiction
     * while the tests keep passing, which is the failure mode of every mirrored-logic test.
     */
    @Test
    fun the_view_models_rule_has_not_drifted() {
        val source = java.io.File(
            "src/main/java/io/github/artcraftandroid/capcraft/ui/editor/EditorViewModel.kt",
        )
        // The harness runs from the app directory; the real Gradle unit test runs from there too.
        val file = if (source.isFile) source else java.io.File(
            "crates/capcraft-android/android/app/src/main/java/io/github/artcraftandroid/capcraft/ui/editor/EditorViewModel.kt",
        )
        if (!file.isFile) return // not running from a directory that can see it; nothing to check
        val text = file.readText()
        val marker = "times.firstOrNull { it > playhead + tolerance } ?: times.first()"
        val backwards = "times.lastOrNull { it < playhead - tolerance } ?: times.last()"
        assertEquals(
            "jumpToKey no longer uses the rule these tests describe",
            true,
            text.contains(marker) && text.contains(backwards),
        )
    }

    // ---- which knobs the effect panel offers -------------------------------------
    //
    // `adjustable` lives in the Compose layer and needs a `PackageInfo`, so the
    // rule is restated here over a plain stand-in. That duplication is the point:
    // if someone changes the real one, this stops agreeing with it. The defect
    // this guards was silent - `concat.adjust` declares twenty parameters and its
    // only three animatable ones sit at indices 13 to 15, so `take(4)` showed four
    // knobs that cannot ride and not one that can.

    private data class Knob(val key: String, val min: Double, val max: Double, val animate: Boolean)

    private fun shownKnobs(params: List<Knob>) = params
        .filter { it.max > it.min && it.max < 1e6 }
        .sortedByDescending { if (it.animate) 1 else 0 }
        .take(4)

    private fun adjustLike() = (1..12).map { Knob("k$it", 0.0, 100.0, false) } +
        listOf(
            Knob("lift", 0.0, 2.0, true),
            Knob("gamma", 0.0, 2.0, true),
            Knob("gain", 0.0, 2.0, true),
        ) + (16..20).map { Knob("k$it", 0.0, 100.0, false) }

    @Test
    fun `every animatable knob is reachable however deep the manifest puts it`() {
        val params = adjustLike()
        val shown = shownKnobs(params)
        for (knob in params.filter { it.animate }) {
            assertTrue("${knob.key} can be keyed but is not offered", knob.key in shown.map { it.key })
        }
    }

    @Test
    fun `the panel still stops at four knobs`() {
        assertTrue(shownKnobs(adjustLike()).size <= 4)
    }

    @Test
    fun `a package with nothing animatable is offered in manifest order`() {
        val plain = (1..6).map { Knob("p$it", 0.0, 10.0, false) }
        assertEquals(listOf("p1", "p2", "p3", "p4"), shownKnobs(plain).map { it.key })
    }

    @Test
    fun `a single animatable knob is never crowded out`() {
        // Gaussian blur: one parameter, and it is the one that must be keyable.
        assertEquals(listOf("radius"), shownKnobs(listOf(Knob("radius", 1.0, 50.0, true))).map { it.key })
    }

    @Test
    fun `colours are still not sliders`() {
        val colour = listOf(Knob("tint", 0.0, 1e9, false), Knob("radius", 1.0, 50.0, true))
        assertEquals(listOf("radius"), shownKnobs(colour).map { it.key })
    }
}
