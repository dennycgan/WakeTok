package com.dennycgan.waketok.host

import android.os.CancellationSignal
import android.webkit.MimeTypeMap
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AssetAvailabilityDto
import com.dennycgan.waketok.generated.AssetSourceAvailabilityDto
import com.dennycgan.waketok.generated.AssetSourceDto
import com.dennycgan.waketok.generated.AssetSourceKind
import com.dennycgan.waketok.generated.AuthStatus
import com.dennycgan.waketok.generated.DisplayAssetDto
import com.dennycgan.waketok.generated.FileSizeSemantics
import com.dennycgan.waketok.generated.LibraryAssetDto
import com.dennycgan.waketok.generated.LibraryPageDto
import com.dennycgan.waketok.generated.LibraryTotalsDto
import com.dennycgan.waketok.generated.MediaKind
import com.dennycgan.waketok.generated.PhotoLibraryApi
import com.dennycgan.waketok.generated.PlayableVideoDto
import com.dennycgan.waketok.generated.PresentationFileSizeDto
import com.dennycgan.waketok.generated.PresentationMetadataDto
import com.dennycgan.waketok.generated.ResolvedSourceDto
import com.dennycgan.waketok.generated.SourceReferenceDto
import com.dennycgan.waketok.image.DisplayImages
import com.dennycgan.waketok.image.ImageFiles
import com.dennycgan.waketok.image.PixelSize
import com.dennycgan.waketok.image.PreviewSource
import com.dennycgan.waketok.image.RenderedImage
import com.dennycgan.waketok.library.LibraryAsset
import com.dennycgan.waketok.library.LibraryUnauthorizedException
import com.dennycgan.waketok.library.MediaDetails
import com.dennycgan.waketok.library.MediaLibrary
import com.dennycgan.waketok.library.presentationDisplayName
import com.dennycgan.waketok.permission.LibraryAccess
import com.dennycgan.waketok.permission.PermissionController
import java.io.File
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asExecutor
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal class PhotoLibraryHost(
    private val permission: PermissionController,
    private val library: MediaLibrary,
    private val scope: CoroutineScope,
    private val images: DisplayImages,
    private val screenBounds: () -> PixelSize,
) : PhotoLibraryApi {
    private val previews = imageRequests(images.files.previews)
    private val displays = imageRequests(images.files.displays)
    private val playable = AssetRequests<PlayableVideoDto>(scope, replaceSameAsset = false)
    private val metadata = AssetRequests<PresentationMetadataDto>(scope, replaceSameAsset = false)
    private val sizes = AssetRequests<PresentationFileSizeDto>(scope, replaceSameAsset = false)
    // AssetRequests forbids a nullable T; wrap the optional stem so cancel/replace
    // match the other presentation requests without changing their behaviour.
    private val fileNames = AssetRequests<PresentationFileNameBox>(scope, replaceSameAsset = false)

    fun cancelAssetRequests() {
        previews.cancelAll()
        displays.cancelAll()
        playable.cancelAll()
        metadata.cancelAll()
        sizes.cancelAll()
        fileNames.cancelAll()
    }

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
        callback: (Result<DisplayAssetDto>) -> Unit,
    ) {
        val bounds = screenBounds()
        displays.load(assetIdentifier, callback) { asset, _ ->
            if (asset.isVideo) throw flutterError(WireNames.UNSUPPORTED_MEDIA, "Not a photo")
            images.display(asset.uri, asset.mimeType, bounds).toDto(assetIdentifier, asset)
        }
    }

    override fun cancelDisplayAsset(assetIdentifier: String) = displays.cancel(assetIdentifier)

    override fun requestPlayableVideo(
        assetIdentifier: String,
        callback: (Result<PlayableVideoDto>) -> Unit,
    ) {
        playable.load(assetIdentifier, callback) { asset, _ ->
            if (!asset.isVideo) throw flutterError(WireNames.UNSUPPORTED_MEDIA, "Not a video")
            PlayableVideoDto(assetIdentifier, asset.durationMs?.div(1000.0))
        }
    }

    override fun cancelPlayableVideo(assetIdentifier: String) = Unit

    override fun requestPreview(
        assetIdentifier: String,
        callback: (Result<DisplayAssetDto>) -> Unit,
    ) {
        previews.load(assetIdentifier, callback) { asset, signal ->
            val source = PreviewSource(asset.uri, asset.isVideo, asset.width, asset.height, asset.orientation)
            images.preview(source, signal).toDto(assetIdentifier, asset)
        }
    }

    override fun cancelPreview(assetIdentifier: String) = previews.cancel(assetIdentifier)

    override fun releasePreview(assetIdentifier: String) {
        previews.cancel(assetIdentifier)
        images.files.previews.release(assetIdentifier)
    }

    override fun requestPresentationMetadata(
        assetIdentifier: String,
        callback: (Result<PresentationMetadataDto>) -> Unit,
    ) {
        metadata.load(assetIdentifier, callback) { asset, _ ->
            PresentationMetadataDto(
                assetIdentifier = assetIdentifier,
                mediaKind = asset.kind,
                creationDateMs = asset.timeMs,
                isAnimated = !asset.isVideo &&
                    images.isAnimated(asset.uri, asset.mimeType, currentCoroutineContext().job),
            )
        }
    }

    override fun requestPresentationFileSize(
        assetIdentifier: String,
        callback: (Result<PresentationFileSizeDto>) -> Unit,
    ) {
        sizes.load(assetIdentifier, callback) { asset, _ ->
            val semantics = when {
                asset.sizeBytes == null -> null
                asset.isVideo -> FileSizeSemantics.LOCAL_VIDEO_URL
                else -> FileSizeSemantics.CURRENT_IMAGE_REPRESENTATION
            }
            PresentationFileSizeDto(assetIdentifier, asset.sizeBytes, semantics)
        }
    }

    override fun requestPresentationFileName(
        assetIdentifier: String,
        callback: (Result<String?>) -> Unit,
    ) {
        fileNames.load(assetIdentifier, { result ->
            callback(result.map { it.value })
        }) { asset, _ ->
            PresentationFileNameBox(
                presentationDisplayName(asset.displayName) { extension ->
                    MimeTypeMap.getSingleton()
                        .hasExtension(extension.lowercase(Locale.US))
                },
            )
        }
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

    private fun imageRequests(files: ImageFiles) = AssetRequests<DisplayAssetDto>(
        scope,
        publish = { id, dto -> files.publish(id, File(dto.localFilePath)) },
        discard = { dto -> files.discard(File(dto.localFilePath)) },
    )

    private fun <T : Any> AssetRequests<T>.load(
        id: String,
        callback: (Result<T>) -> Unit,
        read: suspend (MediaDetails, CancellationSignal) -> T,
    ) {
        val signal = CancellationSignal()
        val stop = { Dispatchers.IO.asExecutor().execute { signal.cancel() } }
        start(id, callback, stop) {
            requireLibraryAccess()
            val asset = MediaId.parse(id)?.let { library.details(it, signal) }
                ?: throw flutterError(WireNames.ASSET_UNAVAILABLE, "Asset not found")
            currentCoroutineContext().ensureActive()
            read(asset, signal)
        }
    }

    private val MediaDetails.kind: MediaKind
        get() = if (isVideo) MediaKind.VIDEO else MediaKind.IMAGE

    private fun RenderedImage.toDto(id: String, asset: MediaDetails) = DisplayAssetDto(
        assetIdentifier = id,
        mediaKind = asset.kind,
        localFilePath = file.absolutePath,
        pixelWidth = size.width.toLong(),
        pixelHeight = size.height.toLong(),
    )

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

/** Non-null box so [AssetRequests] can carry a nullable presentation file name. */
private data class PresentationFileNameBox(val value: String?)
