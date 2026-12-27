package com.dennycgan.waketok.library

import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FolderCatalogTest {
    private val sampleVideoRule =
        VideoMatchRule(
            relativePath = "Movies/",
            fileNamePattern = "^clip-\\d{8}-\\d{6}\\.mp4$",
        )

    @Test
    fun groupsCountsRanksAndCoverOrderMatchLibraryAllSort() {
        val items =
            listOf(
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 10,
                    isVideo = false,
                    timeMs = null,
                    bucketId = 100,
                    bucketName = "Archive",
                    relativePath = "Pictures/Archive/",
                ),
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 20,
                    isVideo = true,
                    timeMs = 500L,
                    bucketId = 200,
                    bucketName = "Walks",
                    relativePath = "DCIM/Walks/",
                ),
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 25,
                    isVideo = false,
                    timeMs = 500L,
                    bucketId = 200,
                    bucketName = "Walks",
                    relativePath = "DCIM/Walks/",
                ),
                scanItem(
                    volume = "9999-aaaa",
                    id = 99,
                    isVideo = false,
                    timeMs = 500L,
                    bucketId = 200,
                    bucketName = "Walks",
                    relativePath = "DCIM/Walks/",
                ),
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 30,
                    isVideo = false,
                    timeMs = 900L,
                    bucketId = 100,
                    bucketName = "Archive",
                    relativePath = "Pictures/Archive/",
                ),
            )

        val expectedAllOrder =
            sortLibraryAssets(items.map { LibraryAsset(it.id, it.isVideo, it.timeMs) })
                .map { it.id }

        val catalog =
            buildFolderCatalog(
                libraryState = "token-1",
                volumeNames = listOf("9999-aaaa", PRIMARY_VOLUME_NAME),
                items = items,
                videoMatch = null,
            )

        assertEquals("token-1", catalog.libraryState)
        assertEquals(4L, catalog.photoCount)
        assertEquals(1L, catalog.videoCount)
        assertEquals(listOf("9999-aaaa", PRIMARY_VOLUME_NAME), catalog.volumeNames)

        // Expected global order:
        // 0: external_primary:30 (t=900, Archive)
        // 1: external_primary:25 (t=500, primary > 9999-aaaa, id 25 > 20, Walks)
        // 2: external_primary:20 (t=500, video, Walks)
        // 3: 9999-aaaa:99 (t=500, removable Walks)
        // 4: external_primary:10 (t=null, Archive)
        assertEquals(
            listOf(
                MediaId(PRIMARY_VOLUME_NAME, 30),
                MediaId(PRIMARY_VOLUME_NAME, 25),
                MediaId(PRIMARY_VOLUME_NAME, 20),
                MediaId("9999-aaaa", 99),
                MediaId(PRIMARY_VOLUME_NAME, 10),
            ),
            expectedAllOrder,
        )

        assertEquals(FolderCover(MediaId(PRIMARY_VOLUME_NAME, 20), rank = 2L), catalog.newestVideo)
        assertEquals(0L, catalog.matchedVideoCount)
        assertNull(catalog.newestMatchedVideo)

        val byId = catalog.folders.associateBy { it.id }
        assertEquals(3, byId.size)

        val archive = byId.getValue(FolderId(PRIMARY_VOLUME_NAME, 100))
        assertEquals("Archive", archive.displayName)
        assertEquals("Pictures/Archive/", archive.relativePath)
        assertFalse(archive.onRemovableVolume)
        assertEquals(2L, archive.itemCount)
        assertEquals(FolderCover(MediaId(PRIMARY_VOLUME_NAME, 30), rank = 0L), archive.cover)

        val primaryWalks = byId.getValue(FolderId(PRIMARY_VOLUME_NAME, 200))
        assertEquals("Walks", primaryWalks.displayName)
        assertFalse(primaryWalks.onRemovableVolume)
        assertEquals(2L, primaryWalks.itemCount)
        assertEquals(FolderCover(MediaId(PRIMARY_VOLUME_NAME, 25), rank = 1L), primaryWalks.cover)

        val removableWalks = byId.getValue(FolderId("9999-aaaa", 200))
        assertEquals("Walks", removableWalks.displayName)
        assertTrue(removableWalks.onRemovableVolume)
        assertEquals(1L, removableWalks.itemCount)
        assertEquals(FolderCover(MediaId("9999-aaaa", 99), rank = 3L), removableWalks.cover)
    }

    @Test
    fun handlesDuplicateNamesAcrossPathsVolumeRootEmptyRelativePathAndMissingBucketId() {
        val items =
            listOf(
                // Two folders with the same display name in different paths on primary storage
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 1,
                    isVideo = false,
                    timeMs = 400L,
                    bucketId = 11,
                    bucketName = "Notes",
                    relativePath = "Pictures/Notes/",
                ),
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 2,
                    isVideo = false,
                    timeMs = 300L,
                    bucketId = 12,
                    bucketName = "Notes",
                    relativePath = "Documents/Notes/",
                ),
                // Volume root item: RELATIVE_PATH="/", empty display name -> both empty
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 3,
                    isVideo = false,
                    timeMs = 200L,
                    bucketId = 13,
                    bucketName = "",
                    relativePath = "/",
                ),
                // Volume root item with non-empty display name: RELATIVE_PATH="/" -> still both empty
                scanItem(
                    volume = "9999-aaaa",
                    id = 31,
                    isVideo = false,
                    timeMs = 180L,
                    bucketId = 15,
                    bucketName = "RootLabel",
                    relativePath = "/",
                ),
                // Empty RELATIVE_PATH with non-empty display name -> "$displayName/"
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 4,
                    isVideo = false,
                    timeMs = 150L,
                    bucketId = 14,
                    bucketName = "FallbackDir",
                    relativePath = "",
                ),
                // Missing bucketId: counted in totals, omitted from folders
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 5,
                    isVideo = true,
                    timeMs = 100L,
                    bucketId = null,
                    bucketName = null,
                    relativePath = null,
                ),
            )

        val catalog =
            buildFolderCatalog(
                libraryState = "token-2",
                volumeNames = listOf(PRIMARY_VOLUME_NAME, "9999-aaaa"),
                items = items,
                videoMatch = null,
            )

        assertEquals(5L, catalog.photoCount)
        assertEquals(1L, catalog.videoCount)
        assertEquals(5, catalog.folders.size)

        val byId = catalog.folders.associateBy { it.id }
        assertEquals("Pictures/Notes/", byId.getValue(FolderId(PRIMARY_VOLUME_NAME, 11)).relativePath)
        assertEquals("Documents/Notes/", byId.getValue(FolderId(PRIMARY_VOLUME_NAME, 12)).relativePath)

        val rootFolder = byId.getValue(FolderId(PRIMARY_VOLUME_NAME, 13))
        assertEquals("", rootFolder.displayName)
        assertEquals("", rootFolder.relativePath)

        val namedRootFolder = byId.getValue(FolderId("9999-aaaa", 15))
        assertEquals("", namedRootFolder.displayName)
        assertEquals("", namedRootFolder.relativePath)

        val fallbackFolder = byId.getValue(FolderId(PRIMARY_VOLUME_NAME, 14))
        assertEquals("FallbackDir", fallbackFolder.displayName)
        assertEquals("FallbackDir/", fallbackFolder.relativePath)

        assertEquals(FolderCover(MediaId(PRIMARY_VOLUME_NAME, 5), rank = 5L), catalog.newestVideo)
    }

    @Test
    fun videoMatchChecksPathCaseSlashesDepthAndPatternAndKeepsMatchedCover() {
        val items =
            listOf(
                // Newer non-matching video in another folder (rank 0)
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 100,
                    isVideo = true,
                    timeMs = 1000L,
                    bucketId = 1,
                    bucketName = "Clips",
                    relativePath = "DCIM/Clips/",
                    displayName = "clip-20260101-120000.mp4",
                ),
                // Matching video with different path case & leading/trailing slashes (rank 1)
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 101,
                    isVideo = true,
                    timeMs = 900L,
                    bucketId = 2,
                    bucketName = "Movies",
                    relativePath = "/movies",
                    displayName = "CLIP-20260101-115959.MP4",
                ),
                // Subfolder under Movies/ must NOT match
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 102,
                    isVideo = true,
                    timeMs = 800L,
                    bucketId = 3,
                    bucketName = "Sub",
                    relativePath = "Movies/Sub/",
                    displayName = "clip-20260101-115958.mp4",
                ),
                // Wrong digit length must NOT match
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 103,
                    isVideo = true,
                    timeMs = 700L,
                    bucketId = 2,
                    bucketName = "Movies",
                    relativePath = "Movies/",
                    displayName = "clip-2026010-115957.mp4",
                ),
                // Wrong extension must NOT match
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 104,
                    isVideo = true,
                    timeMs = 600L,
                    bucketId = 2,
                    bucketName = "Movies",
                    relativePath = "Movies/",
                    displayName = "clip-20260101-115956.mov",
                ),
                // Photo in Movies/ with matching file name must NOT match
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 105,
                    isVideo = false,
                    timeMs = 500L,
                    bucketId = 2,
                    bucketName = "Movies",
                    relativePath = "Movies/",
                    displayName = "clip-20260101-115955.mp4",
                ),
                // Older matching video (rank 6)
                scanItem(
                    volume = PRIMARY_VOLUME_NAME,
                    id = 106,
                    isVideo = true,
                    timeMs = 400L,
                    bucketId = 2,
                    bucketName = "Movies",
                    relativePath = "Movies/",
                    displayName = "clip-20260101-115954.mp4",
                ),
            )

        val catalog =
            buildFolderCatalog(
                libraryState = "token-3",
                volumeNames = listOf(PRIMARY_VOLUME_NAME),
                items = items,
                videoMatch = sampleVideoRule,
            )

        assertEquals(FolderCover(MediaId(PRIMARY_VOLUME_NAME, 100), rank = 0L), catalog.newestVideo)
        assertEquals(2L, catalog.matchedVideoCount)
        assertEquals(
            FolderCover(MediaId(PRIMARY_VOLUME_NAME, 101), rank = 1L),
            catalog.newestMatchedVideo,
        )
    }

    @Test
    fun partialAccessReturnsRealCountsAndEmptyFoldersAndNullVideoCovers() {
        val perVolume =
            listOf(
                LibraryCounts(photos = 3L, videos = 1L),
                LibraryCounts(photos = 2L, videos = 4L),
            )

        val catalog =
            buildLimitedFolderCatalog(
                libraryState = "token-partial",
                volumeNames = listOf("sd-1", PRIMARY_VOLUME_NAME),
                perVolumeCounts = perVolume,
            )

        assertEquals("token-partial", catalog.libraryState)
        assertEquals(5L, catalog.photoCount)
        assertEquals(5L, catalog.videoCount)
        assertEquals(listOf(PRIMARY_VOLUME_NAME, "sd-1"), catalog.volumeNames)
        assertTrue(catalog.folders.isEmpty())
        assertNull(catalog.newestVideo)
        assertEquals(0L, catalog.matchedVideoCount)
        assertNull(catalog.newestMatchedVideo)
    }

    @Test
    fun rootPathWithNonEmptyDisplayNameStillNormalizesToTwoEmptyStrings() {
        assertEquals("" to "", normalizeFolderLabels("StorageRoot", "/"))
        assertEquals("" to "", normalizeFolderLabels("", "/"))
        assertEquals("SoloDir" to "SoloDir/", normalizeFolderLabels("SoloDir", ""))
        assertEquals("SoloDir" to "SoloDir/", normalizeFolderLabels("SoloDir", null))
    }

    @Test
    fun resolveFoldersUnionsDeduplicatesSortsAndSkipsUnrelatedVolumesAndBadIds() {
        val queriedPhotoVolumes = mutableListOf<String>()
        val queriedVideoVolumes = mutableListOf<String>()
        val mounted = setOf(PRIMARY_VOLUME_NAME, "sd-1")
        val scanner = VolumeScanner(readVolumes = { mounted })

        val resolved =
            resolveFoldersFromSources(
                folderIdentifiers =
                    listOf(
                        "$PRIMARY_VOLUME_NAME:10",
                        "$PRIMARY_VOLUME_NAME:10", // duplicate
                        "malformed-id",
                        "no-number:abc",
                        "unmounted-vol:5",
                    ),
                videoMatch = sampleVideoRule,
                mountedVolumes = mounted,
                scanner = scanner,
                queryBucketPhotos = { volume, buckets ->
                    queriedPhotoVolumes += volume
                    if (volume == PRIMARY_VOLUME_NAME && 10L in buckets) {
                        listOf(LibraryAsset(MediaId(volume, 1), isVideo = false, timeMs = 300L))
                    } else {
                        emptyList()
                    }
                },
                queryBucketVideos = { _, _ -> emptyList() },
                queryAllVideos = { volume ->
                    queriedVideoVolumes += volume
                    when (volume) {
                        PRIMARY_VOLUME_NAME ->
                            listOf(
                                // Matches both bucket 10 and videoMatch -> must appear once
                                scanItem(
                                    volume = volume,
                                    id = 2,
                                    isVideo = true,
                                    timeMs = 500L,
                                    bucketId = 10,
                                    bucketName = "Movies",
                                    relativePath = "Movies/",
                                    displayName = "clip-20260102-010203.mp4",
                                ),
                                // Unmatched video in another bucket -> excluded
                                scanItem(
                                    volume = volume,
                                    id = 3,
                                    isVideo = true,
                                    timeMs = 999L,
                                    bucketId = 99,
                                    bucketName = "Other",
                                    relativePath = "DCIM/Other/",
                                    displayName = "regular.mp4",
                                ),
                            )
                        "sd-1" ->
                            listOf(
                                // Matches videoMatch on removable volume
                                scanItem(
                                    volume = volume,
                                    id = 4,
                                    isVideo = true,
                                    timeMs = 400L,
                                    bucketId = 55,
                                    bucketName = "Movies",
                                    relativePath = "Movies/",
                                    displayName = "clip-20260102-010204.mp4",
                                ),
                            )
                        else -> emptyList()
                    }
                },
            )

        assertEquals(listOf(PRIMARY_VOLUME_NAME), queriedPhotoVolumes)
        assertEquals(listOf(PRIMARY_VOLUME_NAME, "sd-1"), queriedVideoVolumes)
        assertEquals(
            listOf("$PRIMARY_VOLUME_NAME:2", "sd-1:4", "$PRIMARY_VOLUME_NAME:1"),
            resolved,
        )
    }

    @Test
    fun resolveFoldersWithOnlyVideoMatchDoesNotQueryPhotos() {
        var photoQueries = 0
        val mounted = setOf(PRIMARY_VOLUME_NAME)
        val scanner = VolumeScanner(readVolumes = { mounted })

        val resolved =
            resolveFoldersFromSources(
                folderIdentifiers = emptyList(),
                videoMatch = sampleVideoRule,
                mountedVolumes = mounted,
                scanner = scanner,
                queryBucketPhotos = { _, _ ->
                    photoQueries++
                    emptyList()
                },
                queryBucketVideos = { _, _ -> emptyList() },
                queryAllVideos = { volume ->
                    listOf(
                        scanItem(
                            volume = volume,
                            id = 7,
                            isVideo = true,
                            timeMs = 200L,
                            bucketId = 3,
                            bucketName = "Movies",
                            relativePath = "Movies/",
                            displayName = "clip-20260103-010203.mp4",
                        ),
                    )
                },
            )

        assertEquals(0, photoQueries)
        assertEquals(listOf("$PRIMARY_VOLUME_NAME:7"), resolved)
    }

    @Test
    fun resolveFoldersWithoutVideoMatchSkipsUnrelatedMountedVolumes() {
        val queriedVolumes = mutableListOf<String>()
        val mounted = setOf(PRIMARY_VOLUME_NAME, "sd-unused")
        val scanner = VolumeScanner(readVolumes = { mounted })

        val resolved =
            resolveFoldersFromSources(
                folderIdentifiers = listOf("$PRIMARY_VOLUME_NAME:42"),
                videoMatch = null,
                mountedVolumes = mounted,
                scanner = scanner,
                queryBucketPhotos = { volume, _ ->
                    queriedVolumes += volume
                    listOf(LibraryAsset(MediaId(volume, 9), isVideo = false, timeMs = 100L))
                },
                queryBucketVideos = { volume, _ ->
                    queriedVolumes += volume
                    emptyList()
                },
                queryAllVideos = { error("Should not scan all videos when videoMatch is null") },
            )

        assertEquals(listOf(PRIMARY_VOLUME_NAME, PRIMARY_VOLUME_NAME), queriedVolumes)
        assertEquals(listOf("$PRIMARY_VOLUME_NAME:9"), resolved)
    }

    @Test
    fun resolveFoldersReturnsEmptyForOnlyMalformedOrUnmountedIds() {
        val scanner = VolumeScanner(readVolumes = { setOf(PRIMARY_VOLUME_NAME) })
        val resolved =
            resolveFoldersFromSources(
                folderIdentifiers = listOf("", "bad", ":12", "sd-gone:1"),
                videoMatch = null,
                mountedVolumes = setOf(PRIMARY_VOLUME_NAME),
                scanner = scanner,
                queryBucketPhotos = { _, _ -> error("Should not query") },
                queryBucketVideos = { _, _ -> error("Should not query") },
                queryAllVideos = { error("Should not query") },
            )

        assertTrue(resolved.isEmpty())
    }

    private fun scanItem(
        volume: String,
        id: Long,
        isVideo: Boolean,
        timeMs: Long?,
        bucketId: Long?,
        bucketName: String?,
        relativePath: String?,
        displayName: String? = "item-$id.jpg",
    ) = FolderScanItem(
        id = MediaId(volume, id),
        isVideo = isVideo,
        timeMs = timeMs,
        bucketId = bucketId,
        bucketDisplayName = bucketName,
        relativePath = relativePath,
        displayName = displayName,
    )
}
