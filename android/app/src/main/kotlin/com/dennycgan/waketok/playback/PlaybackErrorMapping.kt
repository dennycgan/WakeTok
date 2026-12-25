package com.dennycgan.waketok.playback

import androidx.media3.common.PlaybackException
import java.io.FileNotFoundException
import java.nio.file.NoSuchFileException

internal fun classifyPlaybackFailure(
    error: Throwable,
    code: Int? = (error as? PlaybackException)?.errorCode,
): PlaybackFailure {
    val causes = generateSequence(error) { it.cause }
    if (causes.any { it is SecurityException }) return PlaybackFailure.UNAUTHORIZED
    return when (code) {
        PlaybackException.ERROR_CODE_PERMISSION_DENIED,
        PlaybackException.ERROR_CODE_IO_NO_PERMISSION -> PlaybackFailure.UNAUTHORIZED
        PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND -> PlaybackFailure.UNAVAILABLE
        PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE,
        PlaybackException.ERROR_CODE_NOT_SUPPORTED,
        in PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED..PlaybackException.ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED,
        in PlaybackException.ERROR_CODE_DECODER_INIT_FAILED..PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
        PlaybackException.ERROR_CODE_AUDIO_TRACK_INIT_FAILED -> PlaybackFailure.UNSUPPORTED
        null, PlaybackException.ERROR_CODE_IO_UNSPECIFIED -> {
            if (causes.any { it is FileNotFoundException || it is NoSuchFileException }) {
                PlaybackFailure.UNAVAILABLE
            } else PlaybackFailure.UNKNOWN
        }
        else -> PlaybackFailure.UNKNOWN
    }
}
