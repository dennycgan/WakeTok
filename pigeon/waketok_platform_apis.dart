/// Production Pigeon baseline (App Foundation 4.3+).
///
/// PhotoLibraryApi + PlaybackApi + LivePhotoApi (Cap 9). ClipExportApi is
/// deferred. Spike contracts under pigeon/spikes/ are reference-only — never
/// copy here.
///
/// AndroidPlatformApi is Android-only. This file also generates Kotlin to
/// android/app/src/main/kotlin/com/dennycgan/waketok/generated/.
library;

import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/platform/generated/waketok_platform_apis.g.dart',
    swiftOut: 'ios/Runner/Platform/Generated/WaketokPlatformApis.g.swift',
    kotlinOut:
        'android/app/src/main/kotlin/com/dennycgan/waketok/generated/WaketokPlatformApis.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.dennycgan.waketok.generated'),
    dartPackageName: 'waketok',
  ),
)

/// Wire error codes — 1:1 with Dart [AppError] (including unknown).
/// PlatformException.code / PigeonError.code MUST equal the enum member name.
enum ErrorCode {
  unauthorized,
  assetUnavailable,
  iCloudDownloadRequired,
  iCloudDownloadFailed,
  unsupportedMedia,
  noPlayableAudioTrack,
  insufficientStorage,
  exportFailed,
  photosImportFailed,
  albumUnavailable,
  albumNotWritable,
  operationCancelled,
  unknown,
}

enum AuthStatus {
  notDetermined,
  authorized,
  limited,
  denied,
  restricted,
}

enum AssetSourceKind {
  album,
  smartAlbum,
  /// Built-in All / Entire Library Source (Cap 6).
  entireLibrary,
  /// Built-in Photos Media Type Source (image + Live Photo).
  mediaTypePhotos,
  /// Built-in Videos Media Type Source.
  mediaTypeVideos,
  other,
}

enum MediaKind {
  image,
  video,
  livePhoto,
  unknown,
}

/// Cap 8 file-size provenance (ADR-015). Not a kickoff/GLOSSARY term.
///
/// Tier 1 (`primaryResource`) is unavailable on the formal SDK; the wire value
/// is retained for stability. Cap 8 host paths use [localVideoUrl] /
/// [currentImageRepresentation] only. [unknownUnavailable] is reserved.
enum FileSizeSemantics {
  primaryResource,
  localVideoUrl,
  currentImageRepresentation,
  unknownUnavailable,
}

/// List-time / catalog availability wire enum (Cap 5.4).
///
/// `downloading` is reserved for in-flight resource requests; catalog
/// enumeration must not fabricate it. Domain twin: `AssetAvailability`.
enum AssetAvailabilityDto {
  deviceLocal,
  iCloudNotDownloaded,
  downloading,
  unavailable,
}

/// Asset Source availability at list/resolve time (Glossary §16).
///
/// Distinct from asset-level [AssetAvailabilityDto]. Name avoids clash.
enum AssetSourceAvailabilityDto {
  available,
  empty,
  unavailable,
  unauthorized,
}

enum PlaybackState {
  idle,
  loading,
  playing,
  paused,
  waitingForMedia,
  failed,
  completed,
}

class AssetSourceDto {
  AssetSourceDto({
    required this.sourceIdentifier,
    required this.displayName,
    required this.kind,
    required this.availability,
    required this.canAddContent,
    this.estimatedCount,
    this.collectionSubtype,
  });

  String sourceIdentifier;

  /// Not an l10n source for built-ins — Cap 6 uses empty string; UI uses ARB.
  String displayName;
  AssetSourceKind kind;

  /// For built-ins: always present and exactly equals the matching
  /// [LibraryTotalsDto] component. Approximate semantics reserved for
  /// future Album / Smart Album sources.
  int? estimatedCount;

  AssetSourceAvailabilityDto availability;

  /// User albums: PhotoKit canPerform(.addContent). Smart albums and
  /// built-ins: false (Cap 19.2).
  bool canAddContent;

  /// Cap 21.4b: PhotoKit `PHAssetCollectionSubtype.rawValue` for smart
  /// albums; null for built-ins and user albums.
  int? collectionSubtype;
}

class SourceReferenceDto {
  SourceReferenceDto({
    required this.sourceType,
    required this.sourceIdentifier,
  });

  String sourceType;
  String sourceIdentifier;
}

class ResolvedSourceDto {
  ResolvedSourceDto({
    required this.sourceIdentifier,
    required this.assetIdentifiers,
    required this.assetAvailabilities,
  });

  String sourceIdentifier;
  List<String> assetIdentifiers;

  /// Parallel to [assetIdentifiers]. Cap 15.15: resolve returns **empty**;
  /// become-current probes via [PhotoLibraryApi.getAssetAvailabilities].
  List<AssetAvailabilityDto> assetAvailabilities;
}

/// Still JPEG on disk for Flutter [Image.file] (display still **or** preview).
///
/// [localFilePath] is always a static JPEG, including when [mediaKind] is
/// [MediaKind.video] (poster). [mediaKind] describes the PHAsset, not the
/// file type at [localFilePath].
///
/// Which Host store owns the file depends on the API that returned this DTO:
/// [PhotoLibraryApi.requestDisplayAsset] → display store (≤1+1, Cap 7.3);
/// [PhotoLibraryApi.requestPreview] → preview store (cap 3, Cap 14.2).
/// Callers must not share one cache slot across those two methods.
///
/// Error semantics are **per method**, not per DTO. Cap 14.3 Layer 2
/// [PhotoLibraryApi.requestDisplayAsset] / [PhotoLibraryApi.requestPlayableVideo]
/// never emit [ErrorCode.iCloudDownloadRequired] (that code remains Layer 1
/// preview / local-only miss only). Layer 2 terminal download failure is
/// [ErrorCode.iCloudDownloadFailed].
class DisplayAssetDto {
  DisplayAssetDto({
    required this.assetIdentifier,
    required this.mediaKind,
    required this.localFilePath,
    this.pixelWidth,
    this.pixelHeight,
  });

  String assetIdentifier;
  MediaKind mediaKind;

  /// Absolute path to a host-managed temp JPEG. Bound depends on the API
  /// that wrote the file (display ≤1+1 vs preview cap 3).
  String localFilePath;
  int? pixelWidth;
  int? pixelHeight;
}

class PlayableVideoDto {
  PlayableVideoDto({
    required this.assetIdentifier,
    this.durationSeconds,
  });

  String assetIdentifier;
  double? durationSeconds;
}

/// One PHAsset row for catalog paging (Cap 5.4).
class LibraryAssetDto {
  LibraryAssetDto({
    required this.assetIdentifier,
    required this.mediaKind,
    required this.availability,
    this.creationDateMs,
  });

  String assetIdentifier;
  MediaKind mediaKind;
  AssetAvailabilityDto availability;

  /// Epoch milliseconds; null when PhotoKit `creationDate` is nil.
  int? creationDateMs;
}

class LibraryPageDto {
  LibraryPageDto({
    required this.assets,
    this.nextCursor,
  });

  List<LibraryAssetDto> assets;

  /// Opaque resume token; null when no further pages.
  String? nextCursor;
}

class LibraryTotalsDto {
  LibraryTotalsDto({
    required this.all,
    required this.photos,
    required this.videos,
  });

  int all;
  int photos;
  int videos;
}

/// Cap 8.3: fast Presentation Metadata fields (date + kind).
///
/// [mediaKind] is always set when the asset exists (incl. [MediaKind.unknown]).
/// [creationDateMs] stays null when PhotoKit `creationDate` is nil.
/// File size is a separate call — [requestPresentationFileSize].
class PresentationMetadataDto {
  PresentationMetadataDto({
    required this.assetIdentifier,
    required this.mediaKind,
    this.creationDateMs,
    this.isAnimated = false,
  });

  String assetIdentifier;
  MediaKind mediaKind;

  /// Epoch milliseconds; null when PhotoKit `creationDate` is nil.
  int? creationDateMs;

  /// Cap 26.3 / ADR-053: true when Host maps still as animated
  /// (`playbackStyle == .imageAnimated` and not Live). Overlay row-3 only.
  bool isAnimated;
}

/// Cap 8.3: optional file size for Overlay row 3 (ADR-015 / POC-10 Tier 3/4).
///
/// Null [fileSizeBytes] means blank UI (not zero). Never download solely for
/// size. Multi-resource / ambiguous assets return nulls.
class PresentationFileSizeDto {
  PresentationFileSizeDto({
    required this.assetIdentifier,
    this.fileSizeBytes,
    this.fileSizeSemantics,
  });

  String assetIdentifier;
  int? fileSizeBytes;
  FileSizeSemantics? fileSizeSemantics;
}

/// One plan item: Photos asset + feed index for PageView sync (ADR-006).
class PlaybackItemDto {
  PlaybackItemDto({
    required this.assetIdentifier,
    required this.feedIndex,
    required this.mediaKind,
  });

  String assetIdentifier;
  int feedIndex;
  MediaKind mediaKind;
}

/// Production playback plan (kickoff PlaybackPlanDTO subset + ADR-006).
///
/// Replaces kickoff `configureQueue(items)` — callers use [PlaybackApi.setPlaybackPlan].
class PlaybackPlanDto {
  PlaybackPlanDto({
    required this.planId,
    required this.orderedItems,
    required this.currentIndex,
  });

  String planId;
  List<PlaybackItemDto> orderedItems;
  int currentIndex;
}

class PlaybackRuntimeEventDto {
  PlaybackRuntimeEventDto({
    required this.planId,
    required this.currentItemIdentifier,
    required this.currentIndex,
    required this.playbackPositionSeconds,
    required this.playbackState,
    this.durationSeconds,
    this.errorCode,
  });

  String planId;
  String currentItemIdentifier;
  int currentIndex;
  double playbackPositionSeconds;
  PlaybackState playbackState;

  /// Active item duration when known; null when indefinite / unavailable.
  double? durationSeconds;
  ErrorCode? errorCode;
}

/// Cap 15.11: Host → Dart after [PlaybackApiHost] attaches [activePlayer]
/// to the shared Platform View for [currentAssetIdentifier].
class PlaybackSurfaceAttachedDto {
  PlaybackSurfaceAttachedDto({
    required this.assetIdentifier,
    required this.feedIndex,
    required this.clearEpoch,
  });

  String assetIdentifier;
  int feedIndex;
  int clearEpoch;
}

/// Cap 18.3 / ADR-040: Dart-owned user intent + one-shot navigation activation.
class PlaybackIntentDto {
  PlaybackIntentDto({
    required this.assetIdentifier,
    required this.wantsPlay,
    required this.startsNewNavigationActivation,
    required this.clearsPendingNavigationActivation,
  });

  String assetIdentifier;
  bool wantsPlay;
  bool startsNewNavigationActivation;

  /// Lifecycle leave-foreground sets true to clear a matching pending activation.
  bool clearsPendingNavigationActivation;
}

/// Cap 18.5 scrub preview still + Host actual presentation time
/// (ADR-040 Decision 13 Option B drift gate).
class ScrubPreviewFrameDto {
  ScrubPreviewFrameDto({
    this.jpegBytes,
    this.actualSeconds,
  });

  /// Null when preview unavailable.
  Uint8List? jpegBytes;

  /// AVAssetImageGenerator `actualTime` in seconds. Required when
  /// [jpegBytes] is non-null; Dart treats missing actual as failure.
  double? actualSeconds;
}

/// Cap 19.5: User Album list cover (Photos-style). [jpegBytes] null when the
/// album is empty or no local-only thumbnail is available (not an error).
class AlbumCoverThumbnailDto {
  AlbumCoverThumbnailDto({this.jpegBytes});

  Uint8List? jpegBytes;
}

/// Cap 19.5b: per-asset Favorites flag for panel toggle.
class AssetFavoriteStatusDto {
  AssetFavoriteStatusDto({
    required this.assetIdentifier,
    required this.isFavorite,
  });

  String assetIdentifier;
  bool isFavorite;
}

/// Photos library gateway (kickoff PhotoLibraryGateway → production Api name).
@HostApi()
abstract class PhotoLibraryApi {
  /// Pure read of PhotoKit authorization status for `.readWrite`.
  /// MUST NOT present any system prompt or UI.
  AuthStatus authorizationStatus();

  @async
  AuthStatus requestAuthorization();

  /// Presents the system limited-library picker when status is `.limited`.
  /// When status is not limited, completes successfully as a no-op.
  @async
  void presentLimitedLibraryPicker();

  /// Per-type counts for the authorized library (Cap 5.4).
  ///
  /// Uses the same shared [PHFetchOptions] construction as
  /// [fetchLibraryPage]. Photos = image + Live Photo; does not download.
  @async
  LibraryTotalsDto libraryTotals();

  /// Paged PHAsset metadata (id / kind / creationDate / availability).
  ///
  /// [cursor] null starts at the first page. [pageSize] is clamped on host.
  /// Sort: creationDate descending; nil creationDate at end. No album
  /// enumeration; no device-local filter.
  @async
  LibraryPageDto fetchLibraryPage(String? cursor, int pageSize);

  /// Cap 6 / Cap 11.2 / Cap 21.4b: built-ins + (Full) User + Smart Albums.
  /// Synchronous — smart albums use brute subtype enum (not `.any` alone).
  /// Emptiness for Build catalog is [smartAlbumsWithContent], not this call.
  List<AssetSourceDto> listAssetSources();

  /// Cap 21.4b: which smart-album localIdentifiers have ≥1 image|video.
  /// Same predicate as album resolve; Host uses fetchLimit=1 (presence only).
  /// Unknown / missing ids are omitted from the result (not an error).
  @async
  List<String> smartAlbumsWithContent(List<String> albumIdentifiers);

  /// Cap 6: resolves a built-in source to the full ordered id list (D1=A).
  /// [SourceReferenceDto.sourceType] must equal [AssetSourceKind] member name;
  /// pair must match frozen built-in ids (all / photos / videos).
  /// Mismatch → [ErrorCode.assetUnavailable].
  @async
  ResolvedSourceDto resolveSource(SourceReferenceDto sourceReference);

  /// Cap 15.12 / 15.15: on-demand list-time availability for specific ids.
  ///
  /// Parallel [AssetAvailabilityDto] values; unknown ids → unavailable.
  /// Resolve returns empty [ResolvedSourceDto.assetAvailabilities]; feed
  /// become-current probes here (do not scan the full library at resolve).
  @async
  List<AssetAvailabilityDto> getAssetAvailabilities(
    List<String> assetIdentifiers,
  );

  /// Cap 14.3 Layer 2 still (current item). `isNetworkAccessAllowed` is
  /// true. Videos remain [ErrorCode.unsupportedMedia] here.
  ///
  /// Never emits [ErrorCode.iCloudDownloadRequired]. Terminal failure after
  /// a transfer began → [ErrorCode.iCloudDownloadFailed]; failure with no
  /// transfer (and not cancel) → [ErrorCode.assetUnavailable]; abort or
  /// same-id supersede → [ErrorCode.operationCancelled] (non-terminal).
  /// Transfer progress is Host-internal (not a FlutterApi stream).
  @async
  DisplayAssetDto requestDisplayAsset(String assetIdentifier);

  /// Aborts an in-flight [requestDisplayAsset]. No-op if none. Does **not**
  /// delete a display JPEG already on disk.
  void cancelDisplayAsset(String assetIdentifier);

  /// Duration / type metadata only (Cap 16.3). Fetches the PHAsset and
  /// returns [PlayableVideoDto.durationSeconds] from `PHAsset.duration`.
  /// Does **not** call `requestAVAsset` (no download). Production feed
  /// current-item video fetch is [PlaybackApi.load]. Debug probe may
  /// still call this. Same missing / non-video codes as before
  /// ([ErrorCode.assetUnavailable] / [ErrorCode.unsupportedMedia]).
  @async
  PlayableVideoDto requestPlayableVideo(String assetIdentifier);

  /// Aborts an in-flight [requestPlayableVideo]. No-op if none.
  void cancelPlayableVideo(String assetIdentifier);

  /// Cap 14.2 Layer 1: local-only degraded still / Live key frame / video
  /// poster. [isNetworkAccessAllowed] is false. Uses `PHImageManager.requestImage`
  /// (not [requestDisplayAsset] — videos remain `unsupportedMedia` there).
  ///
  /// One Pigeon completion. Opportunistic delivery: the first non-nil
  /// `UIImage` is Layer 1 from PhotoKit; Host then `cancelImageRequest` so
  /// preview does **not** upgrade to a later high-quality decode. Later
  /// callbacks (including `PHImageCancelledKey` from that cancel) are dropped.
  ///
  /// [DisplayAssetDto.localFilePath] is always a static JPEG.
  /// [DisplayAssetDto.mediaKind] is the PHAsset kind (video → [MediaKind.video]
  /// + JPEG poster). Do not use [mediaKind] to decide whether to attach a
  /// player; that is [requestPlayableVideo] only.
  ///
  /// [ErrorCode.iCloudDownloadRequired] on **this** method is not a
  /// user-visible failure: it means Layer 1 is unavailable, so the caller
  /// should start Layer 2. Failure / blank chrome is allowed only when
  /// Layer 1 is missing **and** Layer 2 has failed (ADR-025 D2). Do not
  /// revive the Cap 8 iCloud-only copy panel from this code.
  /// Cap 14.3 [requestDisplayAsset] / [requestPlayableVideo] never emit
  /// this code; their download failure is [ErrorCode.iCloudDownloadFailed].
  ///
  /// [ErrorCode.operationCancelled] is non-terminal for the caller: the
  /// request may have been replaced by a newer [requestPreview] for the
  /// same id, or aborted by [cancelPreview] / [releasePreview]. Do not
  /// show failed chrome.
  @async
  DisplayAssetDto requestPreview(String assetIdentifier);

  /// Aborts an in-flight [requestPreview] for [assetIdentifier] (PhotoKit +
  /// encode). No-op if none. Does **not** delete a JPEG already on disk
  /// (current-page Layer 1 may still display it).
  void cancelPreview(String assetIdentifier);

  /// Aborts in-flight preview (same as [cancelPreview]) **and** deletes the
  /// preview JPEG for [assetIdentifier]. No-op if none.
  ///
  /// Invariant (Cap 14.5): callers must [releasePreview] an old neighbour
  /// before [requestPreview] on a new neighbour. Cap 3 is current ±1, not
  /// a slot for preheat-then-release overflow.
  void releasePreview(String assetIdentifier);

  /// Cap 8.3: current-page Presentation Metadata basics (date + kind).
  ///
  /// Does not compute file size. Missing asset → [ErrorCode.assetUnavailable].
  @async
  PresentationMetadataDto requestPresentationMetadata(String assetIdentifier);

  /// Cap 8.3: best-effort local file size (POC-10 Tier 3/4).
  ///
  /// Network access disallowed. Live Photo uses Tier 4 still-only
  /// ([FileSizeSemantics.currentImageRepresentation], ADR-018) — same path as
  /// ordinary images; does not sum paired video. Ambiguous / unavailable →
  /// null bytes and null semantics (not an error). Missing asset →
  /// [ErrorCode.assetUnavailable].
  @async
  PresentationFileSizeDto requestPresentationFileSize(String assetIdentifier);

  /// Cap 37 / ADR-A012: display file name of one asset.
  ///
  /// iOS returns the name without its extension; Android returns the media
  /// library display name including the extension. Requested only when the
  /// "…" half-sheet opens. Reads resource metadata only; never downloads
  /// iCloud content. Null when the name is unavailable. Missing asset →
  /// [ErrorCode.assetUnavailable].
  @async
  String? requestPresentationFileName(String assetIdentifier);

  /// 4.3 empty stub MUST fail with [ErrorCode.albumUnavailable].
  @async
  String createAlbum(String name);

  /// 4.3 empty stub MUST fail with [ErrorCode.photosImportFailed].
  @async
  String importVideo(String tempFilePath);

  /// Cap 19.5: most-recent member thumbnail for a User Album list row.
  /// Local-only (`isNetworkAccessAllowed` false). Empty album → null
  /// [AlbumCoverThumbnailDto.jpegBytes]. Missing album →
  /// [ErrorCode.albumUnavailable].
  @async
  AlbumCoverThumbnailDto requestAlbumCoverThumbnail(
    String albumIdentifier,
    int targetSizePx,
  );

  /// Cap 19.5b: read [PHAsset.isFavorite] for the panel toggle (Full Access).
  @async
  AssetFavoriteStatusDto requestAssetFavoriteStatus(String assetIdentifier);

  /// Cap 19.5b: set [PHAssetChangeRequest.isFavorite] on the current asset.
  @async
  void setAssetFavorite(String assetIdentifier, bool favorite);

  /// Cap 19.5b: Favorites smart-album mosaic (subtype favorites; not current asset).
  @async
  AlbumCoverThumbnailDto requestFavoritesSmartAlbumCoverThumbnail(
    int targetSizePx,
  );

  /// Cap 19.7: whether [assetIdentifier] is already a member of the User
  /// Album [albumIdentifier]. Single-asset fetch (not User Album enumerate).
  /// Missing album → [ErrorCode.albumUnavailable]. Missing asset is still
  /// a valid `false` (not an error) when the album exists.
  @async
  bool albumContainsAsset(String albumIdentifier, String assetIdentifier);

  /// 4.3 empty stub MUST fail with [ErrorCode.albumNotWritable].
  @async
  void addAssetToAlbum(String assetIdentifier, String albumIdentifier);

  /// Cap 24: soft-delete into system Recently Deleted.
  ///
  /// Host: `PHAssetChangeRequest.deleteAssets`. Never empties Recently
  /// Deleted. Missing asset or already in Recently Deleted →
  /// [ErrorCode.assetUnavailable]. User cancel of a system confirm →
  /// [ErrorCode.operationCancelled] (cancel ≠ failure for App toast).
  @async
  void softDeleteAsset(String assetIdentifier);

  /// Cap 25 / ADR-051: present the system share sheet for [assetIdentifier].
  ///
  /// Completes when the sheet has been **presented** (or fails before
  /// present). User cancel / successful share must **not** fail this call
  /// and must **not** use [ErrorCode.operationCancelled]. Missing asset,
  /// cannot build activity items, or no root UIViewController →
  /// [ErrorCode.assetUnavailable] (intentional wire-code overload).
  ///
  /// Host materialization (ADR-051 D12/D13): still + Live Photo use the
  /// **same** static key-frame `requestImage` path (never
  /// `requestLivePhoto`); present only a **non-degraded** UIImage. Video
  /// uses `requestAVAsset` (unchanged by D12/D13).
  @async
  void presentShareSheet(String assetIdentifier);
}

/// Cap 25: Host → Dart when [UIActivityViewController] dismisses
/// (`completionWithItemsHandler`). Does **not** change
/// [PhotoLibraryApi.presentShareSheet] Future timing (still settles on
/// present — ADR-051 D4).
///
/// [dismissedAtMs] is Host wall-clock epoch ms when the completion handler
/// ran — Dart clears only magnification pointers with `downAtMs <=` this
/// value (residual vs post-dismiss gestures).
@FlutterApi()
abstract class PhotoLibraryFlutterApi {
  void onShareSheetDismissed(int dismissedAtMs);
}

/// App-scoped playback service contract (ADR-006).
///
/// Ownership: Swift owns AVPlayer lifetime; Dart sends intent only.
/// Platform View is a detachable display surface — not the player owner.
///
/// Restore guard (D4):
/// Guard raised by native on willEnterForeground; cleared by native on
/// notifyDisplaySurfaceReady.
///
/// Detach: native lifecycle (`didEnterBackground`); not a HostApi method.
///
/// Kickoff PlaybackGateway mapping:
/// load/play/pause/seek/setRate/setMute → same names;
/// configureQueue → [setPlaybackPlan];
/// updateNowPlayingMetadata → same (stub until Background Audio);
/// observePlaybackState → [PlaybackFlutterApi.onPlaybackRuntimeEvent].
@HostApi()
abstract class PlaybackApi {
  /// Cap 16.3 / ADR-029: current-item video prepare. Completes when
  /// playable, failed, or cancelled. The single networked `requestAVAsset`.
  /// Must not return without completing (including cancel / pool clear).
  @async
  void load(PlaybackItemDto item);

  void play();

  /// Resume from the current playhead without re-enter seek-to-zero policy
  /// (Cap 18.5 scrub release — must follow a completed [seek]).
  void playFromCurrentPosition();

  void pause();

  /// Completes when the active player seek finishes (or no-op when idle).
  @async
  void seek(double positionSeconds);

  void setRate(double rate);

  void setMute(bool muted);

  /// Video-oriented plan with feed indices (ADR-006). Fulfills kickoff
  /// configureQueue. Cap 16.3: plan bookkeeping only — must **not**
  /// `prepareActive` / `replaceCurrentItem`.
  void setPlaybackPlan(PlaybackPlanDto plan);

  /// Dart-to-native only; Swift does not ack. Cap 16.3: feed index only;
  /// must **not** `prepareActive` / `replaceCurrentItem`.
  void syncPlanPosition(String assetIdentifier, int feedIndex);

  /// PV ready: native adopts existing player (no stop/recreate) and
  /// clears restore guard. Cap 16.3: attach only — must **not**
  /// `prepareActive` (that would be a second download).
  void notifyDisplaySurfaceReady(String assetIdentifier);

  /// Stub until Production Background Audio (ADR-002).
  void updateNowPlayingMetadata();

  /// Cap 9 / ADR-019: release active+warming AVPlayers and clear plan.
  /// Completes only after the pool is safe for the caller (Dart awaits before
  /// LivePhotoApi). Idempotent. Does not reset mute preference.
  /// Cap 16.3: must complete any in-flight [load] (do not only bump epoch
  /// and drop the Pigeon completion).
  void clearPlaybackPool();

  /// Cap 16.2 / ADR-029: cancel in-flight `prepareActive` for
  /// [assetIdentifier] even when it is still the current id (leave
  /// Browse / same-id). Does not wait for the next [load]. No-op if none.
  /// Cap 16.3: must also complete that id's pending [load] Future
  /// ([ErrorCode.operationCancelled]). Id-keyed — never cancels a
  /// different asset's in-flight [load].
  void cancelInFlightPrepare(String assetIdentifier);

  /// Cap 15.11: temporary mute during shared-PV handoff guard. Does **not**
  /// change persisted user mute ([setMute]); cleared by Dart after
  /// [PlaybackFlutterApi.onPlaybackSurfaceReadyForDisplay] (first frame).
  void setTransitionAudioSuppressed(bool suppressed);

  /// Cap 15.11: snapshot of Host [clearEpoch] at guard arm time (pool invalidation
  /// generation — not Dart [FeedMediaRequestGate] display generation).
  int getPlaybackPoolEpoch();

  /// Cap 18.3 / ADR-040: sync user intent + optional navigation activation mirror.
  /// Host must apply mirror synchronously before replying.
  void setPlaybackIntent(PlaybackIntentDto intent);

  /// Cap 18.5 / ADR-040 Decision 13 supplement: best-effort scrub preview still
  /// (JPEG + Host actual time). Null when no active player or generation failed.
  /// Must not seek the active [AVPlayer] — preview only.
  /// Success requires both [ScrubPreviewFrameDto.jpegBytes] and
  /// [ScrubPreviewFrameDto.actualSeconds]; Dart rejects oversized
  /// |requested − actual| drift as equivalent failure.
  @async
  ScrubPreviewFrameDto? requestScrubPreviewFrame(double positionSeconds);

  /// Cap 20.4: apply non-persistent display magnification to the bound
  /// video Platform View container. Identity is scale=1, translation=0.
  /// No-op when no surface is bound. Does not pause playback (D3).
  void setDisplayMagnification(
    double scale,
    double translationX,
    double translationY,
  );
}

/// Native → Dart playback events (ADR-006 restore / plan end + runtime observe).
@FlutterApi()
abstract class PlaybackFlutterApi {
  void onPlaybackRuntimeEvent(PlaybackRuntimeEventDto event);

  void onPlaybackRestoreRequired(int feedIndex, String assetIdentifier);

  void onPlaybackPlanEnded(int feedIndex, String assetIdentifier);

  /// Cap 15.11: [activePlayer] attached to Platform View for [assetIdentifier].
  /// Attach ≠ first displayable frame — do not use as cover unwrap alone.
  void onPlaybackSurfaceAttached(PlaybackSurfaceAttachedDto event);

  /// Cap 15.11b: [AVPlayerLayer.isReadyForDisplay] became true for the current
  /// plan id. Same DTO triple as attach-ack (assetId + feedIndex + clearEpoch).
  void onPlaybackSurfaceReadyForDisplay(PlaybackSurfaceAttachedDto event);
}

/// Cap 9 Live Photo motion (ADR-019 / POC-08). Independent of [PlaybackApi]
/// video pool. Dart awaits [PlaybackApi.clearPlaybackPool] before calling
/// [requestLivePhoto] when a Live item becomes current.
///
/// Failure split (9.3 gateway must mirror):
/// - Sync-detectable (missing asset, not photoLive, …) → throw; code =
///   [ErrorCode] member name.
/// - Async request failure (incl. iCloud after network allowed) →
///   [LivePhotoFlutterApi.onLivePhotoFailed] only; do not also throw.
@HostApi()
abstract class LivePhotoApi {
  /// Starts a PHLivePhoto request (network allowed). Sync failures throw.
  void requestLivePhoto(String assetIdentifier);

  /// Cancels an in-flight request for [assetIdentifier] (or no-ops).
  void cancel(String assetIdentifier);

  /// Full motion once; Dart calls after [LivePhotoFlutterApi.onLivePhotoReady]
  /// and surface ready (D2=A).
  void startPlayback();

  void stopPlayback();

  void setMute(bool muted);

  /// Live Platform View created; host binds PHLivePhoto when ready.
  void notifyLiveSurfaceReady(String assetIdentifier);
}

/// Native → Dart Live Photo events (Cap 9).
@FlutterApi()
abstract class LivePhotoFlutterApi {
  void onLivePhotoReady(String assetIdentifier);

  void onLivePhotoFailed(String assetIdentifier, ErrorCode errorCode);

  /// Motion for the current play has ended (ADR-063). Source is either
  /// `PHLivePhotoView` `didEndPlaybackWith`, or — for an unedited
  /// `.livePhoto`-style asset whose paired-video duration is known — the
  /// Host after duration + slack from `willBeginPlaybackWith` (the system
  /// callback is not guaranteed to arrive). At most once per play; never
  /// sent for a play already ended by [LivePhotoApi.stopPlayback] /
  /// [LivePhotoApi.cancel] or superseded by a new start / surface.
  void onLivePhotoPlaybackEnded(String assetIdentifier);
}

/// Android-only operations (ADR-A002, recorded on the `android` branch in
/// docs/android/DECISIONS.md). iOS generates this protocol but does not
/// implement or register it.
@HostApi()
abstract class AndroidPlatformApi {
  /// Opens the system settings page of this app.
  void openAppSettings();
}

/// Android video texture and its display geometry.
class AndroidVideoSurfaceDto {
  AndroidVideoSurfaceDto({
    required this.assetIdentifier,
    required this.textureId,
    required this.width,
    required this.height,
    required this.pixelWidthHeightRatio,
    required this.rotationDegrees,
  });

  String assetIdentifier;
  int textureId;

  /// Upright dimensions. The display rectangle must not swap these again.
  int width;
  int height;
  double pixelWidthHeightRatio;

  /// Remaining clockwise rotation, or zero when the surface rotates itself.
  int rotationDegrees;
}

/// Android-only playback events from Kotlin to Dart.
@FlutterApi()
abstract class AndroidPlaybackFlutterApi {
  /// A null surface clears the current texture.
  void onVideoSurfaceChanged(AndroidVideoSurfaceDto? surface);

  void onPlaybackStoppedBySystem(String assetIdentifier);
}

/// Cover candidate reported by Android folder queries.
///
/// [rank] is the zero-based position in the shared library order (ADR-A005:
/// newest first, 0 = newest). Dart picks the candidate with the lowest rank
/// without duplicating native tie-break sorting.
class AndroidCoverDto {
  AndroidCoverDto({
    required this.assetIdentifier,
    required this.rank,
  });

  String assetIdentifier;
  int rank;
}

/// One media folder on an Android external storage volume.
class AndroidFolderDto {
  AndroidFolderDto({
    required this.folderIdentifier,
    required this.volumeName,
    required this.onRemovableVolume,
    required this.displayName,
    required this.relativePath,
    required this.itemCount,
    required this.cover,
  });

  /// Stable folder identifier formatted as `volume:bucket_id` (ADR-A005).
  String folderIdentifier;
  String volumeName;
  bool onRemovableVolume;

  /// Empty string for items stored directly in a storage volume root.
  String displayName;

  /// Relative path as reported by MediaStore, with a trailing slash (empty
  /// for a storage volume root).
  String relativePath;
  int itemCount;
  AndroidCoverDto cover;
}

/// Dart-supplied predicate for selecting extra videos in one exact folder.
///
/// Kotlin applies this predicate mechanically and does not infer product
/// categories from it.
class AndroidVideoMatchDto {
  AndroidVideoMatchDto({
    required this.relativePath,
    required this.fileNamePattern,
  });

  /// Exact folder relative path, matched ignoring case and leading/trailing
  /// slashes (subfolders do not match).
  String relativePath;

  /// Regular expression matched against the entire file display name,
  /// ignoring case (use explicit `[0-9]` and `^...$` for cross-engine parity).
  String fileNamePattern;
}

/// Snapshot of Android folders, library totals and optional matched-video
/// summary returned by [AndroidFolderApi.listFolders].
class AndroidFolderCatalogDto {
  AndroidFolderCatalogDto({
    required this.libraryState,
    required this.photoCount,
    required this.videoCount,
    required this.volumeNames,
    required this.folders,
    this.newestVideo,
    required this.matchedVideoCount,
    this.newestMatchedVideo,
  });

  /// Opaque library-state token read before scanning contents; compare only
  /// for equality.
  String libraryState;
  int photoCount;
  int videoCount;

  /// Mounted external storage volumes included in this scan. Any removable
  /// volume lost mid-query is omitted.
  List<String> volumeNames;
  List<AndroidFolderDto> folders;
  AndroidCoverDto? newestVideo;
  int matchedVideoCount;
  AndroidCoverDto? newestMatchedVideo;
}

/// Android-only asynchronous folder-source host API (ADR-A002).
///
/// iOS generates this protocol but does not implement or register it.
///
/// Shared conventions for Kotlin implementations:
/// - Every method runs off the UI thread and throws [ErrorCode.unauthorized]
///   when media permission is missing.
/// - Real MediaStore query failures must throw; never convert them to empty
///   results (ADR-A005).
/// - If a removable storage volume disappears mid-query, skip that volume,
///   return remaining results (omitting the lost volume from `volumeNames`),
///   and advance subsequent [libraryState] values so the next round reloads.
/// - Future favourites support adds separate methods and reuses [requestCover]
///   rather than altering these methods.
@HostApi()
abstract class AndroidFolderApi {
  /// Lists all non-empty folders and library totals across mounted volumes.
  ///
  /// Reads [libraryState] first, then scans contents so concurrent mutations
  /// are detected on the next round. Under partial access (Android 13+),
  /// returns real counts for visible items with empty [folders],
  /// `matchedVideoCount = 0`, and null video covers.
  @async
  AndroidFolderCatalogDto listFolders(AndroidVideoMatchDto? videoMatch);

  /// Resolves the deduplicated union of [folderIdentifiers] and any videos
  /// matching [videoMatch], ordered in the shared library order.
  ///
  /// [folderIdentifiers] may be empty when [videoMatch] is non-null. Returns
  /// an empty list (not an error) when zero items match; Dart decides whether
  /// empty means an empty system category or an unavailable folder. Under
  /// partial access (Android 13+), throws [ErrorCode.unauthorized].
  @async
  List<String> resolveFolders(
    List<String> folderIdentifiers,
    AndroidVideoMatchDto? videoMatch,
  );

  /// Returns thumbnail bytes for [assetIdentifier] at [targetSizePx], or null
  /// when unavailable (not an error).
  @async
  Uint8List? requestCover(String assetIdentifier, int targetSizePx);

  /// Returns an opaque token representing the current media library state.
  ///
  /// Compare only for equality; a changed token invalidates cached Android
  /// source snapshots before starting a new browse round.
  @async
  String libraryState();
}

/// Result of an Android move when the host finished without throwing.
///
/// [keptBoth] means both the original and the copy remain; it is not an error.
enum AndroidMoveOutcome {
  moved,
  keptBoth,
}

/// Folder path of one Android media item (no file name).
///
/// [relativePath] is the MediaStore value and normally ends with `/`.
class AndroidFilePathDto {
  AndroidFilePathDto({
    required this.onRemovableVolume,
    required this.relativePath,
  });

  bool onRemovableVolume;

  /// As stored by MediaStore, including a trailing slash when the system
  /// provides one. An item at a volume root keeps the MediaStore value as-is.
  String relativePath;
}

/// Folders the system allows as move targets for one item.
///
/// Order is meaningless. Names, covers and ranking are decided in Dart from
/// [AndroidFolderApi.listFolders].
class AndroidMoveTargetsDto {
  AndroidMoveTargetsDto({
    this.currentFolderIdentifier,
    required this.folderIdentifiers,
  });

  /// `volume:bucket_id` of the item's current folder (ADR-A005), or null when
  /// unknown.
  String? currentFolderIdentifier;

  /// Folders that can accept this item.
  List<String> folderIdentifiers;
}

/// Successful move result (or [AndroidMoveOutcome.keptBoth]).
class AndroidMoveResultDto {
  AndroidMoveResultDto({
    required this.outcome,
    required this.assetIdentifier,
    this.newDisplayName,
  });

  AndroidMoveOutcome outcome;

  /// Identifier of the file in the target folder after the move.
  String assetIdentifier;

  /// Display name when the host renamed the file; null when the name is
  /// unchanged. iOS would omit the extension; Android includes it
  /// (ADR-A012), matching [PhotoLibraryApi.requestPresentationFileName].
  String? newDisplayName;
}

/// Both files left after an interrupted copy-based move.
class AndroidInterruptedMoveDto {
  AndroidInterruptedMoveDto({
    required this.original,
    required this.copy,
  });

  AndroidFilePathDto original;
  AndroidFilePathDto copy;
}

/// Android-only media mutation host API (ADR-A011 / Cap A5).
///
/// iOS generates this protocol but does not implement or register it.
///
/// Shared conventions for Kotlin implementations:
/// - Every method runs off the UI thread.
/// - Missing media permission throws [ErrorCode.unauthorized].
/// - Missing item throws [ErrorCode.assetUnavailable].
/// - User cancel or system Deny on [moveAsset] / [deleteAsset] throws
///   [ErrorCode.operationCancelled] (not a failure; the file is unchanged),
///   matching [PhotoLibraryApi.softDeleteAsset].
/// - Other [moveAsset] errors: missing target [ErrorCode.albumUnavailable],
///   target cannot hold this kind [ErrorCode.albumNotWritable], not enough
///   space [ErrorCode.insufficientStorage]. Any thrown error means the
///   original is unchanged and the destination folder has no new visible
///   file. Same-storage moves are an exception: when the post-move check
///   fails after the file has already been relocated, the host still throws,
///   and the intact file may already be in the destination folder. If a
///   storage volume disappears mid-copy, an unpublished temporary file may
///   remain until that volume returns and is cleaned up. Both files present
///   is [AndroidMoveOutcome.keptBoth], not an error.
/// - When [deleteAsset] throws any error other than
///   [ErrorCode.operationCancelled], the file may still exist or its fate may
///   be unknown. Dart must keep the item in the session queue.
/// - [filePath] works under partial access as well.
@HostApi()
abstract class AndroidMediaMutationApi {
  /// Returns the storage volume and folder path for [assetIdentifier].
  ///
  /// Does not include the file name. Items directly under a volume root keep
  /// the MediaStore [AndroidFilePathDto.relativePath] value.
  @async
  AndroidFilePathDto filePath(String assetIdentifier);

  /// Lists folder identifiers the system allows as move targets.
  ///
  /// Order is meaningless. Dart decides names, covers and ordering via
  /// [AndroidFolderApi.listFolders].
  @async
  AndroidMoveTargetsDto listMoveTargets(String assetIdentifier);

  /// Moves [assetIdentifier] into [folderIdentifier].
  ///
  /// Cancel / Deny → [ErrorCode.operationCancelled]. See class docs for other
  /// errors. [AndroidMoveOutcome.keptBoth] is success with both files kept.
  @async
  AndroidMoveResultDto moveAsset(
    String assetIdentifier,
    String folderIdentifier,
  );

  /// Cancels an in-flight copy when [AndroidMediaMutationFlutterApi.onMoveProgress]
  /// reported `canCancel == true`. No-op otherwise.
  @async
  void cancelMove();

  /// Permanently deletes [assetIdentifier].
  ///
  /// Success means both the file and its MediaStore row are gone. Dart owns
  /// the in-app confirmation and must ask before calling. Cancel / Deny →
  /// [ErrorCode.operationCancelled]. Any other error: the file may still
  /// exist or be unconfirmed — Dart must keep it in the session queue.
  @async
  void deleteAsset(String assetIdentifier);

  /// Returns both paths when the last interrupted copy left two files; clears
  /// the record after one read. Null when there is nothing to report.
  @async
  AndroidInterruptedMoveDto? takeInterruptedMove();
}

/// Android-only move progress from Kotlin to Dart.
@FlutterApi()
abstract class AndroidMediaMutationFlutterApi {
  /// Progress while a copy-based move is in flight.
  ///
  /// [canCancel] is true only while cancel is still allowed; [cancelMove] is
  /// a no-op when false.
  void onMoveProgress(
    String assetIdentifier,
    int copiedBytes,
    int totalBytes,
    bool canCancel,
  );
}
