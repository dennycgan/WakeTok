import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/platform/android_playback_gateway.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart'
    as pigeon;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = pigeon.AndroidPlaybackFlutterApi.pigeonChannelCodec;

  Future<void> send(String method, Object? argument) async {
    final reply = await messenger.handlePlatformMessage(
      'dev.flutter.pigeon.waketok.AndroidPlaybackFlutterApi.$method',
      codec.encodeMessage([argument]),
      null,
    );
    expect(codec.decodeMessage(reply), isEmpty);
  }

  test(
    'native callbacks retain the latest texture and deliver system stops',
    () async {
      final gateway = AndroidPlaybackGateway();
      addTearDown(gateway.dispose);
      final dto = pigeon.AndroidVideoSurfaceDto(
        assetIdentifier: 'a',
        textureId: 4,
        width: 90,
        height: 160,
        pixelWidthHeightRatio: 1.5,
        rotationDegrees: 270,
      );
      await send('onVideoSurfaceChanged', dto);
      final frame = gateway.surface.value!;
      expect(
        [
          frame.assetIdentifier,
          frame.textureId,
          frame.width,
          frame.height,
          frame.pixelWidthHeightRatio,
          frame.rotationDegrees,
        ],
        ['a', 4, 90, 160, 1.5, 270],
      );
      await send('onVideoSurfaceChanged', null);
      expect(gateway.surface.value, isNull);
      final stopped = gateway.systemStops.first;
      await send('onPlaybackStoppedBySystem', 'b');
      expect(await stopped, 'b');
    },
  );

  test(
    'magnification is local and pause still calls the playback host',
    () async {
      final gateway = AndroidPlaybackGateway();
      addTearDown(gateway.dispose);
      const pause = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.waketok.PlaybackApi.pause',
        pigeon.PlaybackApi.pigeonChannelCodec,
      );
      var pauses = 0;
      messenger.setMockDecodedMessageHandler<Object?>(pause, (message) async {
        pauses++;
        return [null];
      });
      addTearDown(
        () => messenger.setMockDecodedMessageHandler<Object?>(pause, null),
      );
      await gateway.setDisplayMagnification(
        scale: 2,
        translationX: 3,
        translationY: -5,
      );
      expect(gateway.magnification.value, (
        scale: 2.0,
        translationX: 3.0,
        translationY: -5.0,
      ));
      await gateway.pause();
      expect(pauses, 1);
    },
  );
}
