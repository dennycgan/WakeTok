import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Strong retain for preview request-id lifetime (Pigeon handlers also retain).
  private var photoLibraryService: PhotoLibraryService?
  /// Cap 39: lives as long as the app, because playback outlives any page.
  private var listenModeService: ListenModeService?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let photoLibraryService = PhotoLibraryService()
    self.photoLibraryService = photoLibraryService
    photoLibraryService.photoLibraryFlutterApi = PhotoLibraryFlutterApi(
      binaryMessenger: messenger
    )
    PhotoLibraryApiSetup.setUp(
      binaryMessenger: messenger,
      api: photoLibraryService
    )
    // Cap 36: one audio session owner for video and Live Photo playback.
    let audioSession = WakeTokAudioSession()
    let playbackHost = PlaybackApiHost(
      binaryMessenger: messenger,
      audioSession: audioSession
    )
    // Cap 25 Share: Host-internal touch gate (no Pigeon). Weak on Share side.
    photoLibraryService.playbackSurfaceTouchGate = playbackHost
    PlaybackApiSetup.setUp(
      binaryMessenger: messenger,
      api: playbackHost
    )
    let livePhotoHost = LivePhotoApiHost(
      binaryMessenger: messenger,
      audioSession: audioSession
    )
    LivePhotoApiSetup.setUp(
      binaryMessenger: messenger,
      api: livePhotoHost
    )
    let listenModeService = ListenModeService(audioSession: audioSession)
    self.listenModeService = listenModeService
    listenModeService.playbackHost = playbackHost
    playbackHost.listenModeService = listenModeService
    listenModeService.onCurrentItemChanged = { [weak playbackHost] in
      playbackHost?.refreshListenSurfaceAttachment()
    }
    ListenApiSetup.setUp(
      binaryMessenger: messenger,
      api: ListenApiHost(
        service: listenModeService,
        flutterApi: ListenFlutterApi(binaryMessenger: messenger)
      )
    )
    let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "WakeTokPlaybackSurface"
    )
    registrar?.register(
      PlaybackPlatformViewFactory(host: playbackHost),
      withId: PlaybackApiHost.viewType
    )
    let liveRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "WakeTokLivePhotoSurface"
    )
    liveRegistrar?.register(
      LivePhotoPlatformViewFactory(host: livePhotoHost),
      withId: LivePhotoApiHost.viewType
    )
  }
}
