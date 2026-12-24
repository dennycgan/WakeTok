package com.dennycgan.waketok.host

import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AssetAvailabilityDto
import com.dennycgan.waketok.generated.AssetSourceAvailabilityDto
import com.dennycgan.waketok.generated.AssetSourceDto
import com.dennycgan.waketok.generated.AssetSourceKind
import com.dennycgan.waketok.generated.AuthStatus
import com.dennycgan.waketok.generated.LibraryAssetDto
import com.dennycgan.waketok.generated.LibraryPageDto
import com.dennycgan.waketok.generated.LibraryTotalsDto
import com.dennycgan.waketok.generated.MediaKind
import com.dennycgan.waketok.generated.PhotoLibraryApi
import com.dennycgan.waketok.generated.ResolvedSourceDto
import com.dennycgan.waketok.generated.SourceReferenceDto
import com.dennycgan.waketok.library.LibraryAsset
import com.dennycgan.waketok.library.LibraryUnauthorizedException
import com.dennycgan.waketok.library.MediaLibrary
import com.dennycgan.waketok.permission.LibraryAccess
import com.dennycgan.waketok.permission.PermissionController
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class PhotoLibraryHost(
    private val permission: PermissionController,
    private val library: MediaLibrary,
    private val scope: CoroutineScope,
) : PhotoLibraryApi {
    override fun authorizationStatus(): AuthStatus = mapAuth(permission.currentAccess())

    override fun requestAuthorization(callback: (Result<AuthStatus>) -> Unit) {
        permission.requestAuthorization { access ->
            callback(Result.success(mapAuth(access)))
        }
    }

    override fun presentLimitedLibraryPicker(callback: (Result<Unit>) -> Unit) {
        permission.presentLimitedLibraryPicker {
            callback(Result.success(Unit))
        }
    }

    override fun libraryTotals(callback: (Result<LibraryTotalsDto>) -> Unit) {
        runAsync(callback) {
            requireLibraryAccess()
            val counts = library.totals()
            LibraryTotalsDto(all = counts.all, photos = counts.photos, videos = counts.videos)
        }
    }

    override fun fetchLibraryPage(
        cursor: String?,
        pageSize: Long,
        callback: (Result<LibraryPageDto>) -> Unit,
    ) {
        runAsync(callback) {
            requireLibraryAccess()
            val start = parseLibraryCursor(cursor)
            val limit = clampPageSize(pageSize)
            val assets = library.listAll()
            if (start >= assets.size) {
                return@runAsync LibraryPageDto(assets = emptyList(), nextCursor = null)
            }
            val end = minOf(start + limit, assets.size)
            val page = assets.subList(start, end).map(::toDto)
            val next = if (end < assets.size) end.toString() else null
            LibraryPageDto(assets = page, nextCursor = next)
        }
    }

    override fun listAssetSources(): List<AssetSourceDto> {
        return try {
            requireLibraryAccess()
            val counts = library.totals()
            listOf(
                builtinDto(BuiltinSource.ALL, AssetSourceKind.ENTIRE_LIBRARY, counts.all),
                builtinDto(BuiltinSource.PHOTOS, AssetSourceKind.MEDIA_TYPE_PHOTOS, counts.photos),
                builtinDto(BuiltinSource.VIDEOS, AssetSourceKind.MEDIA_TYPE_VIDEOS, counts.videos),
            )
        } catch (error: Throwable) {
            throw mapLibraryFailure(error)
        }
    }

    override fun smartAlbumsWithContent(
        albumIdentifiers: List<String>,
        callback: (Result<List<String>>) -> Unit,
    ) {
        runAsync(callback) {
            requireLibraryAccess()
            emptyList()
        }
    }

    override fun resolveSource(
        sourceReference: SourceReferenceDto,
        callback: (Result<ResolvedSourceDto>) -> Unit,
    ) {
        runAsync(callback) {
            requireLibraryAccess()
            val builtin =
                BuiltinSource.match(
                    sourceReference.sourceType,
                    sourceReference.sourceIdentifier,
                )
            if (builtin != null) {
                val assets =
                    when (builtin) {
                        BuiltinSource.ALL -> library.listAll()
                        BuiltinSource.PHOTOS -> library.listPhotos()
                        BuiltinSource.VIDEOS -> library.listVideos()
                    }
                return@runAsync ResolvedSourceDto(
                    sourceIdentifier = builtin.sourceIdentifier,
                    assetIdentifiers = assets.map { it.id.encode() },
                    assetAvailabilities = emptyList(),
                )
            }
            val sourceType = sourceReference.sourceType
            if (sourceType == WireNames.ALBUM || sourceType == WireNames.SMART_ALBUM) {
                if (permission.currentAccess() == LibraryAccess.LIMITED) {
                    throw flutterError(
                        WireNames.UNAUTHORIZED,
                        "Album resolve requires full library access",
                    )
                }
                throw flutterError(WireNames.ALBUM_UNAVAILABLE, "Album sources are not available yet")
            }
            throw flutterError(WireNames.ASSET_UNAVAILABLE, "Unsupported source reference")
        }
    }

    override fun getAssetAvailabilities(
        assetIdentifiers: List<String>,
        callback: (Result<List<AssetAvailabilityDto>>) -> Unit,
    ) {
        runAsync(callback) {
            requireLibraryAccess()
            assetIdentifiers.map { raw ->
                val id = MediaId.parse(raw)
                if (id != null && library.exists(id)) {
                    AssetAvailabilityDto.DEVICE_LOCAL
                } else {
                    AssetAvailabilityDto.UNAVAILABLE
                }
            }
        }
    }

    override fun requestDisplayAsset(
        assetIdentifier: String,
        callback: (Result<com.dennycgan.waketok.generated.DisplayAssetDto>) -> Unit,
    ) {
        failUnavailable("requestDisplayAsset", callback)
    }

    override fun cancelDisplayAsset(assetIdentifier: String) = Unit

    override fun requestPlayableVideo(
        assetIdentifier: String,
        callback: (Result<com.dennycgan.waketok.generated.PlayableVideoDto>) -> Unit,
    ) {
        failUnavailable("requestPlayableVideo", callback)
    }

    override fun cancelPlayableVideo(assetIdentifier: String) = Unit

    override fun requestPreview(
        assetIdentifier: String,
        callback: (Result<com.dennycgan.waketok.generated.DisplayAssetDto>) -> Unit,
    ) {
        failUnavailable("requestPreview", callback)
    }

    override fun cancelPreview(assetIdentifier: String) = Unit

    override fun releasePreview(assetIdentifier: String) = Unit

    override fun requestPresentationMetadata(
        assetIdentifier: String,
        callback: (Result<com.dennycgan.waketok.generated.PresentationMetadataDto>) -> Unit,
    ) {
        failUnavailable("requestPresentationMetadata", callback)
    }

    override fun requestPresentationFileSize(
        assetIdentifier: String,
        callback: (Result<com.dennycgan.waketok.generated.PresentationFileSizeDto>) -> Unit,
    ) {
        failUnavailable("requestPresentationFileSize", callback)
    }

    override fun requestPresentationFileName(
        assetIdentifier: String,
        callback: (Result<String?>) -> Unit,
    ) {
        failUnavailable("requestPresentationFileName", callback)
    }

    override fun createAlbum(name: String, callback: (Result<String>) -> Unit) {
        failUnavailable("createAlbum", callback)
    }

    override fun importVideo(tempFilePath: String, callback: (Result<String>) -> Unit) {
        failUnavailable("importVideo", callback)
    }

    override fun requestAlbumCoverThumbnail(
        albumIdentifier: String,
        targetSizePx: Long,
        callback: (Result<com.dennycgan.waketok.generated.AlbumCoverThumbnailDto>) -> Unit,
    ) {
        failUnavailable("requestAlbumCoverThumbnail", callback)
    }

    override fun requestAssetFavoriteStatus(
        assetIdentifier: String,
        callback: (Result<com.dennycgan.waketok.generated.AssetFavoriteStatusDto>) -> Unit,
    ) {
        failUnavailable("requestAssetFavoriteStatus", callback)
    }

    override fun setAssetFavorite(
        assetIdentifier: String,
        favorite: Boolean,
        callback: (Result<Unit>) -> Unit,
    ) {
        failUnavailable("setAssetFavorite", callback)
    }

    override fun requestFavoritesSmartAlbumCoverThumbnail(
        targetSizePx: Long,
        callback: (Result<com.dennycgan.waketok.generated.AlbumCoverThumbnailDto>) -> Unit,
    ) {
        failUnavailable("requestFavoritesSmartAlbumCoverThumbnail", callback)
    }

    override fun albumContainsAsset(
        albumIdentifier: String,
        assetIdentifier: String,
        callback: (Result<Boolean>) -> Unit,
    ) {
        failUnavailable("albumContainsAsset", callback)
    }

    override fun addAssetToAlbum(
        assetIdentifier: String,
        albumIdentifier: String,
        callback: (Result<Unit>) -> Unit,
    ) {
        failUnavailable("addAssetToAlbum", callback)
    }

    override fun softDeleteAsset(assetIdentifier: String, callback: (Result<Unit>) -> Unit) {
        failUnavailable("softDeleteAsset", callback)
    }

    override fun presentShareSheet(assetIdentifier: String, callback: (Result<Unit>) -> Unit) {
        failUnavailable("presentShareSheet", callback)
    }

    private fun requireLibraryAccess() {
        if (!permission.hasLibraryAccess()) {
            throw LibraryUnauthorizedException()
        }
    }

    private fun builtinDto(
        source: BuiltinSource,
        kind: AssetSourceKind,
        count: Long,
    ): AssetSourceDto {
        return AssetSourceDto(
            sourceIdentifier = source.sourceIdentifier,
            displayName = "",
            kind = kind,
            estimatedCount = count,
            availability =
                if (count == 0L) {
                    AssetSourceAvailabilityDto.EMPTY
                } else {
                    AssetSourceAvailabilityDto.AVAILABLE
                },
            canAddContent = false,
            collectionSubtype = null,
        )
    }

    private fun toDto(asset: LibraryAsset): LibraryAssetDto {
        return LibraryAssetDto(
            assetIdentifier = asset.id.encode(),
            mediaKind = if (asset.isVideo) MediaKind.VIDEO else MediaKind.IMAGE,
            availability = AssetAvailabilityDto.DEVICE_LOCAL,
            creationDateMs = asset.timeMs,
        )
    }

    private fun mapAuth(access: LibraryAccess): AuthStatus {
        return when (access) {
            LibraryAccess.NOT_DETERMINED -> AuthStatus.NOT_DETERMINED
            LibraryAccess.AUTHORIZED -> AuthStatus.AUTHORIZED
            LibraryAccess.LIMITED -> AuthStatus.LIMITED
            LibraryAccess.DENIED -> AuthStatus.DENIED
        }
    }

    private fun <T> failUnavailable(methodName: String, callback: (Result<T>) -> Unit) {
        callback(Result.failure(unavailableYet(methodName)))
    }

    private fun <T> runAsync(callback: (Result<T>) -> Unit, block: () -> T) {
        scope.launch {
            try {
                val value = withContext(Dispatchers.IO) { block() }
                callback(Result.success(value))
            } catch (cancelled: CancellationException) {
                callback(Result.failure(flutterError(WireNames.UNKNOWN, "Media library request cancelled")))
                throw cancelled
            } catch (error: Throwable) {
                callback(Result.failure(mapLibraryFailure(error)))
            }
        }
    }
}
