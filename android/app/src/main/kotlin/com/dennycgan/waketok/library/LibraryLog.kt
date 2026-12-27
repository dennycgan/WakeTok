package com.dennycgan.waketok.library

import android.util.Log

internal object LibraryLog {
    private const val TAG = "WakeTokLibrary"

    fun listFolders(volumeCount: Int, folderCount: Int, itemCount: Long, elapsedMs: Long) {
        Log.i(TAG, "listFolders volumes=$volumeCount folders=$folderCount items=$itemCount ms=$elapsedMs")
    }

    fun resolveFolders(folderCount: Int, hasVideoMatch: Boolean, itemCount: Int, elapsedMs: Long) {
        Log.i(
            TAG,
            "resolveFolders folders=$folderCount hasVideoMatch=$hasVideoMatch " +
                "items=$itemCount ms=$elapsedMs",
        )
    }

    fun libraryState(changed: Boolean, elapsedMs: Long) {
        Log.i(TAG, "libraryState changed=$changed ms=$elapsedMs")
    }

    fun removableVolumeLost(totalLostCount: Long) {
        Log.i(TAG, "removableVolumeLost count=$totalLostCount")
    }
}
