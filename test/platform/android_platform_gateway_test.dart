import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/platform/android_platform_gateway.dart';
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

  test('AndroidPlatformGateway.openAppSettings calls the host API', () async {
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
          BasicMessageChannel<Object?>(channelName, codec),
          (message) async {
            calls += 1;
            return <Object?>[null];
          },
        );

    await AndroidPlatformGateway().openAppSettings();
    expect(calls, 1);
  });
}
