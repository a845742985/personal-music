package com.personalmusic.android_media

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LocalInputTest {
    @Test
    fun plainAbsolutePathIsFilePath() {
        assertEquals(
            LocalInputKind.FILE_PATH,
            LocalInputParser.kindOf("/sdcard/Music/demo track.mp3"),
        )
    }

    @Test
    fun surroundingWhitespaceIsTrimmed() {
        assertEquals(
            LocalInputKind.FILE_PATH,
            LocalInputParser.kindOf("  /sdcard/Music/demo.flac  "),
        )
    }

    @Test
    fun fileUriIsRecognised() {
        assertEquals(
            LocalInputKind.FILE_URI,
            LocalInputParser.kindOf("file:///sdcard/Music/demo.mp3"),
        )
        assertEquals(
            LocalInputKind.FILE_URI,
            LocalInputParser.kindOf("FILE:///sdcard/Music/demo.mp3"),
        )
    }

    @Test
    fun contentUriIsRecognised() {
        assertEquals(
            LocalInputKind.CONTENT_URI,
            LocalInputParser.kindOf("content://media/external/audio/media/1"),
        )
    }

    @Test
    fun remoteSchemesAreRejectedInS0() {
        assertEquals(LocalInputKind.UNSUPPORTED, LocalInputParser.kindOf("https://example.com/a.mp3"))
        assertEquals(LocalInputKind.UNSUPPORTED, LocalInputParser.kindOf("http://192.168.1.10:8080/a.mp3"))
        assertEquals(LocalInputKind.UNSUPPORTED, LocalInputParser.kindOf("rtsp://example.com/a.mp3"))
    }

    @Test
    fun blankInputIsRejected() {
        assertNull(LocalInputParser.kindOf(""))
        assertNull(LocalInputParser.kindOf("   "))
    }

    @Test
    fun colonInsidePathIsNotAScheme() {
        assertEquals(
            LocalInputKind.FILE_PATH,
            LocalInputParser.kindOf("/sdcard/Music/01:intro.mp3"),
        )
    }

    @Test
    fun relativePathIsStillTreatedAsFilePath() {
        assertEquals(
            LocalInputKind.FILE_PATH,
            LocalInputParser.kindOf("Music/demo.mp3"),
        )
    }
}
