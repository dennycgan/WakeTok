package com.dennycgan.waketok.host

/**
 * Wire strings that Dart matches by name. Kotlin enum `.name` values are
 * SCREAMING_SNAKE and must not be sent.
 */
internal object WireNames {
    const val UNAUTHORIZED = "unauthorized"
    const val ASSET_UNAVAILABLE = "assetUnavailable"
    const val UNSUPPORTED_MEDIA = "unsupportedMedia"
    const val INSUFFICIENT_STORAGE = "insufficientStorage"
    const val OPERATION_CANCELLED = "operationCancelled"
    const val ALBUM_UNAVAILABLE = "albumUnavailable"
    const val ALBUM_NOT_WRITABLE = "albumNotWritable"
    const val UNKNOWN = "unknown"

    const val ENTIRE_LIBRARY = "entireLibrary"
    const val MEDIA_TYPE_PHOTOS = "mediaTypePhotos"
    const val MEDIA_TYPE_VIDEOS = "mediaTypeVideos"
    const val ALBUM = "album"
    const val SMART_ALBUM = "smartAlbum"

    const val BUILTIN_ALL = "all"
    const val BUILTIN_PHOTOS = "photos"
    const val BUILTIN_VIDEOS = "videos"
}
