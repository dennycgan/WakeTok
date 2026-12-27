import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/source/android_folder_repository.dart';
import 'package:waketok/platform/android_folder_gateway.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const codec = AndroidFolderApi.pigeonChannelCodec;
  const methods = <String>[
    'listFolders',
    'resolveFolders',
    'requestCover',
    'libraryState',
  ];

  String channelName(String method) =>
      'dev.flutter.pigeon.waketok.AndroidFolderApi.$method';

  void mockHandler(
    String method,
    Future<Object?> Function(Object? message) handler,
  ) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
      BasicMessageChannel<Object?>(channelName(method), codec),
      handler,
    );
  }

  void mockError(String method, String code) {
    mockHandler(method, (_) async => <Object?>[code, 'stub', null]);
  }

  tearDown(() {
    for (final method in methods) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
        BasicMessageChannel<Object?>(channelName(method), codec),
        null,
      );
    }
  });

  group('AndroidFolderApi Pigeon contract', () {
    test('channel names, codec round-trip, and non-null DTOs', () async {
      final api = AndroidFolderApi();
      Object? receivedListArgs;
      Object? receivedResolveArgs;
      Object? receivedCoverArgs;

      mockHandler('listFolders', (message) async {
        receivedListArgs = message;
        return <Object?>[
          AndroidFolderCatalogDto(
            libraryState: 'v1:42',
            photoCount: 12,
            videoCount: 4,
            volumeNames: <String>['external_primary', 'sd_vol'],
            folders: <AndroidFolderDto>[
              AndroidFolderDto(
                folderIdentifier: 'external_primary:101',
                volumeName: 'external_primary',
                onRemovableVolume: false,
                displayName: 'Trips',
                relativePath: 'Pictures/Trips/',
                itemCount: 8,
                cover: AndroidCoverDto(
                  assetIdentifier: 'external_primary:900',
                  rank: 0,
                ),
              ),
            ],
            newestVideo: AndroidCoverDto(
              assetIdentifier: 'external_primary:901',
              rank: 1,
            ),
            matchedVideoCount: 2,
            newestMatchedVideo: AndroidCoverDto(
              assetIdentifier: 'external_primary:902',
              rank: 2,
            ),
          ),
        ];
      });
      mockHandler('resolveFolders', (message) async {
        receivedResolveArgs = message;
        return <Object?>[
          <String>['external_primary:900', 'external_primary:902'],
        ];
      });
      mockHandler('requestCover', (message) async {
        receivedCoverArgs = message;
        return <Object?>[Uint8List.fromList(<int>[1, 2, 3, 4])];
      });
      mockHandler('libraryState', (_) async => <Object?>['v1:42']);

      final match = AndroidVideoMatchDto(
        relativePath: 'Movies/',
        fileNamePattern: r'^screen-[0-9]{8}-[0-9]{6}\.mp4$',
      );

      final catalog = await api.listFolders(match);
      expect(receivedListArgs, isA<List<Object?>>());
      final listArgs = receivedListArgs! as List<Object?>;
      expect(listArgs, hasLength(1));
      final sentMatch = listArgs[0]! as AndroidVideoMatchDto;
      expect(sentMatch.relativePath, 'Movies/');
      expect(sentMatch.fileNamePattern, match.fileNamePattern);
      expect(catalog.libraryState, 'v1:42');
      expect(catalog.photoCount, 12);
      expect(catalog.videoCount, 4);
      expect(catalog.volumeNames, <String>['external_primary', 'sd_vol']);
      expect(catalog.folders, hasLength(1));
      expect(catalog.folders.single.cover.assetIdentifier, 'external_primary:900');
      expect(catalog.folders.single.cover.rank, 0);
      expect(catalog.newestVideo?.assetIdentifier, 'external_primary:901');
      expect(catalog.matchedVideoCount, 2);
      expect(catalog.newestMatchedVideo?.rank, 2);

      final resolved = await api.resolveFolders(
        <String>['external_primary:101'],
        match,
      );
      expect(resolved, <String>['external_primary:900', 'external_primary:902']);
      final resolveArgs = receivedResolveArgs! as List<Object?>;
      expect(resolveArgs[0], <Object?>['external_primary:101']);
      expect((resolveArgs[1]! as AndroidVideoMatchDto).relativePath, 'Movies/');

      final bytes = await api.requestCover('external_primary:900', 256);
      expect(bytes, Uint8List.fromList(<int>[1, 2, 3, 4]));
      expect(receivedCoverArgs, <Object?>['external_primary:900', 256]);

      expect(await api.libraryState(), 'v1:42');
    });

    test('nullable parameters and nullable fields round-trip', () async {
      final api = AndroidFolderApi();

      mockHandler('listFolders', (message) async {
        expect(message, <Object?>[null]);
        return <Object?>[
          AndroidFolderCatalogDto(
            libraryState: 'v1:0',
            photoCount: 0,
            videoCount: 0,
            volumeNames: <String>[],
            folders: <AndroidFolderDto>[],
            newestVideo: null,
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          ),
        ];
      });
      mockHandler('resolveFolders', (message) async {
        expect(message, <Object?>[<Object?>[], null]);
        return <Object?>[<String>[]];
      });
      mockHandler('requestCover', (_) async => <Object?>[null]);

      final catalog = await api.listFolders(null);
      expect(catalog.folders, isEmpty);
      expect(catalog.newestVideo, isNull);
      expect(catalog.newestMatchedVideo, isNull);
      expect(catalog.matchedVideoCount, 0);

      expect(await api.resolveFolders(<String>[], null), isEmpty);
      expect(await api.requestCover('external_primary:999', 128), isNull);
    });

    test('unregistered channel throws PlatformException with channel-error',
        () async {
      final api = AndroidFolderApi();

      for (final call in <Future<Object?> Function()>[
        () => api.listFolders(null),
        () => api.resolveFolders(<String>[], null),
        () => api.requestCover('external_primary:1', 128),
        () => api.libraryState(),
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
  });

  group('AndroidFolderGateway', () {
    test('maps every DTO field to domain models without altering values',
        () async {
      final gateway = AndroidFolderGateway();

      mockHandler('listFolders', (message) async {
        final sent = (message! as List<Object?>)[0]! as AndroidVideoMatchDto;
        expect(sent.relativePath, 'Movies/');
        expect(sent.fileNamePattern, r'^screen-[0-9]{8}-[0-9]{6}\.mp4$');
        return <Object?>[
          AndroidFolderCatalogDto(
            libraryState: 'state-99',
            photoCount: 30,
            videoCount: 5,
            volumeNames: <String>['external_primary', 'removable_a'],
            folders: <AndroidFolderDto>[
              AndroidFolderDto(
                folderIdentifier: 'removable_a:777',
                volumeName: 'removable_a',
                onRemovableVolume: true,
                displayName: 'Clips',
                relativePath: 'Work/Clips/',
                itemCount: 3,
                cover: AndroidCoverDto(
                  assetIdentifier: 'removable_a:10',
                  rank: 4,
                ),
              ),
            ],
            newestVideo: AndroidCoverDto(
              assetIdentifier: 'external_primary:55',
              rank: 0,
            ),
            matchedVideoCount: 1,
            newestMatchedVideo: AndroidCoverDto(
              assetIdentifier: 'external_primary:56',
              rank: 2,
            ),
          ),
        ];
      });
      mockHandler('resolveFolders', (message) async {
        final args = message! as List<Object?>;
        expect(args[0], <Object?>['removable_a:777']);
        expect((args[1]! as AndroidVideoMatchDto).relativePath, 'Movies/');
        return <Object?>[
          <String>['external_primary:56', 'removable_a:10'],
        ];
      });
      mockHandler('requestCover', (message) async {
        expect(message, <Object?>['removable_a:10', 200]);
        return <Object?>[Uint8List.fromList(<int>[9, 8, 7])];
      });
      mockHandler('libraryState', (_) async => <Object?>['state-99']);

      const match = AndroidVideoMatch(
        relativePath: 'Movies/',
        fileNamePattern: r'^screen-[0-9]{8}-[0-9]{6}\.mp4$',
      );

      final catalog = await gateway.listFolders(videoMatch: match);
      expect(catalog.libraryState, 'state-99');
      expect(catalog.photoCount, 30);
      expect(catalog.videoCount, 5);
      expect(catalog.volumeNames, <String>['external_primary', 'removable_a']);
      expect(catalog.folders, <AndroidFolder>[
        const AndroidFolder(
          folderIdentifier: 'removable_a:777',
          volumeName: 'removable_a',
          onRemovableVolume: true,
          displayName: 'Clips',
          relativePath: 'Work/Clips/',
          itemCount: 3,
          cover: AndroidCover(assetIdentifier: 'removable_a:10', rank: 4),
        ),
      ]);
      expect(
        catalog.newestVideo,
        const AndroidCover(assetIdentifier: 'external_primary:55', rank: 0),
      );
      expect(catalog.matchedVideoCount, 1);
      expect(
        catalog.newestMatchedVideo,
        const AndroidCover(assetIdentifier: 'external_primary:56', rank: 2),
      );

      final resolved = await gateway.resolveFolders(
        <String>['removable_a:777'],
        videoMatch: match,
      );
      expect(resolved, <String>['external_primary:56', 'removable_a:10']);

      final cover = await gateway.requestCover(
        'removable_a:10',
        targetSizePx: 200,
      );
      expect(cover, Uint8List.fromList(<int>[9, 8, 7]));

      expect(await gateway.libraryState(), 'state-99');
    });

    test('propagates platform error codes unchanged', () async {
      final gateway = AndroidFolderGateway();

      mockError('listFolders', 'unauthorized');
      mockError('resolveFolders', 'albumUnavailable');
      mockError('requestCover', 'assetUnavailable');
      mockError('libraryState', 'unknown');

      await expectLater(
        gateway.listFolders(),
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'unauthorized'),
        ),
      );
      await expectLater(
        gateway.resolveFolders(<String>['external_primary:1']),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'albumUnavailable',
          ),
        ),
      );
      await expectLater(
        gateway.requestCover('external_primary:1', targetSizePx: 128),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'assetUnavailable',
          ),
        ),
      );
      await expectLater(
        gateway.libraryState(),
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'unknown'),
        ),
      );
    });
  });
}
