package com.dennycgan.waketok.library

object LibraryQuery {
    fun selection(sdkInt: Int): String {
        return if (sdkInt >= 30) {
            "is_pending=0 AND is_trashed=0"
        } else {
            "is_pending=0"
        }
    }
}
