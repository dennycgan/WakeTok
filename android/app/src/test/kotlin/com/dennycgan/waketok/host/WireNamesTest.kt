package com.dennycgan.waketok.host

import com.dennycgan.waketok.generated.AssetSourceKind
import com.dennycgan.waketok.generated.ErrorCode
import com.dennycgan.waketok.generated.FlutterError
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Test

class WireNamesTest {
    @Test
    fun errorCodesMatchDartNamesNotKotlinEnumNames() {
        assertEquals("unauthorized", WireNames.UNAUTHORIZED)
        assertEquals("assetUnavailable", WireNames.ASSET_UNAVAILABLE)
        assertEquals("albumUnavailable", WireNames.ALBUM_UNAVAILABLE)
        assertEquals("unknown", WireNames.UNKNOWN)
        assertNotEquals(ErrorCode.UNAUTHORIZED.name, WireNames.UNAUTHORIZED)
        assertNotEquals(ErrorCode.ASSET_UNAVAILABLE.name, WireNames.ASSET_UNAVAILABLE)
        assertNotEquals(ErrorCode.ALBUM_UNAVAILABLE.name, WireNames.ALBUM_UNAVAILABLE)
        assertNotEquals(ErrorCode.UNKNOWN.name, WireNames.UNKNOWN)
    }

    @Test
    fun builtinSourcesUseDartTypeNamesAndFrozenIds() {
        assertEquals("entireLibrary", BuiltinSource.ALL.sourceType)
        assertEquals("all", BuiltinSource.ALL.sourceIdentifier)
        assertEquals("mediaTypePhotos", BuiltinSource.PHOTOS.sourceType)
        assertEquals("photos", BuiltinSource.PHOTOS.sourceIdentifier)
        assertEquals("mediaTypeVideos", BuiltinSource.VIDEOS.sourceType)
        assertEquals("videos", BuiltinSource.VIDEOS.sourceIdentifier)
        assertNotEquals(AssetSourceKind.ENTIRE_LIBRARY.name, BuiltinSource.ALL.sourceType)
        assertEquals(
            BuiltinSource.ALL,
            BuiltinSource.match("entireLibrary", "all"),
        )
        assertNull(BuiltinSource.match("entireLibrary", "photos"))
        assertNull(BuiltinSource.match("ENTIRE_LIBRARY", "all"))
    }

    @Test
    fun libraryPageCursorAndSizeMatchTheIosHostRules() {
        assertEquals(0, parseLibraryCursor(null))
        assertEquals(0, parseLibraryCursor(""))
        assertEquals(12, parseLibraryCursor("12"))
        assertEquals(1, clampPageSize(0))
        assertEquals(1, clampPageSize(-4))
        assertEquals(500, clampPageSize(900))
        assertEquals(25, clampPageSize(25))
        try {
            parseLibraryCursor("nope")
            fail("bad cursor must fail")
        } catch (error: FlutterError) {
            assertEquals(WireNames.UNKNOWN, error.code)
        }
        try {
            parseLibraryCursor("-1")
            fail("negative cursor must fail")
        } catch (error: FlutterError) {
            assertEquals(WireNames.UNKNOWN, error.code)
        }
    }
}
