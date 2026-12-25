import 'package:waketok/domain/live_photo/live_photo_repository.dart';

/// Live Photo repository used when motion playback is not available.
///
/// Event streams stay empty. Cancel and stop do nothing. Request and playback
/// throw [UnsupportedError]. Android does not report Live Photo items, so
/// production browse should not call this.
class UnsupportedLivePhotoRepository implements LivePhotoRepository {
  const UnsupportedLivePhotoRepository();

  @override
  Stream<LivePhotoReadyEvent> get readyEvents => const Stream.empty();

  @override
  Stream<LivePhotoFailedEvent> get failedEvents => const Stream.empty();

  @override
  Stream<LivePhotoPlaybackEndedEvent> get playbackEndedEvents =>
      const Stream.empty();

  @override
  Future<void> requestLivePhoto(String assetIdentifier) {
    throw UnsupportedError('Live Photo playback is not available');
  }

  @override
  Future<void> cancel(String assetIdentifier) async {}

  @override
  Future<void> startPlayback() {
    throw UnsupportedError('Live Photo playback is not available');
  }

  @override
  Future<void> stopPlayback() async {}

  @override
  Future<void> setMute(bool muted) async {}

  @override
  Future<void> notifyLiveSurfaceReady(String assetIdentifier) async {}
}
