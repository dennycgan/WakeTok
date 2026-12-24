package com.dennycgan.waketok.host

import com.dennycgan.waketok.generated.FlutterError
import com.dennycgan.waketok.library.LibraryQueryException
import com.dennycgan.waketok.library.LibraryUnauthorizedException

internal fun flutterError(code: String, message: String): FlutterError {
    return FlutterError(code, message, null)
}

internal fun unavailableYet(methodName: String): FlutterError {
    return flutterError(WireNames.UNKNOWN, "$methodName is not available on Android yet")
}

internal fun mapLibraryFailure(error: Throwable): FlutterError {
    return when (error) {
        is FlutterError -> error
        is LibraryUnauthorizedException ->
            flutterError(WireNames.UNAUTHORIZED, "Photo library access is not granted")
        is LibraryQueryException ->
            flutterError(WireNames.UNKNOWN, error.message ?: "Media library query failed")
        else -> flutterError(WireNames.UNKNOWN, "Media library request failed")
    }
}

internal fun parseLibraryCursor(cursor: String?): Int {
    if (cursor.isNullOrEmpty()) {
        return 0
    }
    val index = cursor.toIntOrNull()
    if (index == null || index < 0) {
        throw flutterError(WireNames.UNKNOWN, "Invalid library page cursor")
    }
    return index
}

internal fun clampPageSize(pageSize: Long): Int {
    val raw = pageSize.toInt()
    if (raw < 1) {
        return 1
    }
    if (raw > MAX_PAGE_SIZE) {
        return MAX_PAGE_SIZE
    }
    return raw
}

internal const val MAX_PAGE_SIZE = 500
