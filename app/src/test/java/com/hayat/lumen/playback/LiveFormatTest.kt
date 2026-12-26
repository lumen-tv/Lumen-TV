package com.hayat.lumen.playback

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LiveFormatTest {
    @Test
    fun swapsXtreamLiveFormats() {
        assertEquals("http://h:80/live/u/p/123.ts", PlayerHolder.otherLiveFormat("http://h:80/live/u/p/123.m3u8"))
        assertEquals("http://h/live/u/p/9.m3u8?x=1", PlayerHolder.otherLiveFormat("http://h/live/u/p/9.ts?x=1"))
    }

    @Test
    fun leavesOtherAddressesAlone() {
        assertNull(PlayerHolder.otherLiveFormat("http://h/movie/u/p/123.mkv"))
        assertNull(PlayerHolder.otherLiveFormat("http://h/stream/index.m3u8"))
    }
}
