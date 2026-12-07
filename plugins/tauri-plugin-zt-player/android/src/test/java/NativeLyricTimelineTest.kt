package com.zheting.player

import org.junit.Assert.assertEquals
import org.junit.Test

class NativeLyricTimelineTest {
    @Test fun seeksAndRepeatedTimestamps() {
        val lines = listOf(NativeLyricLine(1000, "first"), NativeLyricLine(2000, "second"), NativeLyricLine(2000, "third"))
        assertEquals(-1, NativeLyricTimeline.indexAt(lines, 0))
        assertEquals(0, NativeLyricTimeline.indexAt(lines, 1000))
        assertEquals(2, NativeLyricTimeline.indexAt(lines, 2000))
        assertEquals(0, NativeLyricTimeline.indexAt(lines, 1500))
        assertEquals(-1, NativeLyricTimeline.indexAt(emptyList(), 1000))
    }

    @Test fun parsesMultiTimestampAndIgnoresInvalidLines() {
        val lines = NativeLyricTimeline.parse("[00:02.50][00:01.00]hello\n[999999999999999999999:00]bad\n[00:90]bad\n[00:03] ")
        assertEquals(listOf(1000L, 2500L), lines.map { it.at })
        assertEquals(listOf("hello", "hello"), lines.map { it.text })
    }
}
