// SPDX-License-Identifier: AGPL-3.0-or-later
package io.github.artcraftandroid.capcraft.ui.editor

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * The rules a project is closed by. They exist because closing used to delete a project whose
 * clips were all gone and to save over one whose last save had failed - the second is how edits
 * disappear without anything on screen ever saying why.
 */
class CloseActionTest {
    /** The ordinary case: something on the timeline is written. */
    @Test
    fun a_project_with_clips_is_saved() {
        assertEquals(CloseAction.Save, CloseAction.of(empty = false, lastSaveFailed = false))
    }

    /** Emptied by accident: recoverable from the Trash for 30 days. */
    @Test
    fun a_project_left_empty_is_trashed_not_deleted() {
        assertEquals(CloseAction.Trash, CloseAction.of(empty = true, lastSaveFailed = false))
    }

    /**
     * The regression this class was written for: when the last save failed, an empty timeline
     * is not evidence the project is worthless. It is kept, whatever it holds.
     */
    @Test
    fun a_failed_save_is_never_followed_by_deleting_the_project() {
        assertEquals(CloseAction.Keep, CloseAction.of(empty = true, lastSaveFailed = true))
        assertEquals(CloseAction.Keep, CloseAction.of(empty = false, lastSaveFailed = true))
    }

    /** Every combination of the two inputs has an answer, and only one of them trashes. */
    @Test
    fun the_decision_covers_every_state() {
        val answers = listOf(false, true).flatMap { empty ->
            listOf(false, true).map { failed -> CloseAction.of(empty = empty, lastSaveFailed = failed) }
        }
        assertEquals(4, answers.size)
        assertEquals(1, answers.count { it == CloseAction.Trash })
        assertEquals(1, answers.count { it == CloseAction.Save })
        assertEquals(2, answers.count { it == CloseAction.Keep })
    }
}
