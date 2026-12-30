import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/platform/android_media_mutation_gateway.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const hostCodec = AndroidMediaMutationApi.pigeonChannelCodec;
  const flutterCodec = AndroidMediaMutationFlutterApi.pigeonChannelCodec;
  const hostMethods = <String>[
    'filePath',
    'listMoveTargets',
    'moveAsset',
    'cancelMove',
    'deleteAsset',
    'takeInterruptedMove',
  ];

  String hostChannel(String method) =>
      'dev.flutter.pigeon.waketok.AndroidMediaMutationApi.$method';

  String flutterChannel(String method) =>
      'dev.flutter.pigeon.waketok.AndroidMediaMutationFlutterApi.$method';

  void mockHost(
    String method,
    Future<Object?> Function(Object? message) handler,
  ) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
      BasicMessageChannel<Object?>(hostChannel(method), hostCodec),
      handler,
    );
  }

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final method in hostMethods) {
      messenger.setMockDecodedMessageHandler<Object?>(
        BasicMessageChannel<Object?>(hostChannel(method), hostCodec),
        null,
      );
    }
    messenger.setMockDecodedMessageHandler<Object?>(
      BasicMessageChannel<Object?>(
        flutterChannel('onMoveProgress'),
        flutterCodec,
      ),
      null,
    );
  });

  group('AndroidMediaMutationApi Pigeon contract', () {
    test('six host methods encode and decode including nullable fields',
        () async {
      final api = AndroidMediaMutationApi();
      Object? receivedFilePathArgs;
      Object? receivedListArgs;
      Object? receivedMoveArgs;
      Object? receivedDeleteArgs;

      mockHost('filePath', (message) async {
        receivedFilePathArgs = message;
        return <Object?>[
          AndroidFilePathDto(
            onRemovableVolume: true,
            relativePath: 'Movies/Trips/',
          ),
        ];
      });
      mockHost('listMoveTargets', (message) async {
        receivedListArgs = message;
        return <Object?>[
          AndroidMoveTargetsDto(
            currentFolderIdentifier: 'external_primary:10',
            folderIdentifiers: <String>[
              'external_primary:11',
              'sd_vol:12',
            ],
          ),
        ];
      });
      mockHost('moveAsset', (message) async {
        receivedMoveArgs = message;
        return <Object?>[
          AndroidMoveResultDto(
            outcome: AndroidMoveOutcome.keptBoth,
            assetIdentifier: 'sd_vol:99',
            newDisplayName: 'Trip (1)',
          ),
        ];
      });
      mockHost('cancelMove', (_) async => <Object?>[null]);
      mockHost('deleteAsset', (message) async {
        receivedDeleteArgs = message;
        return <Object?>[null];
      });
      mockHost('takeInterruptedMove', (_) async => <Object?>[
            AndroidInterruptedMoveDto(
              original: AndroidFilePathDto(
                onRemovableVolume: false,
                relativePath: 'DCIM/',
              ),
              copy: AndroidFilePathDto(
                onRemovableVolume: true,
                relativePath: 'Movies/',
              ),
            ),
          ]);

      final path = await api.filePath('external_primary:1');
      expect(receivedFilePathArgs, <Object?>['external_primary:1']);
      expect(path.onRemovableVolume, isTrue);
      expect(path.relativePath, 'Movies/Trips/');

      final targets = await api.listMoveTargets('external_primary:1');
      expect(receivedListArgs, <Object?>['external_primary:1']);
      expect(targets.currentFolderIdentifier, 'external_primary:10');
      expect(
        targets.folderIdentifiers,
        <String>['external_primary:11', 'sd_vol:12'],
      );

      final moved = await api.moveAsset(
        'external_primary:1',
        'sd_vol:12',
      );
      expect(receivedMoveArgs, <Object?>['external_primary:1', 'sd_vol:12']);
      expect(moved.outcome, AndroidMoveOutcome.keptBoth);
      expect(moved.assetIdentifier, 'sd_vol:99');
      expect(moved.newDisplayName, 'Trip (1)');

      await api.cancelMove();
      await api.deleteAsset('external_primary:1');
      expect(receivedDeleteArgs, <Object?>['external_primary:1']);

      final interrupted = await api.takeInterruptedMove();
      expect(interrupted, isNotNull);
      expect(interrupted!.original.onRemovableVolume, isFalse);
      expect(interrupted.original.relativePath, 'DCIM/');
      expect(interrupted.copy.onRemovableVolume, isTrue);
      expect(interrupted.copy.relativePath, 'Movies/');
    });

    test('nullable currentFolderIdentifier, newDisplayName and interrupt',
        () async {
      final api = AndroidMediaMutationApi();

      mockHost('listMoveTargets', (_) async => <Object?>[
            AndroidMoveTargetsDto(
              currentFolderIdentifier: null,
              folderIdentifiers: <String>[],
            ),
          ]);
      mockHost('moveAsset', (_) async => <Object?>[
            AndroidMoveResultDto(
              outcome: AndroidMoveOutcome.moved,
              assetIdentifier: 'external_primary:2',
              newDisplayName: null,
            ),
          ]);
      mockHost('takeInterruptedMove', (_) async => <Object?>[null]);

      final targets = await api.listMoveTargets('external_primary:2');
      expect(targets.currentFolderIdentifier, isNull);
      expect(targets.folderIdentifiers, isEmpty);

      final moved = await api.moveAsset(
        'external_primary:2',
        'external_primary:3',
      );
      expect(moved.outcome, AndroidMoveOutcome.moved);
      expect(moved.newDisplayName, isNull);

      expect(await api.takeInterruptedMove(), isNull);
    });

    test('unregistered host channels throw channel-error', () async {
      final api = AndroidMediaMutationApi();

      for (final call in <Future<Object?> Function()>[
        () => api.filePath('external_primary:1'),
        () => api.listMoveTargets('external_primary:1'),
        () => api.moveAsset('external_primary:1', 'external_primary:2'),
        () => api.cancelMove(),
        () => api.deleteAsset('external_primary:1'),
        () => api.takeInterruptedMove(),
      ]) {
        await expectLater(
          call(),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              'channel-error',
            ),
          ),
        );
      }
    });

    test('onMoveProgress FlutterApi channel encodes four arguments', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final api = _RecordingMutationFlutterApi();
      AndroidMediaMutationFlutterApi.setUp(api);
      addTearDown(() => AndroidMediaMutationFlutterApi.setUp(null));

      final reply = await messenger.handlePlatformMessage(
        flutterChannel('onMoveProgress'),
        flutterCodec.encodeMessage(<Object?>[
          'external_primary:1',
          1024,
          4096,
          true,
        ]),
        null,
      );

      expect(flutterCodec.decodeMessage(reply), isEmpty);
      expect(api.calls, hasLength(1));
      expect(api.calls.single.assetIdentifier, 'external_primary:1');
      expect(api.calls.single.copiedBytes, 1024);
      expect(api.calls.single.totalBytes, 4096);
      expect(api.calls.single.canCancel, isTrue);
    });
  });

  group('AndroidMediaMutationGateway', () {
    test('filePath maps every field without changing values', () async {
      final gateway = AndroidMediaMutationGateway();
      mockHost('filePath', (message) async {
        expect(message, <Object?>['sd_vol:42']);
        return <Object?>[
          AndroidFilePathDto(
            onRemovableVolume: true,
            relativePath: 'Pictures/Trips/',
          ),
        ];
      });

      final path = await gateway.requestPresentationFilePath('sd_vol:42');
      expect(path.onRemovableVolume, isTrue);
      expect(path.relativePath, 'Pictures/Trips/');
    });

    test('filePath propagates host error codes unchanged', () async {
      final gateway = AndroidMediaMutationGateway();
      mockHost(
        'filePath',
        (_) async => <Object?>['assetUnavailable', 'gone', null],
      );

      await expectLater(
        gateway.requestPresentationFilePath('external_primary:9'),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'assetUnavailable',
          ),
        ),
      );
    });

    test('listMoveTargets maps every field without changing values', () async {
      final gateway = AndroidMediaMutationGateway();
      mockHost('listMoveTargets', (message) async {
        expect(message, <Object?>['external_primary:1']);
        return <Object?>[
          AndroidMoveTargetsDto(
            currentFolderIdentifier: 'external_primary:10',
            folderIdentifiers: <String>[
              'external_primary:10',
              'external_primary:20',
            ],
          ),
        ];
      });

      final targets = await gateway.listMoveTargets('external_primary:1');
      expect(targets.currentFolderIdentifier, 'external_primary:10');
      expect(targets.folderIdentifiers, [
        'external_primary:10',
        'external_primary:20',
      ]);
    });

    test('moveAsset maps renamed display name and rejects keptBoth', () async {
      final gateway = AndroidMediaMutationGateway();
      mockHost('moveAsset', (message) async {
        expect(message, <Object?>['external_primary:1', 'external_primary:20']);
        return <Object?>[
          AndroidMoveResultDto(
            outcome: AndroidMoveOutcome.moved,
            assetIdentifier: 'external_primary:1',
            newDisplayName: 'IMG_1 (1).jpg',
          ),
        ];
      });

      final moved = await gateway.moveAsset(
        'external_primary:1',
        'external_primary:20',
      );
      expect(moved.assetIdentifier, 'external_primary:1');
      expect(moved.newDisplayName, 'IMG_1 (1).jpg');

      mockHost('moveAsset', (_) async {
        return <Object?>[
          AndroidMoveResultDto(
            outcome: AndroidMoveOutcome.keptBoth,
            assetIdentifier: 'external_primary:1',
          ),
        ];
      });
      await expectLater(
        gateway.moveAsset('external_primary:1', 'external_primary:20'),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'unknown',
          ),
        ),
      );
    });
  });
}

class _RecordingMutationFlutterApi
    implements AndroidMediaMutationFlutterApi {
  final calls = <({
    String assetIdentifier,
    int copiedBytes,
    int totalBytes,
    bool canCancel,
  })>[];

  @override
  void onMoveProgress(
    String assetIdentifier,
    int copiedBytes,
    int totalBytes,
    bool canCancel,
  ) {
    calls.add((
      assetIdentifier: assetIdentifier,
      copiedBytes: copiedBytes,
      totalBytes: totalBytes,
      canCancel: canCancel,
    ));
  }
}
