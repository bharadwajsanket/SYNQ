package dev.synq.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SettingsSearchTest {
    @Test
    fun `fuzzyMatchScore ranks exact and prefix matches above subsequence`() {
        val exact = fuzzyMatchScore("SYNQ Link", "SYNQ Link")
        val prefix = fuzzyMatchScore("SYNQ", "SYNQ Link")
        val subsequence = fuzzyMatchScore("slnk", "SYNQ Link")
        assertTrue(exact > prefix)
        assertTrue(prefix > subsequence)
        assertTrue(subsequence > 0)
    }

    @Test
    fun `searchSettingsEntries finds remote directory and fuzzy queries`() {
        val driveResults = searchSettingsEntries("drive")
        assertTrue(driveResults.any { it.subpage == SettingsSubpage.SYNQ_LINK })

        val fuzzyRemoteDir = searchSettingsEntries("rmt dir")
        assertTrue(fuzzyRemoteDir.any { it.subpage == SettingsSubpage.SYNQ_LINK })

        val clipboardResults = searchSettingsEntries("clip")
        assertEquals(SettingsSubpage.UNIVERSAL_CLIPBOARD, clipboardResults.first().subpage)
    }

    @Test
    fun `searchSettingsEntries returns empty for blank or unmatched query`() {
        assertTrue(searchSettingsEntries("   ").isEmpty())
        assertTrue(searchSettingsEntries("zzzzqqqxxx").isEmpty())
    }
}
