package uk.vojt.denis.inventario

import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class MediaCacheTest {
    @get:Rule val temporary = TemporaryFolder()

    @Test fun theFilesUsedLongestAgoGoFirst() {
        for (age in 1..5) file("photo-$age", size = 10, age)
        assertEquals(setOf("photo-1", "photo-2", "photo-3"), left(limit = 30))
    }

    @Test fun aFileLargerThanTheLimitDoesNotTakeTheOthersWithIt() {
        file("video-original", size = 500, minutesAgo = 1)
        for (age in 2..4) file("photo-$age", size = 10, age)
        assertEquals(setOf("photo-2", "photo-3", "photo-4"), left(limit = 400))
    }

    @Test fun aDownloadInProgressStaysAndTakesNoRoom() {
        file("part-1.tmp", size = 500, minutesAgo = 0)
        file("photo-1", size = 10, minutesAgo = 5)
        assertEquals(setOf("part-1.tmp", "photo-1"), left(limit = 10))
    }

    @Test fun whatAnInterruptedDownloadHasLeftIsDeletedAfterAnHour() {
        file("part-1.tmp", size = 1, minutesAgo = 59)
        file("part-2.tmp", size = 1, minutesAgo = 61)
        assertEquals(setOf("part-1.tmp"), left(limit = 100))
    }

    private fun file(name: String, size: Int, minutesAgo: Int) = File(temporary.root, name).run {
        writeBytes(ByteArray(size))
        setLastModified(NOW - minutesAgo * 60_000L)
    }

    private fun left(limit: Long): Set<String> {
        trimMedia(temporary.root, limit, NOW)
        return temporary.root.list().orEmpty().toSet()
    }

    private companion object { const val NOW = 1_800_000_000_000L }
}
