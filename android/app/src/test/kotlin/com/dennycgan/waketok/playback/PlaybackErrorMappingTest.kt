package com.dennycgan.waketok.playback

import androidx.media3.common.PlaybackException
import java.io.FileNotFoundException
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PlaybackErrorMappingTest {
    @Test fun missingFileIsUnavailable() {
        assertEquals(PlaybackFailure.UNAVAILABLE,
            classifyPlaybackFailure(IOException(), PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND))
        assertEquals(PlaybackFailure.UNAVAILABLE, classifyPlaybackFailure(IOException(FileNotFoundException())))
    }

    @Test fun permissionDenialTakesPrecedenceOverTheOuterError() {
        for (code in listOf(PlaybackException.ERROR_CODE_PERMISSION_DENIED, PlaybackException.ERROR_CODE_IO_NO_PERMISSION)) {
            assertEquals(PlaybackFailure.UNAUTHORIZED, classifyPlaybackFailure(IOException(), code))
        }
        val nested = IOException(IllegalStateException(SecurityException()))
        assertEquals(PlaybackFailure.UNAUTHORIZED,
            classifyPlaybackFailure(nested, PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND))
    }

    @Test fun unsupportedOrDamagedVideoIncludesTruncatedInput() {
        for (code in listOf(
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED,
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED,
            PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
            PlaybackException.ERROR_CODE_DECODER_INIT_FAILED,
            PlaybackException.ERROR_CODE_DECODING_FAILED,
            PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE,
        )) {
            assertEquals(PlaybackFailure.UNSUPPORTED, classifyPlaybackFailure(IOException(), code))
        }
    }

    @Test fun otherIoTimeoutAndInternalFailuresRemainRetryable() {
        for (code in listOf(null, PlaybackException.ERROR_CODE_IO_UNSPECIFIED, PlaybackException.ERROR_CODE_TIMEOUT,
            PlaybackException.ERROR_CODE_FAILED_RUNTIME_CHECK, PlaybackException.ERROR_CODE_UNSPECIFIED)) {
            assertEquals(PlaybackFailure.UNKNOWN, classifyPlaybackFailure(IOException(), code))
        }
    }

    @Test fun onlyKnownVideoTypesMayBeLogged() {
        assertEquals("video/hevc", knownVideoCodec("video/hevc"))
        assertNull(knownVideoCodec("video/arbitrary-metadata"))
        assertNull(knownVideoCodec("audio/aac"))
        assertNull(knownVideoCodec(null))
    }
}
