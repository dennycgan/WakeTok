package com.dennycgan.waketok.library

fun mediaTimeMs(
    dateTakenMs: Long?,
    dateModifiedSeconds: Long?,
    dateAddedSeconds: Long?,
): Long? {
    if (dateTakenMs != null && dateTakenMs > 0L) {
        return dateTakenMs
    }
    if (dateModifiedSeconds != null && dateModifiedSeconds > 0L) {
        return dateModifiedSeconds * 1000L
    }
    if (dateAddedSeconds != null && dateAddedSeconds > 0L) {
        return dateAddedSeconds * 1000L
    }
    return null
}
