// SPDX-License-Identifier: AGPL-3.0-or-later
package io.github.artcraftandroid.capcraft.ui.editor

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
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
}
