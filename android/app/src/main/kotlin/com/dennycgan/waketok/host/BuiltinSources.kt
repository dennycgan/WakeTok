package com.dennycgan.waketok.host

internal enum class BuiltinSource(
    val sourceType: String,
    val sourceIdentifier: String,
) {
    ALL(WireNames.ENTIRE_LIBRARY, WireNames.BUILTIN_ALL),
    PHOTOS(WireNames.MEDIA_TYPE_PHOTOS, WireNames.BUILTIN_PHOTOS),
    VIDEOS(WireNames.MEDIA_TYPE_VIDEOS, WireNames.BUILTIN_VIDEOS),
    ;

    companion object {
        fun match(sourceType: String, sourceIdentifier: String): BuiltinSource? {
            return entries.firstOrNull {
                it.sourceType == sourceType && it.sourceIdentifier == sourceIdentifier
            }
        }
    }
}
