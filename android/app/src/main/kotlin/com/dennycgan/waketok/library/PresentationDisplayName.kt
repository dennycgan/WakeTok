package com.dennycgan.waketok.library

/**
 * Cap A5.1 / ADR-079: display stem for the "…" half-sheet and for rename after a
 * move. Strips only the final extension when [isKnownExtension] accepts it.
 * The caller decides how "known" is checked (for example MimeTypeMap), so this
 * function stays free of Android framework types.
 */
internal fun presentationDisplayName(
    displayName: String?,
    isKnownExtension: (String) -> Boolean,
): String? {
    if (displayName.isNullOrEmpty()) {
        return null
    }
    val lastDot = displayName.lastIndexOf('.')
    if (lastDot <= 0) {
        return displayName
    }
    val extension = displayName.substring(lastDot + 1)
    if (extension.isEmpty() || !isKnownExtension(extension)) {
        return displayName
    }
    val stem = displayName.substring(0, lastDot)
    return stem.takeIf { it.isNotEmpty() }
}
