import 'package:waketok/spikes/android_poc_a1/android_poc_a1_apis.g.dart';
import 'package:waketok/spikes/android_poc_a1/poc_session.dart';

class PocNativePort implements PocPlaybackPort {
  PocNativePort(this.api);

  final AndroidPocA1Api api;

  @override
  Future<int> bindAndPlay({
    required int requestId,
    required PocMediaItemDto item,
    required String storage,
  }) {
    return api.bindAndPlay(requestId, item.volume, item.mediaId, storage);
  }

  @override
  Future<void> stopPlayback() => api.stopPlayback();
}
