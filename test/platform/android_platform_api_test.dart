import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const codec = AndroidPlatformApi.pigeonChannelCodec;
  const channelName =
      'dev.flutter.pigeon.waketok.AndroidPlatformApi.openAppSettings';

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
      BasicMessageChannel<Object?>(channelName, codec),
      null,
    );
  });

  test('openAppSettings uses the AndroidPlatformApi channel and succeeds',
      () async {
    String? seenChannel;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
      BasicMessageChannel<Object?>(channelName, codec),
      (message) async {
        seenChannel = channelName;
        return <Object?>[null];
      },
    );

    await AndroidPlatformApi().openAppSettings();
    expect(seenChannel, channelName);
  });

  test('openAppSettings throws channel-error when the host is not registered',
      () async {
    try {
      await AndroidPlatformApi().openAppSettings();
      fail('expected PlatformException');
    } on PlatformException catch (e) {
      expect(e.code, 'channel-error');
    }
  });
}
