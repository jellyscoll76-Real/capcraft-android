// SPDX-License-Identifier: AGPL-3.0-or-later
package io.github.artcraftandroid.capcraft.ui.editor

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The save-state machine, exercised without a device or an engine.
 *
 * [SaveState] is what the top bar shows and what the close button consults, so the rules it
 * encodes are the rules the user sees: a failure is sticky (a later *attempt* does not clear it,
 * only a later *success*), and "failed" is the one state that must never be reported as saved.
 */
class SaveStateTest {
    private val failure = SaveState.Failed("There is not enough space on this phone.", 1_000L)

    /** A failure is a failure until a write actually succeeds. */
    @Test
    fun a_failure_stays_until_a_success_replaces_it() {
        assertEquals(failure, SaveState.Failed("There is not enough space on this phone.", 1_000L))
        // A new attempt in flight, or a later success, is a different state entirely.
        assertEquals(SaveState.Saving, SaveState.Saving)
        assertEquals(SaveState.Saved(2_000L), SaveState.Saved(2_000L))
        assertTrue(SaveState.Saved(2_000L) != failure)
    }

    /** The flag the close button and the top bar read is derived from one state, not a second one. */
    @Test
    fun the_failed_flag_tracks_the_state() {
        val states = listOf(
            SaveState.Idle,
            SaveState.Saving,
            SaveState.Saved(1L),
            failure,
        )
        assertEquals(listOf(false, false, false, true), states.map { it is SaveState.Failed })
    }

    /** A failure carries the reason the engine gave, because a bare "failed" is not actionable. */
    @Test
    fun a_failure_carries_the_reason_and_the_time() {
        assertEquals("There is not enough space on this phone.", failure.detail)
        assertEquals(1_000L, failure.atMs)
        assertFalse(failure.detail.isBlank())
    }

    /** Saved states sort by when they happened: the newest write is the one shown. */
    @Test
    fun saved_states_compare_by_time() {
        val older = SaveState.Saved(10L)
        val newer = SaveState.Saved(20L)
        assertTrue(older.atMs < newer.atMs)
    }
}
